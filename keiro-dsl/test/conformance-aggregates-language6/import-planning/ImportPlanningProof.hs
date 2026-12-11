module ImportPlanningProof (runProof) where

import Control.Monad (forM_, unless)
import Generated.ImportPlanningCollisions.CollisionLedger.Harness (harnessAssertions)
import System.Exit (exitFailure)

-- The fixture imports two consumer types both named Status (from the order and
-- invoice modules) and a local type named like the generated command type.
-- That the generated modules compile together is the collision proof; the
-- checks below require the harness to exercise each colliding type.
runProof :: IO ()
runProof = do
  let harnessPassed label = lookup label harnessAssertions == Just True
      checks =
        harnessAssertions
          <> [ ("CollisionLedger generated harness has assertions and every one passes", not (null harnessAssertions) && all snd harnessAssertions),
               ( "the domain, representation and projection laws run for OrderStatus, InvoiceStatus and LocalCollision",
                 and
                   [ harnessPassed (law <> ": " <> nominal)
                   | law <- ["nominal domain law", "nominal representation law", "nominal projection agreement"],
                     nominal <- ["OrderStatus", "InvoiceStatus", "LocalCollision"]
                   ]
               ),
               ("RecordedValues with both imported Status types round-trips through the generated codec", harnessPassed "golden round-trip: RecordedValues"),
               ("the Record transition carrying every colliding type is accepted", harnessPassed "accepts Record from CollisionLedgerEmpty")
             ]
  forM_ checks $ \(label, passed) ->
    putStrLn ((if passed then "PASS  " else "FAIL  ") <> label)
  unless (all snd checks) exitFailure
