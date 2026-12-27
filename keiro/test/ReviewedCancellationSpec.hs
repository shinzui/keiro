{-# LANGUAGE BlockArguments #-}
{-# LANGUAGE OverloadedRecordDot #-}

module ReviewedCancellationSpec (spec) where

import Control.Concurrent (forkFinally)
import Control.Concurrent.MVar
import Control.Exception (SomeException, finally, try)
import Control.Monad (forM_)
import Data.Aeson qualified as A
import Data.Either (isLeft)
import Data.Text (Text)
import Data.Text.Encoding (encodeUtf8)
import Data.Time (addUTCTime, getCurrentTime)
import Data.Tuple (swap)
import Data.UUID qualified as UUID
import Data.UUID.V4 qualified as V4
import Effectful (Eff, IOE, (:>))
import Effectful.Error.Static (Error)
import GuardedCatalogSpec (awaitWorker, script, waitSql, withController)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Pool qualified as Pool
import Hasql.Statement (preparable)
import Keiro.Prelude (liftIO)
import Keiro.Test.Postgres
import Keiro.Workflow
import Keiro.Workflow.Child
import Keiro.Workflow.Child.Schema qualified as C
import Keiro.Workflow.Gc qualified as GC
import Keiro.Workflow.Instance qualified as I
import Kiroku.Store qualified as Store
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
      let malformed = root {target = root.target {generation = -1}}
      A.eitherDecode (A.encode malformed) `shouldSatisfy` (isLeft :: Either String CancellationReview -> Bool)
      rotate s rootKey `shouldReturn` ContinuedAsNew
      rotated <- preview s rootKey
      rotated `shouldBe` owner {target = owner.target {generation = 1}}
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
ordered controller table predicate first second = do
  script controller ("CREATE FUNCTION hold_insert() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_advisory_xact_lock(369); RETURN NEW; END $$; CREATE TRIGGER hold_insert BEFORE INSERT ON keiro." <> table <> " FOR EACH ROW WHEN (" <> predicate <> ") EXECUTE FUNCTION hold_insert(); SELECT pg_advisory_lock(369)")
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
