module Main (main) where

import Conformance.DeclarativeRouter.Proof (verifyDeclarativeRouter)
import Control.Monad (void)
import Keiro.ReadModel (registerReadModel)
import Keiro.Test.Postgres (StoreRunner (..), withFreshResourceStore, withMigratedSuite)

main :: IO ()
main = withMigratedSuite $ \fixture ->
  withFreshResourceStore fixture $ \(_, runner) -> verifyDeclarativeRouter registerLegacyReadModel runner
  where
    registerLegacyReadModel (StoreRunner runStore) =
      void (either (fail . show) pure =<< runStore (registerReadModel "transfer-routing-hospital-load" 1 "fnv1a:3c07a19c552c3547"))
