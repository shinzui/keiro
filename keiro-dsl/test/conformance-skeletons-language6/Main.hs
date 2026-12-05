module Main (main) where

import Control.Monad (unless)
import Skel6Aggregate.Generated.MyService.Thing.Harness (harnessAssertions)
import Skel6Workflow.Generated.MyService.HospitalTransferReservation.WorkflowFacts (WorkflowFacts (..), workflowFacts)

main :: IO ()
main = do
  mapM_ (\(label, passed) -> unless passed (fail label)) harnessAssertions
  unless (not (null workflowFacts.body)) (fail "workflow skeleton emitted no facts")
  putStrLn "PASS  Language 6 skeletons compile and expose aggregate and workflow evidence"
