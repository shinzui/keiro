module Main (main) where

import Conformance.DeclarativeRouter.Domain (TransferRouteInput (..))
import Conformance.DeclarativeRouter.Proof (sourceEvent, verifyDeclarativeRouter)
import Control.Monad (unless, void)
import Generated.TransferRouting.Hospital.Domain (HospitalCommand (RouteAcceptedTransferNeed), RouteAcceptedTransferNeedData (..))
import Generated.TransferRouting.HospitalLoad.ReadModel (hospitalLoadReadModel)
import Generated.TransferRouting.ManualHospitalRouter.Router (manualHospitalRouterWorkerOptions)
import Generated.TransferRouting.ManualHospitalRouter.RouterHarness (routerHarnessValues)
import Generated.TransferRouting.ProjectionCatalog (registerProjectionCatalog)
import Hasql.Transaction qualified as Tx
import Keiro.Command (defaultRunCommandOptions)
import Keiro.ProcessManager (PMCommand (..), PMCommandResult (..), PoisonPolicy (..), RejectedCommandPolicy (..), WorkerOptions (..))
import Keiro.ReadModel (HeadScope (CategoryVisibleHead), QueryFreshness (WaitForHead), readModelDefaultFreshness)
import Keiro.Router (Router (..), RouterResult (..), deterministicRouterCommandId, runRouterOnce)
import Keiro.Stream (streamName)
import Keiro.Test.Postgres (StoreRunner (..), withFreshResourceStore, withMigratedSuite)
import Kiroku.Store qualified as Store
import Kiroku.Store.Types (RecordedEvent (eventId), StreamName (..))
import TransferRouting.ManualHospitalRouter.RouterHoles (manualHospitalRouter)

main :: IO ()
main = withMigratedSuite $ \fixture ->
  withFreshResourceStore fixture $ \(_, runner) -> do
    assertion "router query uses its catalog-owned category-head wait" (readModelDefaultFreshness hospitalLoadReadModel == WaitForHead (CategoryVisibleHead "hospitalLoad"))
    verifyDeclarativeRouter registerCatalog runner
    verifyManualRouter runner
  where
    registerCatalog (StoreRunner runStore) = do
      registration <- expectRight =<< runStore registerProjectionCatalog
      void (expectRight registration)

verifyManualRouter :: StoreRunner -> IO ()
verifyManualRouter (StoreRunner runStore) = do
  expectRight =<< runStore (Store.runTransaction (Tx.sql "INSERT INTO public.hospital_load (hospital_id, region, available_beds, query_order) VALUES ('manual-a', 'manual', 1, 4), ('manual-b', 'manual', 2, 5)"))
  let input = TransferRouteInput "manual-transfer" "manual"
      router = manualHospitalRouter
      routerKey = router.key input
      mode = manualHospitalRouterWorkerOptions
      poisonHalts = case mode.poisonPolicy of
        PoisonHalt -> True
        _ -> False
      dispatchId stream occurrence = deterministicRouterCommandId router.name routerKey sourceEvent.eventId (StreamName stream) occurrence
      firstId = dispatchId "hospital-manual-a" 0
  commands <- expectRight =<< runStore (router.resolve input)
  first <- expectRight =<< runStore (runRouterOnce defaultRunCommandOptions router sourceEvent input)
  replay <- expectRight =<< runStore (runRouterOnce defaultRunCommandOptions router sourceEvent input)
  mapM_
    (uncurry assertion)
    [ ("custom router uses the generated name and the declared input key", router.name == "manual-hospital-router" && routerKey == "manual-transfer"),
      ("custom router uses generated rejection and poison policies", mode.rejectedCommandPolicy == RejectedDeadLetter && poisonHalts),
      ("custom router hand-owned query resolves the expected physical targets", map (\command -> streamName command.target) commands == map StreamName ["hospital-manual-a", "hospital-manual-b"]),
      ("custom router dispatches the accepted request to each resolved target", map (.command) commands == [RouteAcceptedTransferNeed (RouteAcceptedTransferNeedData "manual-transfer" "manual-a"), RouteAcceptedTransferNeed (RouteAcceptedTransferNeedData "manual-transfer" "manual-b")]),
      ("custom router redelivery confirms both target events as duplicates", firstAppended first && replayDeduplicated replay),
      ("target-keyed dispatch IDs retain target and occurrence distinctions", firstId == dispatchId "hospital-manual-a" 0 && firstId /= dispatchId "hospital-manual-b" 0 && firstId /= dispatchId "hospital-manual-a" 1),
      ("custom router harness captures resolution, dispatch and error policies", routerHarnessValues == expectedFacts)
    ]

firstAppended :: RouterResult target -> Bool
firstAppended (RouterResult [PMCommandAppended {}, PMCommandAppended {}]) = True
firstAppended _ = False

replayDeduplicated :: RouterResult target -> Bool
replayDeduplicated (RouterResult [PMCommandDuplicate {}, PMCommandDuplicate {}]) = True
replayDeduplicated _ = False

expectedFacts :: [(String, String)]
expectedFacts =
  [ ("routerName", "manual-hospital-router"),
    ("keyField", "transferNeedId"),
    ("resolveSource", "read-model hospital_load"),
    ("resolveRow", "hospitalId"),
    ("dispatchCommand", "RouteAcceptedTransferNeed"),
    ("dispatchIdInputs", "(name, key, sourceEventId, targetStreamName, occurrence)"),
    ("onDuplicate", "AckOk"),
    ("onFailed", "Retry"),
    ("rejectedPolicy", "deadLetter"),
    ("poisonPolicy", "halt")
  ]

assertion :: String -> Bool -> IO ()
assertion label condition = do
  unless condition (fail label)
  putStrLn ("PASS  " <> label)

expectRight :: (Show problem) => Either problem value -> IO value
expectRight = either (fail . show) pure
