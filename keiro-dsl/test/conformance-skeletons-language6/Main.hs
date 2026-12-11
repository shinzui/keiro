module Main (main) where

import Control.Monad (forM_, unless)
import Skel6Aggregate.Generated.MyService.Thing.Harness (harnessAssertions)
import Skel6Fragment.Generated.MyExtension.ReviewFlows.FragmentFacts qualified as Fragment
import Skel6Readmodel.Generated.MyService.Reservations.ReadModelTable (reservationsQualifiedTable)
import Skel6Workflow.Generated.MyService.HospitalTransferReservation.WorkflowFacts (WorkflowFacts (..), workflowFacts)
import System.Exit (exitFailure)

-- Every starter skeleton (aggregate, contract, emit, fragment, intake, process,
-- read model, router, workflow and work queue) is compiled into this suite;
-- the checks below exercise the evidence the starters expose at run time.
main :: IO ()
main = do
  let skeletonChecks =
        [ ("aggregate skeleton harness has assertions and every one passes", not (null harnessAssertions) && all snd harnessAssertions),
          ("workflow skeleton emits workflow facts", not (null workflowFacts.body)),
          ("fragment skeleton awaits exactly review-decision", Fragment.fragmentFacts.awaits == ["review-decision"]),
          ("read-model skeleton qualifies its table in the service schema", reservationsQualifiedTable == "\"my_service\".\"reservations\"")
        ]
      checks =
        harnessAssertions
          <> skeletonChecks
          <> [("Language 6 skeletons compile and expose aggregate, workflow, fragment and read-model evidence", all snd skeletonChecks)]
  forM_ checks $ \(label, passed) ->
    putStrLn ((if passed then "PASS  " else "FAIL  ") <> label)
  unless (all snd checks) exitFailure
