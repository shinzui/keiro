{-# LANGUAGE BlockArguments #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE TypeOperators #-}

module WorkflowBench (workflowBenchmark) where

import BenchSetup (nextBoundedIteration, selectedBracket, selectedWithCleanup, setupTrace)
import Control.Monad (forM, replicateM_, unless, void)
import Data.IORef (newIORef, readIORef)
import Data.Int (Int64)
import Data.Set qualified as Set
import Data.Text qualified as Text
import Effectful (Eff, IOE, (:>))
import Effectful.Error.Static (Error)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (preparable)
import Keiro.Prelude (liftIO, (&), (.~))
import Keiro.Test.Postgres (checkpointBenchmarkStore)
import Keiro.Workflow qualified as Workflow
import Kiroku.Store qualified as Store
import Test.Tasty.Bench (Benchmark, bench, bgroup, nfIO)
import "hasql-transaction" Hasql.Transaction qualified as Tx

workflowBenchmark :: ((Store.KirokuStore -> IO ()) -> IO ()) -> Benchmark
workflowBenchmark acquire =
  bgroup
    "workflow"
    [ bgroup "fresh" [selectedBracket acquire $ \store -> fresh store "fresh" "steps-16" 17 (runSteps store)],
      bgroup "replay" [selectedBracket acquire replay],
      bgroup "suspend" [selectedBracket acquire $ \store -> fresh store "suspend" "await-1" 1 (suspend store)],
      bgroup "patch" [selectedBracket acquire $ \store -> fresh store "patch" "steps-4" 7 (runPatched store)]
    ]
  where
    checked :: Store.KirokuStore -> Eff '[Store.Store, Error Store.StoreError, IOE] a -> IO a
    checked store action = Store.runStoreIO store action >>= either (fail . show) pure

    name scenario = requireWorkflowName ("bench.workflow." <> Text.pack scenario)
    steps :: (Workflow.Workflow :> es) => Int -> (Int -> Eff es Int) -> Eff es Int
    steps count valueAt = sum <$> forM [1 .. count] (\i -> Workflow.step (Workflow.StepName ("step-" <> Text.pack (show i))) (valueAt i))

    runSteps store scenario wid = do
      result <- checked store $ Workflow.runWorkflow (name scenario) wid (steps 16 pure)
      unless (result == Workflow.Completed (136 :: Int)) (fail "workflow benchmark did not complete sixteen steps")

    suspend store scenario wid = do
      result <- checked store $ Workflow.runWorkflow (name scenario) wid do
        void $ Workflow.step (Workflow.StepName "before-await") (pure (1 :: Int))
        Workflow.awaitStep @_ @Int (Workflow.StepName "hold") (pure ())
      unless (result == Workflow.Suspended) (fail "workflow benchmark did not suspend")

    runPatched store scenario wid = do
      let patchId = Workflow.PatchId "benchmark-v1"
          options = Workflow.defaultWorkflowRunOptions & #activePatches .~ Set.singleton patchId
      result <- checked store $ Workflow.runWorkflowWith options (name scenario) wid do
        active <- Workflow.patch patchId
        unless active (liftIO (fail "workflow benchmark patch inactive"))
        steps 4 pure
      unless (result == Workflow.Completed (10 :: Int)) (fail "workflow benchmark did not complete patched steps")

    fresh store scenario label eventsPerRun run = selectedWithCleanup setup check $ \ ~(counter, _) ->
      bench label $ nfIO (measure counter)
      where
        budget = 100000 `div` eventsPerRun
        measure counter = do
          index <- nextBoundedIteration scenario budget counter
          run scenario (requireWorkflowId (Text.pack (show index)))
        setup = do
          checkpointBenchmarkStore store
          before <- counts store
          counter <- newIORef 0
          replicateM_ 3 (measure counter)
          pure (counter, before)
        check (counter, (streamsBefore, eventsBefore)) = do
          iterations <- readIORef counter
          (streams, events) <- counts store
          let retainedStreams = streams - streamsBefore
              retainedEvents = events - eventsBefore
          setupTrace "workflow" scenario ("iterations=" <> show iterations <> " streams=" <> show retainedStreams <> " events=" <> show retainedEvents)
          unless (retainedStreams == fromIntegral iterations && retainedEvents == fromIntegral (iterations * eventsPerRun)) $
            fail ("workflow benchmark growth mismatch in " <> scenario <> ": " <> show (iterations, retainedStreams, retainedEvents))

    replay store = selectedWithCleanup setup check $ \_ -> bench "steps-16" (nfIO replaySteps)
      where
        scenario = "replay"
        wid = requireWorkflowId "seed"
        setup = do
          checkpointBenchmarkStore store
          runSteps store scenario wid
          before <- counts store
          replicateM_ 3 replaySteps
          pure before
        check before = do
          after <- counts store
          setupTrace "workflow" scenario ("before=" <> show before <> " after=" <> show after)
          unless (after == before) (fail "workflow replay benchmark appended rows")
        replaySteps = do
          result <- checked store $ Workflow.runWorkflow (name scenario) wid (steps 16 (const (liftIO (fail "workflow replay benchmark executed a step"))))
          unless (result == Workflow.Completed (136 :: Int)) (fail "workflow benchmark replay returned the wrong result")

    counts :: Store.KirokuStore -> IO (Int64, Int64)
    counts store =
      checked store $
        Store.runTransaction $
          Tx.statement () $
            preparable
              "SELECT (SELECT count(*) FROM streams), (SELECT count(*) FROM events)"
              E.noParams
              (D.singleRow ((,) <$> D.column (D.nonNullable D.int8) <*> D.column (D.nonNullable D.int8)))

requireWorkflowName :: Text.Text -> Workflow.WorkflowName
requireWorkflowName = either (error . show) Prelude.id . Workflow.mkWorkflowDefinitionName

requireWorkflowId :: Text.Text -> Workflow.WorkflowId
requireWorkflowId = either (error . show) Prelude.id . Workflow.mkWorkflowId
