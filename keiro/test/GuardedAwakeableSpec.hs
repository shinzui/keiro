{-# LANGUAGE BlockArguments #-}
{-# LANGUAGE OverloadedRecordDot #-}

module GuardedAwakeableSpec (spec) where

import Contravariant.Extras (contrazip2, contrazip5)
import Control.Concurrent.MVar
import Control.Exception (finally)
import Control.Monad (forM_, void, when)
import Data.Aeson qualified as A
import Data.Bifunctor (first)
import Data.IORef (atomicModifyIORef', newIORef)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (addUTCTime, getCurrentTime)
import Data.UUID qualified as UUID
import Data.UUID.V4 qualified as V4
import Data.Vector qualified as Vector
import Effectful (Eff, IOE, (:>))
import Effectful.Dispatch.Dynamic (interpose, passthrough)
import GHC.Generics (Generic)
import GuardedCatalogSpec (awaitWorker, script, waitSql)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (preparable)
import Keiro.Codec (decodeRecorded)
import Keiro.Prelude (liftIO, (&), (.~))
import Keiro.Test.Postgres
import Keiro.Timer qualified as Timer
import Keiro.Workflow hiding (owner)
import Keiro.Workflow.Awakeable
import Keiro.Workflow.Awakeable.Schema qualified as Awk
import Keiro.Workflow.Child (awaitChild, spawnChild)
import Keiro.Workflow.Gc qualified as GC
import Keiro.Workflow.Instance qualified as I
import Keiro.Workflow.Schema qualified as S
import Kiroku.Store qualified as Store
import Kiroku.Store.Effect qualified as StoreEffect
import Kiroku.Store.Types (EventData (..), EventId (..), EventType (..), ExpectedVersion (..), StreamName (..), StreamVersion (..))
import OpenTelemetry.Trace qualified as Trace
import ReviewedCancellationSpec (afterTransaction, blocked, bounded, collect, competing, failCleanup, instanceStatus, journal, ordered, orderedOn, rotate, run, sql, stepIs, terminate, worker)
import Test.Hspec
import "hasql-transaction" Hasql.Transaction qualified as Tx

spec :: Fixture -> Spec
spec fixture = describe "guarded awakeable" do
  around (withFreshStore fixture) do
    forM_ [False, True] \traced ->
      it ("reviews only the suspended promise, tracing = " <> show traced) \s -> do
        provider <- Trace.createTracerProvider [] Trace.emptyTracerProviderOptions
        let tracing = if traced then Just (Trace.makeTracer provider "review" Trace.tracerOptions) else Nothing
            options = defaultWorkflowRunOptions {tracer = tracing}
            beforeWait a b = do
              run s (reviewAwakeable name wid 0 (StepName "other") a) `shouldReturn` Left WrongWait
              observe s 0 b `shouldReturn` Left WrongWait
        run s (runWorkflowWith options name wid (flow beforeWait)) `shouldReturn` Suspended
        void (Trace.shutdownTracerProvider provider Nothing)
        a <- allocated s 0 "other"
        b <- allocated s 0 "approval"
        run s (reviewAwakeable name wid 0 (StepName "other") a) `shouldReturn` Left WrongWait
        Right t <- observe s 0 b
        observe s 0 b `shouldReturn` Right t
        A.eitherDecode (A.encode t) `shouldBe` Right t
        run s (I.markInstanceSuspendedAwaiting name wid 4294967296 (resultKey a))
        observe s 0 b `shouldReturn` Right t
        let alternate = awakeableStepPrefix <> T.toUpper (awakeableIdText b)
        when (alternate /= resultKey b) do
          run s (I.markInstanceSuspendedAwaiting name wid 0 alternate)
          observe s 0 b `shouldReturn` Left WrongWait
          run s (I.markInstanceSuspendedAwaiting name wid 0 (resultKey b))
        forM_ [-1, maxBound, 1] \gen -> observe s gen b `shouldReturn` Left StaleGeneration
        run s (reviewAwakeable name wid 0 (StepName "other") b) `shouldReturn` Left InconsistentIndex
        run s (I.markInstanceSuspendedAwaiting name wid 0 (resultKey a))
        observe s 0 b `shouldReturn` Left WrongWait
        rotate s ownerKey `shouldReturn` ContinuedAsNew
        run s (runWorkflow name wid body) `shouldReturn` Suspended
        b' <- allocated s 1 "approval"
        b' `shouldNotBe` b
        run s (I.markInstanceSuspendedAwaiting name wid 0 (resultKey b))
        observe s 0 b `shouldReturn` Left StaleGeneration
        Right next <- observe s 1 b'
        next.owner.incarnation `shouldBe` t.owner.incarnation

    it "leaves a legacy wait unknown even with a matching trace hint and allows ordinary delivery" \s -> do
      t <- suspend s
      sql s "UPDATE keiro.keiro_workflows SET trace_awaited_step='awk:' || awaiting_awakeable_id, awaiting_awakeable_id=NULL"
      observe s 0 t.promiseId `shouldReturn` Left WrongWait
      run s (signalAwakeable t.promiseId ("yes" :: Text)) `shouldReturn` True
      run s (runWorkflow name wid body) `shouldReturn` Completed "yes"

  it "commits the application receipt, journal and runnable owner together and replays the answer" do
    competing fixture \_ a b -> do
      t <- suspend a
      setup a t
      sql a "UPDATE app.decisions SET can_write=false"
      submit a (approval t) `shouldReturn` Refused (GuardVeto "denied")
      noWake b t
      sql a "UPDATE app.decisions SET can_write=true"
      submitWith a (approval t) CondemnFirst (pure ()) `shouldReturn` Unconfirmed
      noWake b t
      Won r <- submitWith a (approval t) Retrying (pure ())
      run b (Store.runTransaction (byTarget t)) `shouldReturn` Just r
      instanceStatus b ownerKey `shouldReturn` WfRunning
      run b (runWorkflow name wid body) `shouldReturn` Completed "yes"
      submit b (approval t) `shouldReturn` Replayed r

  it "rejects changed coordinates, incarnation, generation, label and id without touching durable state" do
    competing fixture \_ a b -> do
      t <- suspend a
      setup a t
      other <- allocated a 0 "other"
      let WorkflowExpectation coords g token = t.owner
          wrong = either (error . show) id (mkWorkflowId "wrong")
      forM_
        [ (t {owner = WorkflowExpectation (name, wrong) g token}, OwnerMissing),
          (t {owner = WorkflowExpectation coords g UUID.nil}, StaleIncarnation),
          (t {owner = WorkflowExpectation coords 1 token}, StaleGeneration),
          (t {allocationLabel = StepName "other"}, InconsistentIndex),
          (t {promiseId = other}, WrongWait),
          (t {promiseId = AwakeableId UUID.nil}, PromiseMissing)
        ]
        \(bad, why) -> do
          bindTarget a bad
          unchanged a b bad (Refused (GuardRejected why))
      noWake b t

  forM_
    [ ("removed owner", "DELETE FROM keiro.keiro_workflows", OwnerMissing),
      ("shared representative", "UPDATE keiro.keiro_workflows SET stream_share=1", UnsafeOwner),
      ("shared duplicate", "UPDATE keiro.keiro_workflows SET stream_share=2", UnsafeOwner),
      ("parked owner", "UPDATE keiro.keiro_workflows SET last_error='parked: unsafe'", UnsafeOwner),
      ("other wait", "UPDATE keiro.keiro_workflows SET awaiting_awakeable_id=gen_random_uuid()", WrongWait),
      ("missing allocation", "DELETE FROM keiro.keiro_workflow_steps WHERE step_name='awkid:approval'", InconsistentIndex),
      ("existing result", "INSERT INTO keiro.keiro_workflow_steps(workflow_id,workflow_name,generation,step_name,result,recorded_at) SELECT workflow_id,workflow_name,generation,'awk:'||awaiting_awakeable_id,'null'::jsonb,now() FROM keiro.keiro_workflows", InconsistentIndex)
    ]
    \(label, change, why) ->
      it ("refuses " <> label <> " after review") do
        competing fixture \_ a b -> do
          t <- suspend a
          setup a t
          sql b change
          unchanged a b t (Refused (GuardRejected why))

  forM_ [CondemnFirst, CondemnFinal, CondemnOuter, VetoLate] \mode ->
    it ("rolls back every tentative write and permits a fresh attempt after " <> show mode) do
      competing fixture \_ a b -> do
        t <- suspend a
        setup a t
        submitWith a (approval t) mode (pure ()) `shouldReturn` if mode == VetoLate then Refused (GuardVeto "late") else Unconfirmed
        noWake b t
        Won r <- submit b (approval t)
        r.event `shouldBe` eventFor t

  it "attributes a later same-key commit during confirmation to the committing attempt only" do
    competing fixture \_ a b -> do
      t <- suspend a
      setup a t
      saved <- newEmptyMVar
      Replayed r <- submitWith a (approval t) CondemnOuter do
        Won actual <- submit b (approval t)
        putMVar saved actual
      takeMVar saved `shouldReturn` r

  it "aborts on a receipt constraint failure" do
    competing fixture \_ a b -> do
      t <- suspend a
      setup a t
      sql a "ALTER TABLE app.receipts ADD CHECK (operation <> 'A')"
      submit a (approval t) `shouldThrow` anyException
      noWake b t

  it "rolls back when the prospective event id is already occupied on another stream" do
    competing fixture \_ a b -> do
      t <- suspend a
      setup a t
      let foreignEvent = EventData (Just (eventFor t)) (EventType "reserved") A.Null Nothing Nothing Nothing
      void (run a (Store.appendToStream (StreamName "unrelated") NoStream [foreignEvent]))
      submit a (approval t) `shouldThrow` anyException
      noWake b t

  it "returns a typed journal conflict for a soft-deleted stream and rolls back settlement" do
    competing fixture \_ a b -> do
      t <- suspend a
      setup a t
      Just _ <- run b (Store.softDeleteStream (workflowStreamName name wid))
      Refused (GuardJournalConflict _) <- submit a (approval t)
      Just _ <- run b (Store.undeleteStream (workflowStreamName name wid))
      noWake b t

  forM_ ["yes", "no"] \payload ->
    it ("detects a late conflicting index insert with value " <> show payload) do
      competing fixture \controller a b -> do
        t <- suspend a
        setup a t
        now <- getCurrentTime
        let key = resultKey t.promiseId
            value = A.String payload
            row = S.WorkflowStepRow "one" "decision" 0 key value now
        script controller "SELECT pg_advisory_lock(371)"
        insert <- worker $ run b $ Store.runTransactionNoRetry do
          S.recordStepTx row
          Tx.sql "SELECT pg_advisory_xact_lock(371)"
        done <-
          ( do
              waitSql controller blocked
              pendingCall <- worker (submit a (approval t))
              waitSql controller chain
              pure pendingCall
          )
            `finally` script controller "SELECT pg_advisory_unlock(371)"
        awaitWorker insert
        awaitWorker done `shouldReturn` Refused GuardIndexConflict
        run b (S.lookupStepResult name wid 0 key) `shouldReturn` Just value
        run b (Store.runTransaction (S.deleteStepRowTx "one" "decision" 0 key))
        noWake b t

  it "condemns a lost owner comparison after append, preserving only the competing write" do
    competing fixture \controller a b -> do
      t <- suspend a
      setup a t
      script controller "BEGIN; UPDATE keiro.keiro_workflows SET awaiting_awakeable_id=NULL"
      done <- worker (submit a (approval t))
      waitSql controller blocked `finally` script controller "COMMIT"
      awaitWorker done `shouldReturn` Refused GuardOwnerChanged
      observe b 0 t.promiseId `shouldReturn` Left WrongWait
      run b (I.markInstanceSuspendedAwaiting name wid 0 (resultKey t.promiseId))
      noWake b t

  it "checks the database clock after waiting on application authority" do
    competing fixture \controller a b -> do
      t <- suspend a
      setup a t
      script controller "BEGIN; SELECT * FROM app.decisions FOR UPDATE"
      done <- worker (submit a (approval t))
      waitSql controller blocked `finally` script controller "UPDATE app.decisions SET deadline=clock_timestamp(); COMMIT"
      awaitWorker done `shouldReturn` Refused (GuardVeto "denied")
      noWake b t

  it "delivers after revival even when a stale collector resumes after the wake" do
    competing fixture \_ a b -> do
      t <- suspend a
      setup a t
      terminate a ownerKey WfFailed
      withSelected a do
        run b (I.resurrectFailedWorkflow name wid) `shouldReturn` I.WorkflowResurrected
        suspend b `shouldReturn` t
        Won _ <- submit b (approval t)
        pure ()
      Replayed _ <- submit a (approval t)
      run b (runWorkflow name wid body) `shouldReturn` Completed "yes"

  forM_ [minBound .. maxBound] \peer ->
    forM_ [True, False] \guardFirst ->
      it ("orders delivery against " <> show peer <> ", guard first = " <> show guardFirst) do
        competing fixture \controller a b -> do
          when (peer == CancelChild) do
            let parent = either (error . show) id (mkWorkflowId "parent")
            run a (runWorkflow name parent (spawnChild name wid body >>= awaitChild)) `shouldReturn` Suspended
          t <- suspend a
          setup a t
          let deliver = submit a (approval t)
              other = peerAction b t peer
              key = resultKey t.promiseId
              (trigger, predicate) = peerTrigger peer
          outcome <-
            if guardFirst
              then fst <$> ordered controller "keiro_workflow_steps" (stepIs key) deliver other
              else
                if peer == Signal
                  then do
                    -- Pause an ordinary writer *before* it acquires the step lock.
                    script controller "CREATE FUNCTION hold_signal() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_advisory_xact_lock(371); RETURN NEW; END $$; CREATE TRIGGER hold_signal BEFORE UPDATE ON keiro.keiro_awakeables FOR EACH ROW EXECUTE FUNCTION hold_signal(); SELECT pg_advisory_lock(371)"
                    done <- worker other
                    busy <- (waitSql controller blocked >> bounded deliver) `finally` script controller "SELECT pg_advisory_unlock(371)"
                    awaitWorker done
                    pure busy
                  else snd <$> orderedOn controller trigger predicate other deliver
          if guardFirst || peer == Suspend
            then do
              Won r <- pure outcome
              submit b (approval t) `shouldReturn` Replayed r
              run b (S.lookupStepResult name wid 0 key) `shouldReturn` Just (A.String "yes")
              when (peer `elem` [Suspend, CancelPromise, Signal]) (instanceStatus b ownerKey `shouldReturn` WfRunning)
            else do
              let refusal = case peer of
                    Signal -> PromiseBusy
                    Rotate -> StaleGeneration
                    CancelPromise -> PromiseCancelled
                    _ -> TerminalOwner
              outcome `shouldBe` Refused (GuardRejected refusal)
              run b (Store.runTransaction (byTarget t)) `shouldReturn` Nothing
              run b (S.lookupStepResult name wid 0 key) `shouldReturn` if peer == Signal then Just (A.String "ordinary") else Nothing
              when (peer == Signal) (submit b (approval t) `shouldReturn` Unattributed)
              when (peer == Rotate) do
                run b (runWorkflow name wid body) `shouldReturn` Suspended
                unchanged a b t (Refused (GuardRejected StaleGeneration))

  forM_ [("A", False), ("B", True), ("C", False), ("T", False), ("T", True)] \(leader, cleanupFirst) ->
    it ("attributes four contenders to " <> T.unpack leader <> ", cleanup first = " <> show cleanupFirst) do
      competing fixture \controller a b -> do
        t <- suspend a
        setup a t
        let contenders = requests t
            humans = filter ((/= "T") . operation) contenders
        [winner] <- pure (filter ((== leader) . operation) contenders)
        script controller "CREATE FUNCTION hold_winner() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_advisory_xact_lock(371); RETURN NEW; END $$; CREATE TRIGGER hold_winner BEFORE INSERT ON app.receipts FOR EACH ROW EXECUTE FUNCTION hold_winner(); SELECT pg_advisory_lock(371)"
        timer <- arm a t (if leader == "T" then "-1 second" else "2 seconds")
        confirmed <- newEmptyMVar
        release <- newEmptyMVar
        let human req = worker (submit (if req.operation == "A" then a else b) req)
            timeoutWorker = worker $ runTimer b timer \row -> do
              waitSql controller "SELECT clock_timestamp() >= deadline FROM app.decisions"
              result@(_, ack) <- fire b t Normal row
              putMVar confirmed result
              bounded (takeMVar release)
              pure ack
        (timerDone, humanDone) <-
          ( do
              started <- if leader == "T" then Left <$> timeoutWorker else Right <$> human winner
              waitSql controller blocked
              others <- traverse human (filter ((/= leader) . operation) humans)
              jobs <- case started of
                Left due -> pure (due, others)
                Right chosen -> do
                  due <- timeoutWorker
                  pure (due, chosen : others)
              waitSql controller chain
              pure jobs
          )
            `finally` script controller "SELECT pg_advisory_unlock(371)"
        outcomes <- traverse awaitWorker humanDone
        (timerResult, ack) <- bounded (takeMVar confirmed)
        let results = timerResult : outcomes
        [r] <- pure [receipt | Won receipt <- results]
        r.request `shouldBe` winner
        [receipt | Lost receipt <- results] `shouldBe` replicate 3 r
        ack `shouldBe` Just r.event
        assertWake a r
        now <- getCurrentTime
        run a (findUnfinishedWorkflowIds now) `shouldReturn` [("one", "decision")]
        let cleanup = do
              run a (runWorkflow name wid body) `shouldReturn` Completed winner.decision
              run a (Timer.cancelTimer timer.timerId) `shouldReturn` cleanupFirst
            finish = putMVar release () >> awaitWorker timerDone
        if cleanupFirst then cleanup `finally` finish else finish >> cleanup
        if cleanupFirst
          then do
            assertTimer a timer Timer.Cancelled Nothing
            run b (Timer.requeueStuckTimer timer.timerId) `shouldReturn` False
          else assertTimer a timer Timer.Fired (Just r.event)
        assertWake b r
        submit a winner `shouldReturn` Replayed r
        forM_ [winner {input = "v2"}, winner {actor = "different"}, winner {decision = "different"}, winner {binding = t {allocationLabel = StepName "other"}}] \bad ->
          submit b bad `shouldReturn` KeyConflict
        sql a "UPDATE app.decisions SET can_read=false"
        submit b winner `shouldReturn` Unconfirmed

  it "serializes a reused operation key across two different live targets" do
    competing fixture \controller a b -> do
      t <- suspend a
      setup a t
      let otherId = either (error . show) id (mkWorkflowId "two")
      run b (runWorkflow name otherId body) `shouldReturn` Suspended
      Just value <- run b (S.lookupStepResult name otherId 0 "awkid:approval")
      A.Success aid <- pure (A.fromJSON value)
      Right other <- run b (reviewAwakeable name otherId 0 (StepName "approval") aid)
      bindTarget b other
      (Won r, KeyConflict) <- ordered controller "keiro_workflow_steps" (stepIs (resultKey t.promiseId)) (submit a (approval t)) (submit b (approval other))
      assertWake a r
      run b (reviewAwakeable name otherId 0 (StepName "approval") aid) `shouldReturn` Right other

  forM_ [CondemnFirst, CondemnFinal, CondemnOuter] \mode ->
    it ("withholds timer acknowledgement after " <> show mode) do
      competing fixture \_ a b -> do
        t <- suspend a
        setup a t
        timer <- arm a t "-1 second"
        reply <- newEmptyMVar
        runTimer a timer \row -> do
          result <- fire a t mode row
          putMVar reply result
          pure (snd result)
        bounded (takeMVar reply) `shouldReturn` (Unconfirmed, Nothing)
        assertTimer b timer Timer.Firing Nothing
        noWake b t
        run b (Timer.requeueStuckTimer timer.timerId) `shouldReturn` True
        runTimer b timer (fmap snd . fire b t Normal)
        assertTimer a timer Timer.Fired (Just (eventFor t))

  it "refuses early and mismatched timer claims and retires an abandoned binding" do
    competing fixture \_ a b -> do
      t <- suspend a
      setup a t
      timer <- arm a t "1 hour"
      Just row <- run a (Timer.claimDueTimer timer.fireAt)
      fire b t Normal row `shouldReturn` (Unconfirmed, Nothing)
      sql a "UPDATE app.decisions SET deadline=clock_timestamp() - interval '1 hour'"
      current <- boundTimer b t
      let claim = row & #fireAt .~ current.fireAt
      forM_ [row, claim & #timerId .~ Timer.TimerId UUID.nil, claim & #processManagerName .~ "different", claim & #correlationId .~ "different", claim & #payload .~ A.Null] \bad ->
        fire b t Normal bad `shouldReturn` (Unconfirmed, Nothing)
      noWake b t
      run b (Timer.cancelTimer timer.timerId) `shouldReturn` True

  it "recovers a lost timeout reply after rotation, store restart and stale firing requeue" do
    withFreshDatabase fixture \connection -> do
      let open :: (Store.KirokuStore -> IO a) -> IO a
          open action = Store.withStore (Store.defaultConnectionSettings connection) action
      bytes <- open \s -> do
        t <- suspend s
        setup s t
        timer <- arm s t "-1 second"
        runTimer s timer \row -> do
          (Won _, Just _) <- fire s t Normal row
          fail "interrupted before acknowledgement"
        assertTimer s timer Timer.Firing Nothing
        Just _ <- run s (Store.runTransaction (byTarget t))
        run s (runWorkflow name wid (body >> continueAsNew () >> pure ())) `shouldReturn` ContinuedAsNew
        pure (A.encode (Request "T" "timer" "v1" "timeout" t))
      open \s -> do
        req <- either fail pure (A.eitherDecode bytes)
        Replayed r <- submit s req
        timer <- boundTimer s req.binding
        now <- getCurrentTime
        run s (Timer.requeueStuckTimers 300 (addUTCTime 600 now)) `shouldReturn` 1
        runTimer s timer (fmap snd . fire s req.binding Normal)
        assertTimer s timer Timer.Fired (Just r.event)
        assertWake s r
        run s (stepExists name wid 1 (resultKey req.binding.promiseId)) `shouldReturn` False

  it "preserves the revived suspension against a stale collection pass" do
    competing fixture \_ a b -> do
      t <- suspend a
      terminate a ownerKey WfFailed
      withSelected a do
        run b (I.resurrectFailedWorkflow name wid) `shouldReturn` I.WorkflowResurrected
        suspend b `shouldReturn` t
      observe a 0 t.promiseId `shouldReturn` Right t
      journal a ownerKey 0 >>= (`shouldSatisfy` (not . null))

  it "refuses revival during interrupted cleanup and protects a replacement from a stale collector" do
    competing fixture \_ a b -> do
      t <- suspend a
      terminate a ownerKey WfFailed
      setup a t
      withSelected a do
        failCleanup b
        collect b `shouldReturn` GC.WorkflowGcSummary 1 0
        run b (I.resurrectFailedWorkflow name wid) `shouldReturn` I.WorkflowNotFailed
        run b (stepExists name wid 0 failedStepName) `shouldReturn` True
        observe b 0 t.promiseId `shouldReturn` Left OwnerCollecting
        submit b (approval t) `shouldReturn` Refused (GuardRejected OwnerCollecting)
        sql b "DROP TRIGGER stop_cleanup ON keiro.keiro_workflows"
        collect b `shouldReturn` GC.WorkflowGcSummary 1 1
        replacement <- suspend b
        replacement.owner.incarnation `shouldNotBe` t.owner.incarnation
        replacement.owner.generation `shouldBe` 0
        terminate b ownerKey WfFailed
      run b (I.resurrectFailedWorkflow name wid) `shouldReturn` I.WorkflowResurrected
      replacement <- suspend b
      replacement.promiseId `shouldNotBe` t.promiseId

name :: WorkflowName
name = either (error . show) id (mkWorkflowName "decision")

wid :: WorkflowId
wid = either (error . show) id (mkWorkflowId "one")

ownerKey :: WorkflowKey
ownerKey = (name, wid)

resultKey :: AwakeableId -> Text
resultKey aid = awakeableStepPrefix <> awakeableIdText aid

flow :: (Workflow :> es, Store.Store :> es, IOE :> es) => (AwakeableId -> AwakeableId -> IO ()) -> Eff es Text
flow pause = do
  (a, _) <- awakeableNamed @_ @Text (StepName "other")
  (b, wait) <- awakeableNamed (StepName "approval")
  liftIO (pause a b)
  wait

body :: (Workflow :> es, Store.Store :> es, IOE :> es) => Eff es Text
body = flow (\_ _ -> pure ())

allocated :: Store.KirokuStore -> Int -> Text -> IO AwakeableId
allocated s gen label = do
  Just value <- run s (S.lookupStepResult name wid gen (awakeableAllocStepPrefix <> label))
  A.Success aid <- pure (A.fromJSON value)
  pure aid

observe :: Store.KirokuStore -> Int -> AwakeableId -> IO (Either GuardRefusal ReviewedAwakeable)
observe s gen aid = run s (reviewAwakeable name wid gen (StepName "approval") aid)

suspend :: Store.KirokuStore -> IO ReviewedAwakeable
suspend s = do
  run s (runWorkflow name wid body) `shouldReturn` Suspended
  aid <- allocated s 0 "approval"
  observe s 0 aid >>= either (fail . show) pure

withSelected :: Store.KirokuStore -> IO () -> IO ()
withSelected s action = do
  selected <- newEmptyMVar
  resume <- newEmptyMVar
  firstQuery <- newIORef True
  let pause = do
        firstCall <- atomicModifyIORef' firstQuery (\old -> (False, old))
        when firstCall (putMVar selected () >> bounded (takeMVar resume))
  now <- getCurrentTime
  done <- worker $ run s $ afterTransaction pause (GC.gcWorkflowsOnce (addUTCTime 10 now) (GC.WorkflowGcPolicy 0 10))
  (bounded (takeMVar selected) >> action) `finally` putMVar resume ()
  awaitWorker done `shouldReturn` GC.WorkflowGcSummary 1 0

-- A test application owns the decision lock, grant, deadline and immutable
-- request. The two unique keys outlive collection of the workflow.
data Request = Request
  {operation :: Text, actor :: Text, input :: Text, decision :: Text, binding :: ReviewedAwakeable}
  deriving stock (Generic, Eq, Show)
  deriving anyclass (A.ToJSON, A.FromJSON)

data Receipt = Receipt {request :: Request, attempt :: UUID.UUID, event :: EventId}
  deriving stock (Eq, Show)

data Outcome = Won Receipt | Replayed Receipt | Lost Receipt | KeyConflict | Refused (GuardFailure Text) | Unconfirmed | Unattributed
  deriving stock (Eq, Show)

data Mode = Normal | Retrying | CondemnFirst | CondemnFinal | CondemnOuter | VetoLate
  deriving stock (Eq, Show)

requests :: ReviewedAwakeable -> [Request]
requests t = [Request k who "v1" answer t | (k, who, answer) <- [("A", "local", "yes"), ("B", "remote", "yes"), ("C", "rejector", "no"), ("T", "timer", "timeout")]]

approval :: ReviewedAwakeable -> Request
approval t = Request "A" "local" "v1" "yes" t

setup :: Store.KirokuStore -> ReviewedAwakeable -> IO ()
setup s t = do
  sql
    s
    """
    CREATE SCHEMA app;
    CREATE TABLE app.decisions (
      target jsonb PRIMARY KEY, can_write boolean NOT NULL DEFAULT true, can_read boolean NOT NULL DEFAULT true,
      deadline timestamptz NOT NULL DEFAULT clock_timestamp()+interval '1 hour',
      timer uuid NOT NULL DEFAULT gen_random_uuid(), private_id uuid NOT NULL DEFAULT gen_random_uuid());
    CREATE TABLE app.receipts (
      operation text PRIMARY KEY, target jsonb NOT NULL, request jsonb NOT NULL,
      attempt uuid NOT NULL, event uuid NOT NULL);
    CREATE UNIQUE INDEX one_decision ON app.receipts
      ((target#>>'{owner,incarnation}'),(target#>>'{owner,generation}'),(target->>'awakeableId'))
    """
  bindTarget s t

bindTarget :: Store.KirokuStore -> ReviewedAwakeable -> IO ()
bindTarget s t =
  run s $
    Store.runTransaction $
      Tx.statement (A.toJSON t) $
        preparable "INSERT INTO app.decisions(target) VALUES ($1)" (param E.jsonb) D.noResult

param :: E.Value a -> E.Params a
param codec = E.param (E.nonNullable codec)

col :: D.Value a -> D.Row a
col codec = D.column (D.nonNullable codec)

byOperation :: Text -> Tx.Transaction (Maybe Receipt)
byOperation k =
  Tx.statement k $
    preparable
      "SELECT request,attempt,event FROM app.receipts WHERE operation=$1 AND target=request->'binding' AND operation=request->>'operation'"
      (param E.text)
      receiptDecoder

byTarget :: ReviewedAwakeable -> Tx.Transaction (Maybe Receipt)
byTarget t =
  Tx.statement (A.toJSON t) $
    preparable
      "SELECT request,attempt,event FROM app.receipts WHERE target=$1 AND target=request->'binding' AND operation=request->>'operation'"
      (param E.jsonb)
      receiptDecoder

receiptDecoder :: D.Result (Maybe Receipt)
receiptDecoder = D.rowMaybe $ Receipt <$> D.column (D.nonNullable (D.jsonbBytes (first T.pack . A.eitherDecodeStrict))) <*> col D.uuid <*> (EventId <$> col D.uuid)

eventFor :: ReviewedAwakeable -> EventId
eventFor (ReviewedAwakeable (WorkflowExpectation (n, w) g _) _ aid) =
  deterministicJournalId n w (fromIntegral g) (resultKey aid)

eligible :: Request -> Tx.Transaction Bool
eligible req =
  Tx.statement (A.toJSON req.binding, req.operation == "T") $
    preparable
      "SELECT can_write AND ((clock_timestamp() >= deadline) = $2) FROM app.decisions WHERE target=$1"
      (contrazip2 (param E.jsonb) (param E.bool))
      (D.singleRow (col D.bool))

reserve :: Mode -> Request -> UUID.UUID -> WakeCandidate -> Tx.Transaction (Either Text ())
reserve mode req attemptId candidate = do
  allowed <- eligible req
  if not allowed || req `notElem` requests req.binding || candidate.reviewed /= req.binding || candidate.encodedResult /= A.toJSON req.decision
    then pure (Left "denied")
    else do
      let EventId eid = candidate.wakeEventId
      count <-
        Tx.statement (req.operation, A.toJSON req.binding, A.toJSON req, attemptId, eid) $
          preparable
            "INSERT INTO app.receipts(operation,target,request,attempt,event) VALUES ($1,$2,$3,$4,$5) ON CONFLICT DO NOTHING"
            (contrazip5 (param E.text) (param E.jsonb) (param E.jsonb) (param E.uuid) (param E.uuid))
            D.rowsAffected
      when (mode == CondemnFirst) Tx.condemn
      pure (if count == 1 then Right () else Left "key taken")

submit :: Store.KirokuStore -> Request -> IO Outcome
submit s req = submitWith s req Normal (pure ())

submitWith :: Store.KirokuStore -> Request -> Mode -> IO () -> IO Outcome
submitWith s req mode beforeConfirm = do
  attemptId <- V4.nextRandom
  let finalCheck = do
        allowed <- eligible req
        when (mode == CondemnFinal) Tx.condemn
        pure (if allowed && mode /= VetoLate then Right () else Left "late")
  prepared <- run s (prepareGuardedAwakeableSignal Nothing req.binding req.decision (reserve mode req attemptId) finalCheck)
  let runner = if mode == Retrying then Store.runTransaction else Store.runTransactionNoRetry
  provisional <- run s $ runner do
    readable <- lockBinding req.binding
    existing <- byOperation req.operation
    winner <- byTarget req.binding
    case (existing, winner, readable) of
      (Nothing, Nothing, Just True) -> do
        result <- prepared
        when (mode == CondemnOuter) Tx.condemn
        pure (Just result)
      _ -> pure Nothing
  beforeConfirm
  -- Never trust a transaction's return value as proof of commit. Confirm
  -- even replayed and losing submissions on the primary, checking both keys.
  run s $ Store.runTransaction do
    readable <- lockBinding req.binding
    existing <- byOperation req.operation
    winner <- byTarget req.binding
    case (existing, winner) of
      (Just r, _) | r.request /= req -> pure KeyConflict
      _ | readable /= Just True -> pure Unconfirmed
      (_, Just r) -> do
        same <- byOperation r.request.operation
        pure $
          if same /= Just r || r.request `notElem` requests req.binding || r.event /= eventFor req.binding
            then Unconfirmed
            else
              if r.request /= req
                then Lost r
                else
                  if r.attempt /= attemptId
                    then Replayed r
                    else if provisional == Just (Right r.event) then Won r else Unconfirmed
      (_, Nothing) -> pure $ case provisional of
        Just (Left (GuardRejected PromiseCompleted)) -> Unattributed
        Just (Left reason) -> Refused reason
        _ -> Unconfirmed

lockBinding :: ReviewedAwakeable -> Tx.Transaction (Maybe Bool)
lockBinding t =
  Tx.statement (A.toJSON t) $
    preparable "SELECT can_read FROM app.decisions WHERE target=$1 FOR UPDATE" (param E.jsonb) (D.rowMaybe (col D.bool))

noWake :: Store.KirokuStore -> ReviewedAwakeable -> IO ()
noWake s t = do
  run s (Store.runTransaction (byTarget t)) `shouldReturn` Nothing
  observe s 0 t.promiseId `shouldReturn` Right t
  events <- journal s ownerKey 0
  [v | StepRecorded k v _ <- events, k == resultKey t.promiseId] `shouldBe` []

chain :: Text
chain = "SELECT EXISTS(SELECT 1 FROM pg_stat_activity a, pg_stat_activity b WHERE pg_backend_pid()=ANY(pg_blocking_pids(a.pid)) AND a.pid=ANY(pg_blocking_pids(b.pid)))"

unchanged :: Store.KirokuStore -> Store.KirokuStore -> ReviewedAwakeable -> Outcome -> IO ()
unchanged a b t expected = do
  let snapshot =
        run b $
          Store.runTransaction $
            Tx.statement () $
              preparable
                """
                SELECT jsonb_build_array(
                  (SELECT jsonb_agg(w ORDER BY workflow_id) FROM keiro.keiro_workflows w),
                  (SELECT jsonb_agg(a ORDER BY awakeable_id) FROM keiro.keiro_awakeables a),
                  (SELECT jsonb_agg(s ORDER BY generation,step_name) FROM keiro.keiro_workflow_steps s),
                  (SELECT jsonb_agg(r ORDER BY operation) FROM app.receipts r))
                """
                E.noParams
                (D.singleRow (col D.jsonb))
  state <- snapshot
  events <- journal b ownerKey 0
  submit a (approval t) `shouldReturn` expected
  snapshot `shouldReturn` state
  journal b ownerKey 0 `shouldReturn` events

-- Run the competing runtime paths without transaction retries too.
noRetry :: (Store.Store :> es) => Eff es a -> Eff es a
noRetry = interpose @Store.Store $ \env op -> case op of
  StoreEffect.RunTransaction tx -> passthrough env (StoreEffect.RunTransactionNoRetry tx)
  _ -> passthrough env op

data Peer = CancelPromise | CancelOwner | CancelChild | FailOwner | CompleteOwner | Rotate | Signal | Suspend
  deriving stock (Eq, Show, Enum, Bounded)

peerAction :: Store.KirokuStore -> ReviewedAwakeable -> Peer -> IO ()
peerAction s t peer = do
  now <- getCurrentTime
  run s $ noRetry $ case peer of
    CancelPromise -> void (cancelAwakeable t.promiseId)
    CancelOwner -> void (I.cancelWorkflow name wid)
    CancelChild -> void (I.cancelWorkflow name wid)
    FailOwner -> appendJournalEntry name wid (WorkflowFailed "failed" now)
    CompleteOwner -> appendJournalEntry name wid (WorkflowCompleted now)
    Rotate -> void (runWorkflow name wid (continueAsNew ()))
    Signal -> void (signalAwakeable t.promiseId ("ordinary" :: Text))
    Suspend -> I.markInstanceSuspendedAwaiting name wid 0 (resultKey t.promiseId)

peerTrigger :: Peer -> (Text, Text)
peerTrigger = \case
  CancelPromise -> ("UPDATE ON keiro.keiro_awakeables", "NEW.status='cancelled'")
  Suspend -> ("UPDATE ON keiro.keiro_workflows", "NEW.status='suspended'")
  Signal -> ("UPDATE ON keiro.keiro_awakeables", "NEW.status='completed'")
  FailOwner -> marker failedStepName
  CompleteOwner -> marker completedStepName
  Rotate -> marker continuedAsNewStepName
  _ -> marker cancelledStepName
  where
    marker key = ("INSERT ON keiro.keiro_workflow_steps", stepIs key)

-- The worker reads the durable binding again. The timer payload contains
-- only a private token, never the decision or the application receipt.
boundTimer :: Store.KirokuStore -> ReviewedAwakeable -> IO Timer.TimerRequest
boundTimer s t = do
  (tid, deadline, secret) <-
    run s $
      Store.runTransaction $
        Tx.statement (A.toJSON t) $
          preparable
            "SELECT timer,deadline,private_id FROM app.decisions WHERE target=$1"
            (param E.jsonb)
            (D.singleRow ((,,) <$> col D.uuid <*> col D.timestamptz <*> col D.uuid))
  pure (Timer.TimerRequest (Timer.TimerId tid) "approval" (awakeableIdText t.promiseId) deadline (A.toJSON secret) Nothing)

arm :: Store.KirokuStore -> ReviewedAwakeable -> Text -> IO Timer.TimerRequest
arm s t offset = do
  sql s ("UPDATE app.decisions SET deadline=clock_timestamp() + interval '" <> offset <> "'")
  expected <- boundTimer s t
  run s (Store.runTransaction (Timer.scheduleTimerTx expected))
  pure expected

fire :: Store.KirokuStore -> ReviewedAwakeable -> Mode -> Timer.TimerRow -> IO (Outcome, Maybe EventId)
fire s t mode row = do
  expected <- boundTimer s t
  now <-
    run s $
      Store.runTransaction $
        Tx.statement () $
          preparable "SELECT clock_timestamp()" E.noParams (D.singleRow (col D.timestamptz))
  let valid =
        row.timerId == expected.timerId
          && row.processManagerName == expected.processManagerName
          && row.correlationId == expected.correlationId
          && row.fireAt == expected.fireAt
          && row.payload == expected.payload
          && row.fireAt <= now
          && row.status == Timer.Firing
  if not valid
    then pure (Unconfirmed, Nothing)
    else do
      outcome <- submitWith s (Request "T" "timer" "v1" "timeout" t) mode (pure ())
      pure
        ( outcome,
          case outcome of
            Won r -> Just r.event
            Replayed r -> Just r.event
            Lost r -> Just r.event
            _ -> Nothing
        )

runTimer :: Store.KirokuStore -> Timer.TimerRequest -> (Timer.TimerRow -> IO (Maybe EventId)) -> IO ()
runTimer s expected callback = do
  Just claimed <- run s (Timer.runTimerWorkerWith Nothing Timer.defaultTimerWorkerOptions expected.fireAt (liftIO . callback))
  claimed.timerId `shouldBe` expected.timerId

assertTimer :: Store.KirokuStore -> Timer.TimerRequest -> Timer.TimerStatus -> Maybe EventId -> IO ()
assertTimer s expected state eid = do
  Just row <- run s (Timer.lookupTimer expected.timerId)
  (row.status, row.firedEventId) `shouldBe` (state, eid)

assertWake :: Store.KirokuStore -> Receipt -> IO ()
assertWake s r = do
  let t = r.request.binding
      value = A.toJSON r.request.decision
      key = resultKey t.promiseId
  run s (Store.runTransaction (byTarget t)) `shouldReturn` Just r
  run s (Store.runTransaction (byOperation r.request.operation)) `shouldReturn` Just r
  r.event `shouldBe` eventFor t
  Just promise <- run s (Awk.lookupAwakeable (awakeableIdToUuid t.promiseId))
  (promise.status, promise.payload) `shouldBe` (Awk.Completed, Just value)
  run s (S.lookupStepResult name wid 0 key) `shouldReturn` Just value
  raw <- run s (Store.readStreamForward (workflowGenerationStreamName name wid 0) (StreamVersion 0) 100)
  decoded <- traverse (either (fail . show) pure . decodeRecorded workflowJournalCodec) (Vector.toList raw)
  [(ev.eventId, v) | (ev, StepRecorded k v _) <- zip (Vector.toList raw) decoded, k == key] `shouldBe` [(r.event, value)]
