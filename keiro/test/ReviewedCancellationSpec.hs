{-# LANGUAGE BlockArguments #-}
{-# LANGUAGE OverloadedRecordDot #-}

module ReviewedCancellationSpec (spec, run, sql, rotate, collect, failCleanup, competing, worker, bounded, terminate, afterTransaction, journal, instanceStatus, ordered, orderedOn, stepIs, blocked) where

import Control.Concurrent (forkFinally)
import Control.Concurrent.MVar
import Control.Exception (SomeException, finally, try)
import Control.Monad (forM_, replicateM_, unless, when)
import Data.Aeson qualified as A
import Data.Either (isLeft)
import Data.IORef (atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, maybeToList)
import Data.Text (Text)
import Data.Text.Encoding (encodeUtf8)
import Data.Time (addUTCTime, getCurrentTime)
import Data.Tuple (swap)
import Data.UUID qualified as UUID
import Data.UUID.V4 qualified as V4
import Data.Vector qualified as Vector
import Effectful (Eff, IOE, (:>))
import Effectful.Dispatch.Dynamic (interpose, passthrough)
import Effectful.Error.Static (Error)
import GuardedCatalogSpec (awaitWorker, script, waitSql, withController)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Pool qualified as Pool
import Hasql.Statement (preparable)
import Keiro.Codec (decodeRecorded)
import Keiro.Prelude (liftIO)
import Keiro.Telemetry qualified as Telemetry
import Keiro.Test.Postgres
import Keiro.Workflow
import Keiro.Workflow.Child
import Keiro.Workflow.Child.Schema qualified as C
import Keiro.Workflow.Gc qualified as GC
import Keiro.Workflow.Instance qualified as I
import Keiro.Workflow.Resume qualified as R
import Keiro.Workflow.Schema qualified as S
import Kiroku.Store qualified as Store
import Kiroku.Store.Effect qualified as StoreEffect
import Kiroku.Store.Types (StreamVersion (..))
import OpenTelemetry.Exporter.InMemory.Metric (inMemoryMetricExporter)
import OpenTelemetry.Exporter.Metric (MetricExport (..), NumberValue (..), ResourceMetricsExport (..), ScopeMetricsExport (..), SumDataPoint (..))
import OpenTelemetry.MeterProvider (SdkMeterProviderOptions (..), createMeterProvider, defaultSdkMeterProviderOptions)
import OpenTelemetry.Metric.Core (forceFlushMeterProvider, getMeter)
import OpenTelemetry.Resource (emptyMaterializedResources)
import System.Timeout (timeout)
import Test.Hspec hiding (before)
import "hasql-transaction" Hasql.Transaction qualified as Tx

spec :: Fixture -> Spec
spec fixture = describe "reviewed cancellation" do
  around (withFreshStore fixture) do
    it "round trips a claim, a journalled parent and its zero-step child" \s -> do
      run s (I.claimInstance "reviewer" 10 subjectName childId) `shouldReturn` I.ClaimAcquired
      root <- preview s child
      root.parent `shouldBe` Nothing
      spawn s
      linked <- preview s child
      owner <- preview s rootKey
      linked.target `shouldBe` root.target
      linked.parent `shouldBe` Just (owner.target, resultKey)
      run s (loadStepIndex subjectName childId 0) >>= (`shouldSatisfy` null)
      forM_ [root, owner, linked] \r -> A.eitherDecode (A.encode r) `shouldBe` Right r
      let bad fields = (A.eitherDecode (A.encode (A.object fields)) :: Either String CancellationReview) `shouldSatisfy` isLeft
      bad ["version" A..= (1 :: Int), "target" A..= root.target]
      bad ["version" A..= (2 :: Int), "target" A..= root.target, "parent" A..= A.Null]
      let atGeneration gen (WorkflowExpectation k _ token) = WorkflowExpectation k gen token
          malformed = root {target = atGeneration (-1) root.target}
      A.eitherDecode (A.encode malformed) `shouldSatisfy` (isLeft :: Either String CancellationReview -> Bool)
      rotate s rootKey `shouldReturn` ContinuedAsNew
      rotated <- preview s rootKey
      rotated `shouldBe` owner {target = atGeneration 1 owner.target}
      preview s child `shouldReturn` linked {parent = Just (rotated.target, resultKey)}

    it "refuses malformed links, unsafe or shared rows, collection and missing rows even with retained steps" \s -> do
      let check k reason = run s (uncurry previewWorkflowCancellation k) `shouldReturn` Left reason
      check child ReviewTargetMissing
      spawn s
      sql s "UPDATE keiro.keiro_workflow_children SET await_step='unrelated'"
      check child ReviewInconsistentEvidence
      sql s "UPDATE keiro.keiro_workflow_children SET await_step='child:c:result'"
      forM_ ["1", "2"] \share -> do
        sql s ("UPDATE keiro.keiro_workflows SET stream_share=" <> share)
        check child ReviewUnsafeIdentity
        check rootKey ReviewUnsafeIdentity
      sql s "UPDATE keiro.keiro_workflows SET stream_share=0,gc_started=true WHERE workflow_id='p'; UPDATE keiro.keiro_workflows SET stream_share=0 WHERE workflow_id='c'"
      check child CollectionStarted
      check rootKey CollectionStarted
      sql s "DELETE FROM keiro.keiro_workflows WHERE workflow_id='p'"
      check rootKey ReviewTargetMissing
      check child ReviewParentUnavailable
      sql s "UPDATE keiro.keiro_workflows SET workflow_id='c#1'; UPDATE keiro.keiro_workflow_children SET parent_id='c#1'"
      Just stored <- run s (I.lookupStoredWorkflow "review" "c#1")
      check (stored.storedName, stored.storedId) ReviewUnsafeIdentity

    it "keeps identity through revival and prevents revival after a failed cleanup" \s -> do
      seed s rootKey
      before <- preview s rootKey
      let crash = getCurrentTime >>= \now -> run s (appendJournalEntry subjectName parentId (WorkflowFailed "boom" now))
      crash
      run s (I.resurrectFailedWorkflow subjectName parentId) `shouldReturn` I.WorkflowResurrected
      collect s `shouldReturn` GC.WorkflowGcSummary 0 0
      preview s rootKey `shouldReturn` before
      crash
      failCleanup s
      collect s `shouldReturn` GC.WorkflowGcSummary 1 0
      run s (I.resurrectFailedWorkflow subjectName parentId) `shouldReturn` I.WorkflowNotFailed
      run s (previewWorkflowCancellation subjectName parentId) `shouldReturn` Left CollectionStarted
      sql s "DROP TRIGGER stop_cleanup ON keiro.keiro_workflows"
      collect s `shouldReturn` GC.WorkflowGcSummary 1 1
      seed s rootKey
      replacement <- preview s rootKey
      replacement.target.generation `shouldBe` 0
      replacement.target.incarnation `shouldNotBe` before.target.incarnation

    it "rejects a direct completion after a historical stopping marker and reports conflicting evidence" \s -> do
      spawn s
      req <- command s child
      terminate s child WfFailed
      run s (childCompletionHook subjectName childId (A.toJSON (42 :: Int)))
      assertChild s C.Running Nothing
      submit s req `shouldReturn` CancellationAlreadyTerminal WfFailed
      run s (Store.runTransaction (C.markChildCancelledTx "c" "review")) `shouldReturn` True
      submit s req `shouldReturn` CancellationUnsupported ReviewInconsistentEvidence
      noMarker s child
      receipts s `shouldReturn` 0

    it "requires unambiguous ownership on both sides and refuses an empty attribution" \s -> do
      spawn s
      req <- command s child
      submit s req {attribution = ""} `shouldReturn` CancellationUnsupported ReviewInvalidAttribution
      forM_ ["p", "c"] \wid -> do
        sql s ("UPDATE keiro.keiro_workflows SET stream_share=1 WHERE workflow_id='" <> wid <> "'")
        submit s req `shouldReturn` CancellationUnsupported ReviewUnsafeIdentity
        sql s "UPDATE keiro.keiro_workflows SET stream_share=0"
      sql s "UPDATE keiro.keiro_workflows SET workflow_id='p#1' WHERE workflow_id='p'; UPDATE keiro.keiro_workflow_children SET parent_id='p#1'"
      run s (uncurry previewWorkflowCancellation child) `shouldReturn` Left ReviewUnsafeIdentity
      submit s req `shouldReturn` CancellationStale
      sql s "UPDATE keiro.keiro_workflows SET workflow_id='p' WHERE workflow_id='p#1'; UPDATE keiro.keiro_workflow_children SET parent_id='p'"
      assertChild s C.Running Nothing
      noMarker s child
      receipts s `shouldReturn` 0
      _ <- accepted s req
      receipts s `shouldReturn` 1

    it "keeps the reviewed generation fixed while ordinary cancellation follows rotation" \s -> do
      seed s rootKey
      cmd <- command s rootKey
      rotate s rootKey `shouldReturn` ContinuedAsNew
      submit s cmd `shouldReturn` CancellationStale
      noMarker s rootKey
      receipts s `shouldReturn` 0
      run s (uncurry cancelWorkflow rootKey) `shouldReturn` WorkflowCancelRecorded
      run s (uncurry cancelWorkflow rootKey) `shouldReturn` WorkflowAlreadyTerminal WfCancelled
      run s (stepExists subjectName parentId 1 cancelledStepName) `shouldReturn` True
      submit s cmd `shouldReturn` CancellationStale

    it "lets an in-flight action finish but refuses subsequent work and resumption" \s -> do
      seed s rootKey
      cmd <- command s rootKey
      finished <- newEmptyMVar
      let body = do
            step (StepName "in-flight") $ liftIO do
              _ <- accepted s cmd
              putMVar finished ()
            step (StepName "later") (liftIO (fail "ran after cancellation"))
      run s (runWorkflow subjectName parentId body) `shouldReturn` (Cancelled :: WorkflowOutcome ())
      tryTakeMVar finished `shouldReturn` Just ()
      run s (runWorkflow subjectName parentId (pure ())) `shouldReturn` Cancelled

    it "settles one child, wakes and replays the parent, and binds every request field" \s -> do
      spawn s
      req <- command s child
      let review = req.cancellationReview
          subject = review.target
          variants (WorkflowExpectation (n, w) g token) =
            [ WorkflowExpectation (either (error . show) id (mkWorkflowName "another"), w) g token,
              WorkflowExpectation (n, either (error . show) id (mkWorkflowId "other")) g token,
              WorkflowExpectation (n, w) (g + 1) token,
              WorkflowExpectation (n, w) g UUID.nil
            ]
      Just (p, k) <- pure review.parent
      r <- accepted s req
      r.delivery `shouldBe` Delivered
      let changes =
            [CancellationReview t review.parent | t <- variants subject]
              <> [CancellationReview subject (Just (t, k)) | t <- variants p]
              <> [CancellationReview subject Nothing, CancellationReview subject (Just (p, "other"))]
      forM_ changes \changed -> submit s req {cancellationReview = changed} `shouldReturn` CancellationKeyConflict
      submit s req {attribution = "different"} `shouldReturn` CancellationKeyConflict
      submit s req {operationId = otherKey} `shouldReturn` CancellationAlreadyTerminal WfCancelled
      submit s req `shouldReturn` CancellationReplayed r
      assertChild s C.ChildCancelled (Just cancelledPayload)
      instanceStatus s rootKey `shouldReturn` WfRunning
      run s (runWorkflow subjectName parentId parentBody) `shouldThrow` (== WorkflowChildCancelled subjectName childId)
      -- A fresh parent generation executes the spawn action again.
      rotate s rootKey `shouldReturn` ContinuedAsNew
      run s (runWorkflow subjectName parentId parentBody) `shouldThrow` (== WorkflowChildCancelled subjectName childId)
      submit s req `shouldReturn` CancellationReplayed r

    forM_ [WfFailed, WfCompleted, WfCancelled] \terminal ->
      it ("records delivery with a terminal parent " <> show terminal) \s -> do
        spawn s
        req <- command s child
        terminate s rootKey terminal
        r <- accepted s req
        let (result, payload) = case terminal of
              WfFailed -> (DeliveryWithheld ParentFailed, Nothing)
              WfCancelled -> (DeliveryWithheld ParentCancelled, Nothing)
              _ -> (Delivered, Just cancelledPayload)
        r.delivery `shouldBe` result
        assertChild s C.ChildCancelled payload
        instanceStatus s rootKey `shouldReturn` terminal
        submit s req `shouldReturn` CancellationReplayed r

    forM_ [True, False] \matches ->
      it ("checks an existing parent payload for exact equality, matching = " <> show matches) \s -> do
        spawn s
        req <- command s child
        let payload = if matches then cancelledPayload else A.object ["cancelled" A..= True, "extra" A..= True]
        now <- getCurrentTime
        run s (appendJournalEntry subjectName parentId (StepRecorded resultKey payload now))
        if matches
          then do
            receipt <- accepted s req
            receipt.delivery `shouldBe` DeliveryAlreadyPresent
            assertChild s C.ChildCancelled (Just payload)
          else do
            submit s req `shouldReturn` CancellationUnsupported ReviewInconsistentEvidence
            noMarker s child
            assertChild s C.Running (Just payload)
            receipts s `shouldReturn` 0

    it "refuses changed steps, lost links and either zero-generation replacement" \s -> do
      spawn s
      cmd <- command s child
      sql s "UPDATE keiro.keiro_workflow_children SET await_step='wrong'"
      submit s cmd `shouldReturn` CancellationStale
      run s (stepExists subjectName parentId 0 "wrong") `shouldReturn` False
      let bad = cmd.cancellationReview {parent = fmap (\(p, _) -> (p, "wrong")) cmd.cancellationReview.parent}
      submit s cmd {cancellationReview = bad} `shouldReturn` CancellationUnsupported ReviewInconsistentEvidence
      sql s "UPDATE keiro.keiro_workflow_children SET await_step='child:c:result'"
      forM_ ["p", "c"] \wid -> do
        current <- command s child
        sql s ("DELETE FROM keiro.keiro_workflows WHERE workflow_id='" <> wid <> "'")
        submit s current `shouldReturn` (if wid == "p" then CancellationStale else CancellationMissing)
        sql s ("INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id) VALUES ('review','" <> wid <> "')")
        submit s current `shouldReturn` CancellationStale
      latest <- command s child
      sql s "DELETE FROM keiro.keiro_workflow_children"
      submit s latest `shouldReturn` CancellationStale
      noMarker s child
      receipts s `shouldReturn` 0
      run s (stepExists subjectName parentId 0 resultKey) `shouldReturn` False

    it "accepts after resurrection without mistaking immutable history for a live marker" \s -> do
      seed s rootKey
      cmd <- command s rootKey
      terminate s rootKey WfFailed
      submit s cmd `shouldReturn` CancellationAlreadyTerminal WfFailed
      run s (I.resurrectFailedWorkflow subjectName parentId) `shouldReturn` I.WorkflowResurrected
      _ <- accepted s cmd
      events <- journal s rootKey 0
      length [() | WorkflowFailed {} <- events] `shouldBe` 1
      length [() | WorkflowCancelled {} <- events] `shouldBe` 1

  it "recovers the original receipt from bytes on a new store and after collection and reuse" do
    withFreshDatabase fixture \connection -> do
      let open :: (Store.KirokuStore -> IO a) -> IO a
          open action = Store.withStore (Store.defaultConnectionSettings connection) action
      (bytes, original) <- open \s -> do
        seed s rootKey
        cmd <- command s rootKey
        let bytes = A.encode cmd
        receipt <- accepted s cmd
        receipt.request `shouldBe` cmd
        receipt.delivery `shouldBe` NoParent
        receipt.markerId `shouldBe` deterministicJournalId subjectName parentId 0 cancelledStepName
        pure (bytes, receipt)
      open \s -> do
        cmd <- either fail pure (A.eitherDecode bytes)
        submit s cmd `shouldReturn` CancellationReplayed original
        submit s cmd {operationId = otherKey} `shouldReturn` CancellationAlreadyTerminal WfCancelled
        submit s cmd {attribution = "someone-else"} `shouldReturn` CancellationKeyConflict
        receipts s `shouldReturn` 1
        collect s `shouldReturn` GC.WorkflowGcSummary 1 1
        submit s cmd `shouldReturn` CancellationReplayed original
        submit s cmd {operationId = otherKey} `shouldReturn` CancellationMissing
        seed s rootKey
        submit s cmd `shouldReturn` CancellationReplayed original
        submit s cmd {operationId = otherKey} `shouldReturn` CancellationStale
        noMarker s rootKey
        replacement <- command s rootKey
        _ <- accepted s replacement
        receipts s `shouldReturn` 2

  forM_ [True, False] \spawnFirst ->
    it ("arbitrates real child registration, spawn first = " <> show spawnFirst) do
      competing fixture \controller a b -> do
        seed a child
        cmd <- command a child
        let attemptSpawn = try @WorkflowError (run b (runWorkflow subjectName parentId parentBody))
        (outcome, registered) <-
          if spawnFirst
            then swap <$> ordered controller "keiro_workflow_children" "true" attemptSpawn (submit a cmd)
            else ordered controller "keiro_workflow_steps" (stepIs cancelledStepName) (submit a cmd) attemptSpawn
        if spawnFirst
          then do
            registered `shouldBe` Right Suspended
            outcome `shouldBe` CancellationStale
            instanceStatus a child `shouldReturn` WfRunning
            noMarker a child
            receipts a `shouldReturn` 0
          else do
            outcome `shouldSatisfy` isAccepted
            registered `shouldSatisfy` \case Left (WorkflowJournalAppendError _) -> True; _ -> False
            run a (C.lookupChild "c" "review") `shouldReturn` Nothing
            forM_ [childSpawnStepName childId, resultKey] \k ->
              run a (stepExists subjectName parentId 0 k) `shouldReturn` False
            instanceStatus a child `shouldReturn` WfCancelled
            run a (stepExists subjectName childId 0 cancelledStepName) `shouldReturn` True
            receipts a `shouldReturn` 1

  forM_ [False, True] \linked ->
    forM_ [Completion, Failure, FirstKey, SecondKey, Together] \leader ->
      it ("agrees on one lifecycle winner, linked = " <> show linked <> ", first = " <> show leader) do
        competing fixture \_ a b -> lifecycleRace a b linked False False leader

  forM_ [FirstKey, Failure] \leader ->
    it ("counts only committed failures with delivery withheld, first = " <> show leader) do
      competing fixture \_ a b -> lifecycleRace a b True True False leader

  it "counts the earlier step once when cancellation beats exhausted retries" do
    competing fixture \_ a b -> lifecycleRace a b False False True FirstKey

  forM_ [(rootKey, rootKey), (child, child), (child, rootKey)] \(subject, rotating) -> do
    forM_ [False, True] \paused ->
      it ("refuses a rotated review " <> show (subject, rotating, paused)) do
        competing fixture \controller a b -> do
          if subject == child then spawn a else seed a subject
          req <- command a subject
          original <- run a (C.lookupChild "c" "review")
          let submitAfter = do
                result <- rotate a rotating
                outcome <- submit b req
                pure (result, outcome)
          (rotation, outcome) <-
            if paused
              then
                ordered controller "keiro_workflow_steps" (stepIs continuedAsNewStepName) (rotate a rotating) (submit b req)
              else submitAfter
          rotation `shouldBe` ContinuedAsNew
          outcome `shouldBe` CancellationStale
          noMarker a subject
          receipts b `shouldReturn` 0
          run b (C.lookupChild "c" "review") `shouldReturn` original
          instanceStatus b rootKey `shouldReturn` (if rotating == child then WfSuspended else WfRunning)
          forM_ [0, 1] \g -> do
            run a (stepExists subjectName parentId g resultKey) `shouldReturn` False
            events <- journal b rotating g
            [() | WorkflowCancelled {} <- events] `shouldBe` []
            [() | StepRecorded k _ _ <- events, k == resultKey] `shouldBe` []
          when (subject == child && rotating == rootKey) do
            run a (Store.lookupStreamId (workflowStreamName subjectName childId)) `shouldReturn` Nothing
          when (subject == child && rotating == child) do
            run a (uncurry cancelWorkflow child) `shouldReturn` WorkflowCancelRecorded
            run a (stepExists subjectName childId 1 cancelledStepName) `shouldReturn` True
            assertChild b C.ChildCancelled (Just cancelledPayload)
    when (subject == rotating) $
      it ("prevents rotation from seeding a successor when cancellation wins " <> show subject) do
        competing fixture \controller a b -> do
          if subject == child then spawn a else seed a subject
          req <- command a subject
          (result, rotation) <- ordered controller "keiro_workflow_steps" (stepIs cancelledStepName) (submit a req) (rotate b subject)
          result `shouldSatisfy` isAccepted
          rotation `shouldBe` Cancelled
          run b (uncurry currentGeneration subject) `shouldReturn` 0
          run b (Store.lookupStreamId (uncurry workflowGenerationStreamName subject 1)) `shouldReturn` Nothing
          when (subject == child) (assertChild a C.ChildCancelled (Just cancelledPayload))

  forM_ [False, True] \linked ->
    it ("leaves a partially collected stream absent, linked = " <> show linked) do
      competing fixture \_ s observer -> do
        if linked then spawn s else seed s rootKey
        req <- command s (if linked then child else rootKey)
        terminate s rootKey (if linked then WfCompleted else WfFailed)
        original <- run s (C.lookupChild "c" "review")
        failCleanup s
        collect s `shouldReturn` GC.WorkflowGcSummary 1 0
        run observer (uncurry previewWorkflowCancellation req.cancellationReview.target.key) `shouldReturn` Left CollectionStarted
        submit s req `shouldReturn` CancellationStale
        run observer (Store.lookupStreamId (workflowStreamName subjectName parentId)) `shouldReturn` Nothing
        run observer (C.lookupChild "c" "review") `shouldReturn` original
        receipts observer `shouldReturn` 0
        sql s "DROP TRIGGER stop_cleanup ON keiro.keiro_workflows"
        collect s `shouldReturn` GC.WorkflowGcSummary 1 1

  it "repairs an indexed child failure with its stored reason without counting it again" do
    competing fixture \_ a b -> do
      spawn a
      let hook = \case
            R.ResumeWorkflowCrashed {} -> terminate b child WfFailed
            R.ResumeWorkflowMarkedFailed {} -> fail "counted another writer's failure"
            _ -> pure ()
          opts = R.defaultWorkflowResumeOptions {R.maxAttempts = 1, R.logEvent = hook}
          registry = Map.singleton subjectName (R.WorkflowDef (\_ -> liftIO (fail "new crash") >> pure ()))
      summary <- run a (R.resumeWorkflowsOnce opts registry)
      (summary.resumed, summary.advanced, summary.failed) `shouldBe` (1, 0, 0)
      assertChild b C.ChildFailed (Just (A.object ["failed" A..= ("original" :: Text)]))
      Just link <- run b (C.lookupChild "c" "review")
      link.failureReason `shouldBe` Just "original"

  it "rolls back and waits outside the link transaction when a completed parent is busy" do
    competing fixture \controller a b -> do
      spawn a
      req <- command a child
      terminate a rootKey WfCompleted
      script controller "BEGIN; SELECT 1 FROM keiro.keiro_workflows WHERE workflow_id='p' FOR UPDATE"
      done <- worker (submit a req)
      ( do
          waitSql controller blocked
          -- A lock on the link would make NOWAIT fail here.
          script controller "SELECT 1 FROM keiro.keiro_workflow_children FOR UPDATE NOWAIT"
          noMarker b child
          receipts b `shouldReturn` 0
        )
        `finally` script controller "ROLLBACK"
      CancellationAccepted r <- awaitWorker done
      r.delivery `shouldBe` Delivered
      assertChild b C.ChildCancelled (Just cancelledPayload)
      instanceStatus b rootKey `shouldReturn` WfCompleted

  forM_ [True, False] \revive ->
    it ("rechecks a stale GC candidate before deleting streams, revival = " <> show revive) do
      competing fixture \_ a b -> do
        seed a rootKey
        terminate a rootKey WfFailed
        selected <- newEmptyMVar
        resume <- newEmptyMVar
        firstQuery <- newIORef True
        let pause = do
              first <- atomicModifyIORef' firstQuery (\old -> (False, old))
              when first (putMVar selected () >> bounded (takeMVar resume))
        now <- getCurrentTime
        done <- worker $ run a $ afterTransaction pause (GC.gcWorkflowsOnce (addUTCTime 10 now) (GC.WorkflowGcPolicy 0 10))
        ( do
            bounded (takeMVar selected)
            if revive
              then run b (uncurry I.resurrectFailedWorkflow rootKey) `shouldReturn` I.WorkflowResurrected
              else do
                collect b `shouldReturn` GC.WorkflowGcSummary 1 1
                seed b rootKey
                terminate b rootKey WfFailed
          )
          `finally` putMVar resume ()
        awaitWorker done `shouldReturn` GC.WorkflowGcSummary 1 0
        events <- journal b rootKey 0
        length events `shouldBe` 2
        _ <- preview b rootKey
        pure ()

  it "holds a completed parent through receipt commit, then recovers throughout cleanup" do
    competing fixture \controller a b -> do
      spawn a
      req <- command a child
      terminate a rootKey WfCompleted
      failCleanup a
      (CancellationAccepted r, summary) <- ordered controller "keiro_workflow_cancellation_receipts" "true" (submit a req) (collect b)
      r.delivery `shouldBe` Delivered
      summary `shouldBe` GC.WorkflowGcSummary 1 0
      submit b req `shouldReturn` CancellationReplayed r
      sql a "DROP TRIGGER stop_cleanup ON keiro.keiro_workflows"
      collect b `shouldReturn` GC.WorkflowGcSummary 2 2
      submit b req `shouldReturn` CancellationReplayed r

  it "rolls back when collection reserves a completed parent between child append and delivery" do
    competing fixture \controller a b -> do
      spawn a
      req <- command a child
      terminate a rootKey WfCompleted
      script
        controller
        """
        CREATE FUNCTION pause_link() RETURNS trigger LANGUAGE plpgsql AS $$
        BEGIN PERFORM pg_advisory_xact_lock(369); RETURN NEW; END $$;
        CREATE TRIGGER pause_link BEFORE INSERT ON keiro.keiro_workflow_steps
          FOR EACH ROW WHEN (NEW.step_name='child:c:result') EXECUTE FUNCTION pause_link();
        SELECT pg_advisory_lock(369)
        """
      done <- worker (submit a req)
      reserved <- newEmptyMVar
      proceed <- newEmptyMVar
      let pause = putMVar reserved () >> bounded (takeMVar proceed)
          release = script controller "SELECT pg_advisory_unlock(369)"
      gc <-
        ( do
            waitSql controller blocked
            now <- getCurrentTime
            active <- worker (run b (pauseDeletion pause (GC.gcWorkflowsOnce (addUTCTime 10 now) (GC.WorkflowGcPolicy 0 10))))
            bounded (takeMVar reserved)
            pure active
        )
          `finally` release
      ( do
          awaitWorker done `shouldReturn` CancellationStale
          -- A second collector cannot enter the same deletion.
          collect a `shouldReturn` GC.WorkflowGcSummary 0 0
          assertChild a C.Running Nothing
          noMarker a child
          receipts a `shouldReturn` 0
          run a (Store.lookupStreamId (workflowStreamName subjectName childId)) `shouldReturn` Nothing
        )
        `finally` putMVar proceed ()
      awaitWorker gc `shouldReturn` GC.WorkflowGcSummary 1 1

  forM_ [True, False] \identical ->
    it ("serializes a shared operation key, identical requests = " <> show identical) do
      competing fixture \controller a b -> do
        if identical then spawn a else seed a rootKey >> seed a child
        cmd <- command a child
        other <-
          if identical
            then pure cmd
            else do
              r <- preview b rootKey
              pure cmd {cancellationReview = r}
        (CancellationAccepted original, outcome) <- ordered controller "keiro_workflow_cancellation_receipts" "true" (submit a cmd) (submit b other)
        outcome `shouldBe` (if identical then CancellationReplayed original else CancellationKeyConflict)
        receipts b `shouldReturn` 1
        if identical
          then assertChild b C.ChildCancelled (Just cancelledPayload)
          else do
            noMarker b rootKey
            instanceStatus a rootKey `shouldReturn` WfRunning

  forM_ [("keiro_workflow_cancellation_receipts", "true"), ("keiro_workflow_steps", stepIs resultKey)] \(table, predicate) ->
    it ("rolls back both journals on insert failure in " <> show table) do
      competing fixture \controller a b -> do
        spawn a
        cmd <- command a child
        original <- journal b rootKey 0
        script controller ("CREATE FUNCTION fail_insert() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'forced insert failure'; END $$; CREATE TRIGGER fail_insert BEFORE INSERT ON keiro." <> table <> " FOR EACH ROW WHEN (" <> predicate <> ") EXECUTE FUNCTION fail_insert()")
        failed <- Store.runStoreIO a (cancelReviewedWorkflow cmd)
        failed `shouldSatisfy` isLeft
        receipts b `shouldReturn` 0
        noMarker b child
        assertChild b C.Running Nothing
        instanceStatus b child `shouldReturn` WfRunning
        instanceStatus b rootKey `shouldReturn` WfSuspended
        journal b rootKey 0 `shouldReturn` original
        run b (Store.lookupStreamId (workflowStreamName subjectName childId)) `shouldReturn` Nothing
        script controller ("DROP TRIGGER fail_insert ON keiro." <> table)
        _ <- accepted a cmd
        assertChild b C.ChildCancelled (Just cancelledPayload)
        receipts b `shouldReturn` 1

  it "replays a linked command after closing both the original response and store" do
    withFreshDatabase fixture \connection -> do
      let settings = Store.defaultConnectionSettings connection
      bytes <- Store.withStore settings \s -> do
        spawn s
        req <- command s child
        let bytes = A.encode req
        _ <- accepted s req
        pure bytes
      Store.withStore settings \s -> do
        req <- either fail pure (A.eitherDecode bytes)
        CancellationReplayed receipt <- submit s req
        receipt.request `shouldBe` req
        receipt.delivery `shouldBe` Delivered
        assertChild s C.ChildCancelled (Just cancelledPayload)
        events <- journal s child 0
        length events `shouldBe` 1
        receipts s `shouldReturn` 1

subjectName :: WorkflowName
subjectName = either (error . show) id (mkWorkflowName "review")

childId, parentId :: WorkflowId
childId = either (error . show) id (mkWorkflowId "c")
parentId = either (error . show) id (mkWorkflowId "p")

rootKey, child :: WorkflowKey
rootKey = (subjectName, parentId)
child = (subjectName, childId)

resultKey :: Text
resultKey = childResultStepName childId

run :: Store.KirokuStore -> Eff '[Store.Store, Error Store.StoreError, IOE] a -> IO a
run s action = Store.runStoreIO s action >>= either (fail . show) pure

sql :: Store.KirokuStore -> Text -> IO ()
sql s = run s . Store.runTransaction . Tx.sql . encodeUtf8

preview :: Store.KirokuStore -> WorkflowKey -> IO CancellationReview
preview s k = run s (uncurry previewWorkflowCancellation k) >>= either (fail . show) pure

seed :: Store.KirokuStore -> WorkflowKey -> IO ()
seed s (n, w) = do
  now <- getCurrentTime
  run s (appendJournalEntry n w (StepRecorded "seed" A.Null now))

rotate :: Store.KirokuStore -> WorkflowKey -> IO (WorkflowOutcome ())
rotate s (n, w) = run s (runWorkflow n w (continueAsNew ()))

parentBody :: (Workflow :> es, Store.Store :> es, IOE :> es) => Eff es Int
parentBody = spawnChild subjectName childId (pure 42) >>= awaitChild

spawn :: Store.KirokuStore -> IO ()
spawn s = run s (runWorkflow subjectName parentId parentBody) `shouldReturn` Suspended

collect :: Store.KirokuStore -> IO GC.WorkflowGcSummary
collect s = do
  now <- getCurrentTime
  run s (GC.gcWorkflowsOnce (addUTCTime 10 now) (GC.WorkflowGcPolicy 0 10))

failCleanup :: Store.KirokuStore -> IO ()
failCleanup s =
  sql
    s
    """
    CREATE FUNCTION fail_cleanup() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN RAISE EXCEPTION 'stop cleanup'; END $$;
    CREATE TRIGGER stop_cleanup BEFORE DELETE ON keiro.keiro_workflows FOR EACH ROW EXECUTE FUNCTION fail_cleanup()
    """

otherKey :: UUID.UUID
otherKey = UUID.nil

command :: Store.KirokuStore -> WorkflowKey -> IO CancellationRequest
command s k = CancellationRequest <$> preview s k <*> V4.nextRandom <*> pure "operator-7"

submit :: Store.KirokuStore -> CancellationRequest -> IO ReviewedCancellationOutcome
submit s = run s . cancelReviewedWorkflow

isAccepted :: ReviewedCancellationOutcome -> Bool
isAccepted CancellationAccepted {} = True
isAccepted _ = False

accepted :: Store.KirokuStore -> CancellationRequest -> IO CancellationReceipt
accepted s req =
  submit s req >>= \case
    CancellationAccepted receipt -> pure receipt
    other -> fail (show other)

instanceStatus :: Store.KirokuStore -> WorkflowKey -> IO WorkflowStatus
instanceStatus s k = do
  Just row <- run s (uncurry I.lookupInstance k)
  pure row.status

noMarker :: Store.KirokuStore -> WorkflowKey -> IO ()
noMarker s (n, i) = forM_ [0, 1] \g ->
  run s (stepExists n i g cancelledStepName) `shouldReturn` False

receipts :: Store.KirokuStore -> IO Int
receipts s =
  run s $
    Store.runTransaction $
      Tx.statement () $
        preparable
          "SELECT count(*) FROM keiro.keiro_workflow_cancellation_receipts"
          E.noParams
          (D.singleRow (fromIntegral <$> D.column (D.nonNullable D.int8)))

competing :: Fixture -> (Pool.Pool -> Store.KirokuStore -> Store.KirokuStore -> IO ()) -> IO ()
competing fixture action = withFreshResourceStoresSameDatabaseWithConnection fixture \conn ((a, _), (b, _)) ->
  withController conn \controller -> action controller a b

stepIs :: Text -> Text
stepIs k = "NEW.step_name='" <> k <> "'"

-- The observer holds the barrier. Wait for a chain of two actual waiters
-- before releasing it. Every worker reports synchronous exceptions too.
ordered :: Pool.Pool -> Text -> Text -> IO a -> IO b -> IO (a, b)
ordered controller table = orderedOn controller ("INSERT ON keiro." <> table)

orderedOn :: Pool.Pool -> Text -> Text -> IO a -> IO b -> IO (a, b)
orderedOn controller trigger predicate first second = do
  script controller ("CREATE FUNCTION hold_insert() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_advisory_xact_lock(369); RETURN NEW; END $$; CREATE TRIGGER hold_insert BEFORE " <> trigger <> " FOR EACH ROW WHEN (" <> predicate <> ") EXECUTE FUNCTION hold_insert(); SELECT pg_advisory_lock(369)")
  let release = script controller "SELECT pg_advisory_unlock(369)"
  firstDone <- worker first
  secondDone <-
    ( do
        waitSql controller blocked
        done <- worker second
        waitSql controller "SELECT EXISTS(SELECT 1 FROM pg_stat_activity a, pg_stat_activity b WHERE pg_backend_pid()=ANY(pg_blocking_pids(a.pid)) AND a.pid=ANY(pg_blocking_pids(b.pid)))"
        pure done
    )
      `finally` release
  (,) <$> awaitWorker firstDone <*> awaitWorker secondDone

blocked :: Text
blocked = "SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE pg_backend_pid()=ANY(pg_blocking_pids(pid)))"

worker :: IO a -> IO (MVar (Either SomeException a))
worker action = do
  done <- newEmptyMVar
  _ <- forkFinally action (putMVar done)
  pure done

cancelledPayload :: A.Value
cancelledPayload = A.object ["cancelled" A..= True]

terminate :: Store.KirokuStore -> WorkflowKey -> WorkflowStatus -> IO ()
terminate s (n, w) state = do
  now <- getCurrentTime
  let marker = case state of
        WfFailed -> WorkflowFailed "original" now
        WfCancelled -> WorkflowCancelled now
        WfCompleted -> WorkflowCompleted now
        _ -> error "expected terminal state"
  run s (appendJournalEntry n w marker)

journal :: Store.KirokuStore -> WorkflowKey -> Int -> IO [WorkflowJournalEvent]
journal s (n, w) gen = do
  events <- run s (Store.readStreamForward (workflowGenerationStreamName n w gen) (StreamVersion 0) 100)
  either (fail . show) pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList events))

assertChild :: Store.KirokuStore -> C.ChildStatus -> Maybe A.Value -> IO ()
assertChild s expected payload = do
  run s (C.childStatus "c" "review") `shouldReturn` Just expected
  run s (S.lookupStepResult subjectName parentId 0 resultKey) `shouldReturn` payload
  events <- journal s rootKey 0
  [v | StepRecorded k v _ <- events, k == resultKey] `shouldBe` maybeToList payload

data Leader = Completion | Failure | FirstKey | SecondKey | Together deriving stock (Eq, Show)

bounded :: IO a -> IO a
bounded action = timeout 15000000 action >>= maybe (fail "race timed out") pure

-- All writers are ready before release. The completion body has started and
-- the resume worker is between committing the crash and attempting failure.
lifecycleRace :: Store.KirokuStore -> Store.KirokuStore -> Bool -> Bool -> Bool -> Leader -> IO ()
lifecycleRace a b linked stopped earlier leader = do
  let k@(n, w) = if linked then child else rootKey
  if linked then spawn a else seed a k
  when stopped (terminate a rootKey WfCancelled)
  req <- command a k
  (exporter, ref) <- inMemoryMetricExporter
  (provider, _) <- createMeterProvider emptyMaterializedResources defaultSdkMeterProviderOptions {metricExporter = Just exporter}
  meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
  metrics <- Telemetry.newKeiroMetrics meter
  logs <- newIORef []
  go <- newEmptyMVar
  ready <- newEmptyMVar
  release <- newEmptyMVar
  firstFinished <- newEmptyMVar
  let gate who = do
        putMVar ready ()
        bounded (readMVar go)
        unless (who == leader) (bounded (readMVar release))
      start :: Leader -> IO x -> IO (MVar (Either SomeException x))
      start who action = worker (action `finally` when (leader == who) (putMVar firstFinished ()))
      logHook event = do
        modifyIORef' logs (event :)
        case event of
          R.ResumeWorkflowCrashed {} -> gate Failure
          _ -> pure ()
      opts =
        R.defaultWorkflowResumeOptions
          { R.maxAttempts = 1,
            R.logEvent = logHook,
            R.runOptions = defaultWorkflowRunOptions {metrics = Just metrics}
          }
      registry =
        Map.singleton
          n
          ( R.WorkflowDef
              ( \_ -> do
                  when earlier (step (StepName "first") (pure ()))
                  liftIO (fail "crash for review") *> pure (42 :: Int)
              )
          )
      complete = if linked then runChildWorkflow defaultWorkflowRunOptions else runWorkflow
      cancel who cmd = start who (gate who >> submit b cmd)
  failure <- start Failure (run a (R.resumeWorkflowsOnce opts registry))
  completion <- start Completion (run b (complete n w (liftIO (gate Completion) >> pure (42 :: Int))))
  one <- cancel FirstKey req
  two <- cancel SecondKey req {operationId = otherKey}
  ( do
      replicateM_ 4 (bounded (takeMVar ready))
      putMVar go ()
      when (leader /= Together) (bounded (takeMVar firstFinished))
    )
    `finally` putMVar release ()
  summary <- awaitWorker failure
  completed <- awaitWorker completion
  outcomes <- traverse awaitWorker [one, two]
  state <- instanceStatus a k
  let failed = if state == WfFailed then 1 else 0
      won = if state == WfCancelled then 1 else 0
      successes = [r | CancellationAccepted r <- outcomes]
  when (leader /= Together) $
    state `shouldBe` case leader of Completion -> WfCompleted; Failure -> WfFailed; _ -> WfCancelled
  length successes `shouldBe` won
  receipts a `shouldReturn` won
  forM_ (zip outcomes [req, req {operationId = otherKey}]) \(outcome, cmd) -> case outcome of
    CancellationAccepted receipt -> do
      receipt.request `shouldBe` cmd
      submit a cmd `shouldReturn` CancellationReplayed receipt
    other -> other `shouldBe` CancellationAlreadyTerminal state
  (summary.resumed, summary.advanced, summary.failed) `shouldBe` (1, if earlier then 1 else failed, failed)
  captured <- readIORef logs
  length [() | R.ResumeWorkflowCrashed {} <- captured] `shouldBe` 1
  length [() | R.ResumeWorkflowMarkedFailed {} <- captured] `shouldBe` failed
  _ <- forceFlushMeterProvider provider Nothing
  exported <- readIORef ref
  let counters =
        [ (label, sumDataPointValue point)
        | resource <- exported,
          scope <- Vector.toList (resourceMetricsScopes resource),
          MetricExportSum label _ _ _ _ _ _ pts <- Vector.toList (scopeMetricsExports scope),
          point <- Vector.toList pts
        ]
  lookup "keiro.workflow.resumed" counters `shouldBe` Just (IntNumber 1)
  fromMaybe (IntNumber 0) (lookup "keiro.workflow.failed" counters) `shouldBe` IntNumber (fromIntegral failed)
  events <- journal a k 0
  let markers = [WfCompleted | WorkflowCompleted {} <- events] <> [WfFailed | WorkflowFailed {} <- events] <> [WfCancelled | WorkflowCancelled {} <- events]
  markers `shouldBe` [state]
  forM_ [(completedStepName, WfCompleted), (cancelledStepName, WfCancelled), (failedStepName, WfFailed)] \(label, expected) ->
    run a (stepExists n w 0 label) `shouldReturn` (expected == state)
  (childState, payload) <- case state of
    WfCompleted -> do
      completed `shouldBe` Completed 42
      pure (C.ChildCompleted, A.object ["ok" A..= (42 :: Int)])
    WfFailed -> do
      completed `shouldBe` Failed
      [reason] <- pure [r | WorkflowFailed r _ <- events]
      when linked do
        Just link <- run a (C.lookupChild "c" "review")
        link.failureReason `shouldBe` Just reason
      pure (C.ChildFailed, A.object ["failed" A..= reason])
    WfCancelled -> (completed `shouldBe` Cancelled) >> pure (C.ChildCancelled, cancelledPayload)
    _ -> fail "no terminal winner"
  when linked do
    assertChild a childState (if stopped then Nothing else Just payload)
    instanceStatus a rootKey `shouldReturn` (if stopped then WfCancelled else WfRunning)
    let replay = run a (runWorkflow subjectName parentId parentBody)
    if stopped
      then replay `shouldReturn` Cancelled
      else case childState of
        C.ChildCompleted -> replay `shouldReturn` Completed 42
        C.ChildFailed -> replay `shouldThrow` (\(WorkflowChildFailed _ _ _) -> True)
        _ -> replay `shouldThrow` (== WorkflowChildCancelled subjectName childId)

pauseDeletion :: (Store.Store :> es, IOE :> es) => IO () -> Eff es a -> Eff es a
pauseDeletion pause = interpose @Store.Store $ \environment operation -> case operation of
  StoreEffect.HardDeleteStream {} -> liftIO pause >> passthrough environment operation
  _ -> passthrough environment operation

afterTransaction :: (Store.Store :> es, IOE :> es) => IO () -> Eff es a -> Eff es a
afterTransaction pause = interpose @Store.Store $ \environment operation -> case operation of
  StoreEffect.RunTransaction {} -> passthrough environment operation <* liftIO pause
  _ -> passthrough environment operation
