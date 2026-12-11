module Main (main) where

import Control.Monad (unless)
import Skel6Aggregate.Generated.MyService.Thing.Harness (harnessAssertions)
import Skel6Fragment.Generated.MyExtension.ReviewFlows.FragmentFacts qualified as Fragment
import Skel6Readmodel.Generated.MyService.Reservations.ReadModelTable (reservationsQualifiedTable)
import Skel6Workflow.Generated.MyService.HospitalTransferReservation.WorkflowFacts (WorkflowFacts (..), workflowFacts)

main :: IO ()
main = do
  mapM_ (\(label, passed) -> unless passed (fail label)) harnessAssertions
  unless (not (null workflowFacts.body)) (fail "workflow skeleton emitted no facts")
  unless (Fragment.fragmentFacts.awaits == ["review-decision"]) (fail "fragment skeleton emitted unexpected facts")
  reservationsQualifiedTable `seq` pure ()
  putStrLn "PASS  Language 6 skeletons compile and expose aggregate, workflow, fragment and read-model evidence"
