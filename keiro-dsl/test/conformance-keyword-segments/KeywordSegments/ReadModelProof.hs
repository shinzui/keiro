module KeywordSegments.ReadModelProof (readModelAssertions) where

import Data.Text.Encoding (encodeUtf8)
import Generated.KeywordSegments.Nominals (parseSubscriptionId, subscriptionIdText)
import Generated.KeywordSegments.ProjectionCatalog qualified as Generated
import Generated.KeywordSegments.ValidateCustomType.ReadModel (validateCustomTypeQualifiedTable, validateCustomTypeReadModel)
import Hasql.Decoders qualified as Decoders
import Hasql.Encoders qualified as Encoders
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Keiro.Projection.Catalog qualified as Catalog
import Keiro.ReadModel qualified as ReadModel
import Keiro.ReadModel
  ( HeadScope (..),
    PositionWaitOptions (..),
    QueryCursorAuthority (..),
    QueryFreshness (..),
    ReadModelError (..),
    qualifiedTableName,
    readModelCursorAuthority,
    readModelDefaultFreshness,
    runQuery,
    runQueryWithFreshness,
  )
import Keiro.ReadModel.Rebuild qualified as Rebuild
import Keiro.Test.Postgres (StoreRunner (..), withFreshResourceStore, withMigratedSuite)
import Kiroku.Store qualified as Store
import Kiroku.Store.Subscription.Types (MissingCheckpointPolicy (FromBeginning), SubscriptionName (..))
import Kiroku.Store.Types (GlobalPosition (..))

readModelAssertions :: IO [(String, Bool)]
readModelAssertions = withMigratedSuite $ \fixture ->
  withFreshResourceStore fixture $ \(_, StoreRunner runStore) -> do
    subscription <- expectRight (parseSubscriptionId "subscription_01h455vb4pex5vsknk084sn02q")
    absent <- expectRight (parseSubscriptionId "subscription_01h455vb4pex5vsknk084sn02p")
    let model = validateCustomTypeReadModel
        query freshness = runQueryWithFreshness Nothing freshness model subscription
        waitOptions = PositionWaitOptions {target = Nothing, timeoutMicros = 0, pollMicros = 1}
    expectRight =<< runStore (Store.runTransaction $ do
      Tx.sql (encodeUtf8 ("CREATE SCHEMA billing; CREATE TABLE " <> validateCustomTypeQualifiedTable <> " (subscription_id text NOT NULL)"))
      Tx.statement (subscriptionIdText subscription) insertSubscription)
    unregistered <- expectRight =<< runStore (query Immediate)
    registration <- expectRight =<< runStore Generated.registerProjectionCatalog
    groups <- expectRight registration
    immediate <- expectRight =<< runStore (query Immediate)
    absentResult <- expectRight =<< runStore (runQueryWithFreshness Nothing Immediate model absent)
    atHead <- expectRight =<< runStore (runQuery Nothing model subscription)
    missingPosition <- expectRight =<< runStore (query (WaitForPosition waitOptions))
    pendingPosition <- expectRight =<< runStore (query (WaitForPosition waitOptions {target = Just (GlobalPosition 1)}))
    runId <- expectRight (Rebuild.mkRebuildRunId "keyword-segments-conformance")
    let startRebuild = Generated.startValidateCustomTypeRebuildRebuild (rebuildOptions runId)
        cursor = SubscriptionName "validate-custom-type-writer"
    missingCheckpoint <- expectRight =<< runStore startRebuild
    _ <- expectRight =<< (expectRight =<< runStore (Store.initializeSubscriptionCheckpoint cursor 0 FromBeginning))
    atPosition <- expectRight =<< runStore (query (WaitForPosition waitOptions {target = Just (GlobalPosition 0)}))
    rebuild <- expectRight =<< runStore startRebuild
    report <- expectRight rebuild
    rebuilt <- expectRight =<< runStore (query Immediate)
    pure
      [ ("grouped read model exposes its qualified table and schema identity", qualifiedTableName model == validateCustomTypeQualifiedTable && validateCustomTypeQualifiedTable == "\"billing\".\"validate_custom_type\"" && ReadModel.readModelVersion model == 1 && ReadModel.readModelShapeHash model == "fnv1a:3c07a19c552c3547"),
        ("grouped read model uses its catalog-owned durable cursor and head wait", readModelCursorAuthority model == DurableQueryCursor "validate-custom-type-writer" && readModelDefaultFreshness model == WaitForHead EntireVisibleLog && asyncIdentityMatches),
        ("catalog registration makes the typed query live", unregistered == Left (ReadModelUnregistered (ReadModel.readModelName model)) && length groups == 1 && immediate == Right [subscription] && absentResult == Right []),
        ("captured-head query executes at the visible head", atHead == Right [subscription]),
        ("position waits require a concrete target and report an unreached position", missingPosition == Left (ReadModelMissingPosition (ReadModel.readModelName model)) && pendingPosition == Left (ReadModelWaitTimeout (ReadModel.readModelName model) (GlobalPosition 1) (GlobalPosition 0)) && atPosition == Right [subscription]),
        ("catalog group rebuild requires its declared subscription checkpoint", missingCheckpointMatches cursor missingCheckpoint),
        ("catalog group rebuild clears its target and leaves the query live", report.rebuildGroupId == Generated.validateCustomTypeRebuildRebuildGroupId && report.runStatus == Rebuild.RebuildRunPromoted && rebuilt == Right [])
      ]
  where
    missingCheckpointMatches cursor (Left (Rebuild.CatalogRebuildStartFailed (Rebuild.RebuildSubscriptionCheckpointsMissing group [missing]))) =
      group == Generated.validateCustomTypeRebuildRebuildGroupId && missing == cursor
    missingCheckpointMatches _ _ = False
    rebuildOptions runId =
      Rebuild.defaultRebuildOptions
        Rebuild.RebuildRequest
          { rebuildRunId = runId,
            requestedBy = "keyword-segments-conformance",
            requestReason = "exercise the group rebuild for the generated read model",
            replayFrom = GlobalPosition 0
          }
    asyncIdentityMatches = case (Generated.projectionCatalogAsyncRegistrations, Generated.projectionCatalogQuerySupplies) of
      ([registration], [supply]) ->
        registration.projectionName == "validate-custom-type-writer-v1"
          && registration.subscriptionName == "validate-custom-type-writer"
          && registration.projectionId == Catalog.resolvedProjectionId supply
          && Catalog.resolvedRebuildGroupId supply == Generated.validateCustomTypeRebuildRebuildGroupId
      _ -> False
    insertSubscription =
      preparable
        ("INSERT INTO " <> validateCustomTypeQualifiedTable <> " VALUES ($1)")
        (Encoders.param (Encoders.nonNullable Encoders.text))
        Decoders.noResult

expectRight :: (Show problem) => Either problem value -> IO value
expectRight = either (fail . show) pure
