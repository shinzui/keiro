{-# LANGUAGE DeriveAnyClass #-}

module Main (main) where

import Control.Monad (unless, void, when)
import Data.Aeson (FromJSON, ToJSON)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.Text (Text)
import Effectful (Eff, IOE, liftIO, (:>))
import GHC.Generics (Generic)
import Generated.HospitalCapacity.HospitalTransferReservation.WorkflowFacts (WorkflowFacts (..), workflowFacts)
import Generated.HospitalCapacity.HospitalTransferReservation.WorkflowRuntime qualified as Runtime
import Keiro.Test.Postgres (StoreRunner (..), withFreshResourceStore, withMigratedSuite)
import Keiro.Workflow
  ( StepName (..),
    Workflow,
    WorkflowOutcome (..),
    WorkflowRunOptions (activePatches),
    continueAsNew,
    defaultWorkflowRunOptions,
    patch,
    restoreSeed,
    runWorkflowWith,
    step,
  )
import Keiro.Workflow.Awakeable (AwakeableId, signalAwakeable)
import Keiro.Workflow.Types (PatchId (..), mkWorkflowId)
import Kiroku.Store.Effect (Store)

newtype RolloverSeed = RolloverSeed Text
  deriving stock (Generic)
  deriving anyclass (FromJSON, ToJSON)

main :: IO ()
main = do
  proveWorkflowFacts
  withMigratedSuite $ \fixture ->
    withFreshResourceStore fixture $ \(_handle, StoreRunner runStore) -> do
      returnedId <- newIORef Nothing
      workflowId <- expectRight (mkWorkflowId "language-6-reservation")
      let options = Runtime.withDeclaredPatches defaultWorkflowRunOptions
          runReservation = expectRight =<< runStore (runWorkflowWith options Runtime.workflowName workflowId (reservationWorkflow returnedId))

      first <- runReservation
      assert "generated await allocates a durable opaque ID" (first == Suspended)

      allocated <- readIORef returnedId >>= maybe (fail "no generated await ID") pure
      signalled <- expectRight =<< runStore (signalAwakeable allocated ("confirmed" :: Text))
      assert "signalling that exact ID transitions the durable row" signalled

      second <- runReservation
      assert "filled workflow resumes and continues as new" (second == ContinuedAsNew)

      third <- runReservation
      assert "the next generation restores the delivered payload in its seed" (third == Completed "confirmed summary after first-generation")

      completionId <- expectRight (mkWorkflowId "language-6-completion")
      completionAwait <- newIORef Nothing
      let runCompletion = expectRight =<< runStore (runWorkflowWith options Runtime.workflowName completionId (awaitConfirmation completionAwait))
      suspended <- runCompletion
      assert "a generated await also suspends a single-generation workflow" (suspended == Suspended)
      completionSignal <- readIORef completionAwait >>= maybe (fail "no generated completion await ID") pure
      transitioned <- expectRight =<< runStore (signalAwakeable completionSignal ("confirmed" :: Text))
      assert "signalling the single-generation await transitions the row" transitioned
      completed <- runCompletion
      assert "the single-generation workflow completes with the delivered payload" (completed == Completed "confirmed")

proveWorkflowFacts :: IO ()
proveWorkflowFacts = do
  let expected =
        WorkflowFacts
          { name = "hospital-transfer-reservation",
            idVia = "idText",
            idField = "reservationId",
            body =
              [ "step:create-transfer-hold",
                "patch:fraud-check-v2(step:fraud-check)",
                "await:reservation-confirmation",
                "step:release-or-retain-capacity",
                "step:summarize-reservation",
                "continueAsNew:RolloverSeed"
              ],
            awaitLabels = ["reservation-confirmation"],
            patchIds = ["fraud-check-v2"]
          }
      options = Runtime.withDeclaredPatches defaultWorkflowRunOptions
  assert "workflow facts pin the complete declared structure" (workflowFacts == expected)
  assert "workflow runtime preserves declared await and patch keys"
    ( Runtime.awaitLabels == ["reservation-confirmation"]
        && Runtime.declaredPatchStepNames == ["patch:fraud-check-v2"]
        && activePatches options == Runtime.declaredPatches
    )

reservationWorkflow :: (Workflow :> es, Store :> es, IOE :> es) => IORef (Maybe AwakeableId) -> Eff es Text
reservationWorkflow returnedId = do
  RolloverSeed seed <- restoreSeed (RolloverSeed "first-generation")
  if seed == "first-generation"
    then do
      _ <- step (StepName "create-transfer-hold") (pure ("hold" :: Text))
      fraudCheckActive <- patch (PatchId "fraud-check-v2")
      when fraudCheckActive $
        void (step (StepName "fraud-check") (pure ("clear" :: Text)))
      confirmed <- awaitConfirmation returnedId
      _ <- step (StepName "release-or-retain-capacity") (pure ("released" :: Text))
      summary <- step (StepName "summarize-reservation") (pure (confirmed <> " summary"))
      continueAsNew (RolloverSeed (summary <> " after " <> seed))
    else pure seed

awaitConfirmation :: (Workflow :> es, Store :> es, IOE :> es) => IORef (Maybe AwakeableId) -> Eff es Text
awaitConfirmation returnedId = do
  (awakeableId, waitForConfirmation) <- Runtime.allocateDeclaredAwait Runtime.reservationConfirmationAwait
  liftIO (writeIORef returnedId (Just awakeableId))
  waitForConfirmation

expectRight :: (Show problem) => Either problem value -> IO value
expectRight = either (fail . show) pure

assert :: String -> Bool -> IO ()
assert label passed = do
  unless passed (fail label)
  putStrLn ("PASS  " <> label)
