-- Hand-owned custom routing for the Language 6 conformance fixture.
module TransferRouting.ManualHospitalRouter.RouterHoles (manualHospitalRouter) where

import Conformance.DeclarativeRouter.Domain (HospitalLoadRow (..), TransferRouteInput (..))
import Effectful (IOE, liftIO, (:>))
import Generated.TransferRouting.Hospital.Domain
import Generated.TransferRouting.Hospital.EventStream (hospitalCommandCategory, hospitalEventStream)
import Generated.TransferRouting.HospitalLoad.ReadModel (hospitalLoadReadModel)
import Generated.TransferRouting.ManualHospitalRouter.Router (manualHospitalRouterName)
import Keiki.Core (HsPred)
import Keiro.ProcessManager (PMCommand (..))
import Keiro.ReadModel (runQuery)
import Keiro.Router (Router (..))
import Keiro.Stream (entityStream)
import Kiroku.Store.Effect (Store)

manualHospitalRouter ::
  (IOE :> es, Store :> es) =>
  Router TransferRouteInput (HsPred HospitalRegs HospitalCommand) HospitalRegs HospitalVertex HospitalCommand HospitalEvent es
manualHospitalRouter =
  Router
    { name = manualHospitalRouterName,
      key = (.transferNeedId),
      resolve = \input -> do
        queried <- runQuery Nothing hospitalLoadReadModel input
        rows <- either (liftIO . fail . show) pure queried
        pure
          [ PMCommand
              (entityStream hospitalCommandCategory row.hospitalId)
              (RouteAcceptedTransferNeed (RouteAcceptedTransferNeedData input.transferNeedId row.hospitalId))
          | row <- rows,
            row.region == input.region,
            row.availableBeds > 0
          ],
      targetEventStream = hospitalEventStream,
      targetProjections = const []
    }
