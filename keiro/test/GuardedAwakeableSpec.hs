{-# LANGUAGE BlockArguments #-}
{-# LANGUAGE OverloadedRecordDot #-}

module GuardedAwakeableSpec (spec) where

import Control.Concurrent.MVar
import Control.Exception (finally)
import Control.Monad (forM_, void, when)
import Data.Aeson qualified as A
import Data.IORef (atomicModifyIORef', newIORef)
import Data.Text (Text)
import Data.Time (addUTCTime, getCurrentTime)
import Effectful (Eff, IOE, (:>))
import GuardedCatalogSpec (awaitWorker)
import Keiro.Prelude (liftIO)
import Keiro.Test.Postgres
import Keiro.Workflow
import Keiro.Workflow.Awakeable
import Keiro.Workflow.Gc qualified as GC
import Keiro.Workflow.Instance qualified as I
import Keiro.Workflow.Schema qualified as S
import Kiroku.Store qualified as Store
import OpenTelemetry.Trace qualified as Trace
import ReviewedCancellationSpec (afterTransaction, bounded, collect, competing, failCleanup, journal, rotate, run, sql, terminate, worker)
import Test.Hspec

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
      withSelected a do
        failCleanup b
        collect b `shouldReturn` GC.WorkflowGcSummary 1 0
        run b (I.resurrectFailedWorkflow name wid) `shouldReturn` I.WorkflowNotFailed
        run b (stepExists name wid 0 failedStepName) `shouldReturn` True
        observe b 0 t.promiseId `shouldReturn` Left OwnerCollecting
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
        first <- atomicModifyIORef' firstQuery (\old -> (False, old))
        when first (putMVar selected () >> bounded (takeMVar resume))
  now <- getCurrentTime
  done <- worker $ run s $ afterTransaction pause (GC.gcWorkflowsOnce (addUTCTime 10 now) (GC.WorkflowGcPolicy 0 10))
  (bounded (takeMVar selected) >> action) `finally` putMVar resume ()
  awaitWorker done `shouldReturn` GC.WorkflowGcSummary 1 0
