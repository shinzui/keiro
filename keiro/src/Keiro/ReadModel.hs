-- | Query definitions for catalog-managed projections. Immediate reads query
-- the registered table directly. Waiting reads use the supplying projection's
-- durable cursor and a captured head or caller-provided position.
module Keiro.ReadModel
  ( -- * Definition
    ReadModel,
    ReadModelBlueprint (..),
    QueryCursorAuthority (..),
    ReadModelDefinitionError (..),
    immediateReadModel,
    headWaitingReadModel,
    positionWaitingReadModel,
    readModelBlueprint,
    readModelName,
    readModelVersion,
    readModelShapeHash,
    readModelCursorAuthority,
    readModelDefaultFreshness,
    qualifiedTableName,

    -- * Freshness
    QueryFreshness (..),
    HeadScope (..),
    defaultHeadWaitOptions,
    PositionWaitOptions (..),

    -- * Querying
    runQuery,
    runQueryWithFreshness,
    waitFor,
    subscriptionPositionFromInventory,
    readSubscriptionPosition,
    storeHeadPosition,
    categoryHeadPosition,

    -- * Errors
    ReadModelError (..),

    -- * Schema lifecycle
    module Keiro.ReadModel.Schema,
  )
where

import Control.Concurrent (threadDelay)
import Data.Text qualified as Text
import Data.Time.Clock (diffUTCTime)
import Data.Vector qualified as Vector
import Effectful (Eff, IOE, (:>))
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (Statement, preparable)
import Keiro.Connection (qualifyTable)
import Keiro.Prelude
import Keiro.ReadModel.Schema
import Keiro.Telemetry (KeiroMetrics, recordProjectionWaitTimeouts)
import Kiroku.Store.Effect (Store)
import Kiroku.Store.Read (visibleGlobalHeadPosition)
import Kiroku.Store.Subscription
  ( SubscriptionCheckpoint (..),
    SubscriptionCheckpointInventory (..),
    SubscriptionName (..),
    subscriptionCheckpointInventory,
  )
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (GlobalPosition (..))
import "hasql-transaction" Hasql.Transaction qualified as Tx
import Prelude qualified

-- | A queryable projection with an established default freshness.
data ReadModel q r = ReadModel
  { modelName :: !Text,
    modelTable :: !Text,
    modelSchema :: !Text,
    modelVersion :: !Int,
    modelShapeHash :: !Text,
    modelCursorAuthority :: !QueryCursorAuthority,
    modelFreshness :: !QueryFreshness,
    modelQuery :: !(q -> Tx.Transaction r)
  }

readModelBlueprint :: ReadModel q r -> ReadModelBlueprint q r
readModelBlueprint model =
  ReadModelBlueprint
    { name = modelName model,
      tableName = modelTable model,
      schema = modelSchema model,
      version = modelVersion model,
      shapeHash = modelShapeHash model,
      cursorAuthority = modelCursorAuthority model,
      query = modelQuery model
    }

readModelName :: ReadModel q r -> Text
readModelName = modelName

readModelVersion :: ReadModel q r -> Int
readModelVersion = modelVersion

readModelShapeHash :: ReadModel q r -> Text
readModelShapeHash = modelShapeHash

-- | The cursor capability available to a read model. Immediate queries need no
-- cursor. Head and caller-position waits require exactly one durable cursor
-- whose checkpoint represents the projection supplying the model.
data QueryCursorAuthority
  = NoQueryCursor
  | DurableQueryCursor !Text
  deriving stock (Generic, Eq, Show)

-- | Honest construction input for a 'ReadModel'. It contains query identity,
-- schema, and SQL without requiring legacy consistency fields or a fictional
-- subscription name for an inline model.
data ReadModelBlueprint q r = ReadModelBlueprint
  { name :: !Text,
    tableName :: !Text,
    schema :: !Text,
    version :: !Int,
    shapeHash :: !Text,
    cursorAuthority :: !QueryCursorAuthority,
    query :: !(q -> Tx.Transaction r)
  }
  deriving stock (Generic)

-- | Why an honest read-model definition could not be constructed.
data ReadModelDefinitionError
  = -- | A waiting default was requested for a model without a durable cursor:
    -- model name and requested freshness.
    ReadModelDefinitionMissingCursor !Text !QueryFreshness
  | -- | A position-waiting default omitted its required target: model name.
    ReadModelDefinitionMissingPosition !Text
  deriving stock (Generic, Eq, Show)

-- | What, if anything, a query waits for before executing its SQL.
data QueryFreshness
  = Immediate
  | WaitForHead !HeadScope
  | WaitForPosition !PositionWaitOptions
  deriving stock (Generic, Eq, Show)

-- | The visible event-log boundary captured by 'WaitForHead'.
data HeadScope
  = EntireVisibleLog
  | CategoryVisibleHead !Text
  deriving stock (Generic, Eq, Ord, Show)

-- | Build a read model whose default query executes immediately. The model may
-- still retain a durable cursor for caller-selected position waits.
immediateReadModel :: ReadModelBlueprint q r -> ReadModel q r
immediateReadModel = modelWithFreshness Immediate

-- | Build a read model whose default query waits for a captured visible head.
-- A durable cursor is required because an inline-only model has nothing that
-- can advance while the query waits.
headWaitingReadModel ::
  HeadScope ->
  ReadModelBlueprint q r ->
  Either ReadModelDefinitionError (ReadModel q r)
headWaitingReadModel scope blueprint =
  requireCursor blueprint (WaitForHead scope)

-- | Build a read model whose default query waits for a concrete caller-supplied
-- position. Both a durable cursor and a non-'Nothing' target are required.
positionWaitingReadModel ::
  PositionWaitOptions ->
  ReadModelBlueprint q r ->
  Either ReadModelDefinitionError (ReadModel q r)
positionWaitingReadModel options blueprint =
  case options ^. #target of
    Nothing -> Left (ReadModelDefinitionMissingPosition (blueprint ^. #name))
    Just _ -> requireCursor blueprint (WaitForPosition options)

readModelCursorAuthority :: ReadModel q r -> QueryCursorAuthority
readModelCursorAuthority = modelCursorAuthority

readModelDefaultFreshness :: ReadModel q r -> QueryFreshness
readModelDefaultFreshness = modelFreshness

requireCursor ::
  ReadModelBlueprint q r ->
  QueryFreshness ->
  Either ReadModelDefinitionError (ReadModel q r)
requireCursor blueprint freshness =
  case blueprint ^. #cursorAuthority of
    NoQueryCursor ->
      Left (ReadModelDefinitionMissingCursor (blueprint ^. #name) freshness)
    DurableQueryCursor _ -> Right (modelWithFreshness freshness blueprint)

modelWithFreshness :: QueryFreshness -> ReadModelBlueprint q r -> ReadModel q r
modelWithFreshness freshness ReadModelBlueprint {name, tableName, schema, version, shapeHash, cursorAuthority, query} =
  ReadModel name tableName schema version shapeHash cursorAuthority freshness query

-- | The read model's fully-qualified, double-quoted table reference
-- @"schema"."table"@, for interpolation into the application's projection SQL.
qualifiedTableName :: ReadModel q r -> Text
qualifiedTableName model = qualifyTable (modelSchema model) (modelTable model)

-- | Parameters for a 'WaitForPosition' query.
--
-- * 'target' — the 'GlobalPosition' the projection must reach. Waiting queries
--   require a concrete target.
-- * 'timeoutMicros' — give up after this long with 'ReadModelWaitTimeout'.
-- * 'pollMicros' — delay between subscription-position checks.
data PositionWaitOptions = PositionWaitOptions
  { target :: !(Maybe GlobalPosition),
    timeoutMicros :: !Int,
    pollMicros :: !Int
  }
  deriving stock (Generic, Eq, Show)

-- | Default bounds for a captured head wait.
defaultHeadWaitOptions :: PositionWaitOptions
defaultHeadWaitOptions =
  PositionWaitOptions
    { target = Nothing,
      timeoutMicros = 5000000,
      pollMicros = 10000
    }

-- | Why a read-model query could not run.
data ReadModelError
  = -- | No registry row exists for the model. Register it once at projection
    --       startup with Keiro.ReadModel.Rebuild.registerProjectionCatalog.
    ReadModelUnregistered !Text
  | -- | A predecessor registered the model without a projection catalog.
    ReadModelRetiredRegistration !Text
  | -- | The registered schema (version or shape hash) differs from the
    --       model's current definition: name, expected vs. found version, then
    --       expected vs. found shape hash. The model must be rebuilt.
    ReadModelStaleSchema !Text !Int !Int !Text !Text
  | -- | A 'WaitForPosition' query timed out: model name, target position, and
    --       the last observed subscription position.
    ReadModelWaitTimeout !Text !GlobalPosition !GlobalPosition
  | -- | The model is registered but not 'Live' (e.g. rebuilding or
    --       abandoned): name and current status.
    ReadModelNotLive !Text !ReadModelStatus
  | -- | A wait was requested for a model with no durable cursor:
    --       model name and requested freshness.
    ReadModelMissingCursor !Text !QueryFreshness
  | -- | A truthful position wait omitted its required target: model name.
    ReadModelMissingPosition !Text
  deriving stock (Generic, Eq, Show)

-- | Query a read model using its default freshness.
runQuery ::
  (IOE :> es, Store :> es) =>
  Maybe KeiroMetrics ->
  ReadModel q r ->
  q ->
  Eff es (Either ReadModelError r)
runQuery metrics readModel =
  runQueryWithFreshness metrics (readModelDefaultFreshness readModel) readModel

-- | Query a read model with an honest freshness override. 'Immediate' runs
-- after schema and liveness validation without polling. Waiting modes require
-- a durable cursor; 'WaitForPosition' additionally requires a concrete target.
runQueryWithFreshness ::
  (IOE :> es, Store :> es) =>
  Maybe KeiroMetrics ->
  QueryFreshness ->
  ReadModel q r ->
  q ->
  Eff es (Either ReadModelError r)
runQueryWithFreshness metrics freshness readModel input =
  runValidatedQuery readModel input (waitForFreshness metrics freshness readModel)

runValidatedQuery ::
  (Store :> es) =>
  ReadModel q r ->
  q ->
  Eff es (Either ReadModelError ()) ->
  Eff es (Either ReadModelError r)
runValidatedQuery readModel input waitAction = do
  schemaCheck <- ensureReadModel readModel
  case schemaCheck of
    Left err -> pure (Left err)
    Right () -> do
      waitResult <- waitAction
      case waitResult of
        Left err -> pure (Left err)
        Right () -> Right <$> runTransaction (modelQuery readModel input)

-- | Block until the model's durable cursor has advanced to @targetPosition@,
-- polling at 'pollMicros' intervals. Returns @Right ()@ once caught up, or
-- 'ReadModelWaitTimeout' if 'timeoutMicros' elapses first. A model without a
-- durable cursor fails fast with 'ReadModelMissingCursor' without polling or
-- recording a timeout metric.
waitFor ::
  (IOE :> es, Store :> es) =>
  Maybe KeiroMetrics ->
  PositionWaitOptions ->
  ReadModel q r ->
  GlobalPosition ->
  Eff es (Either ReadModelError ())
waitFor metrics options readModel targetPosition =
  withCursor
    (WaitForPosition (options & #target ?~ targetPosition))
    readModel
    (\cursor -> waitForCursor metrics options readModel cursor targetPosition)

waitForCursor ::
  (IOE :> es, Store :> es) =>
  Maybe KeiroMetrics ->
  PositionWaitOptions ->
  ReadModel q r ->
  Text ->
  GlobalPosition ->
  Eff es (Either ReadModelError ())
waitForCursor metrics options readModel cursor targetPosition = do
  started <- liftIO getCurrentTime
  poll started (GlobalPosition 0)
  where
    poll started observed = do
      current <- readSubscriptionPosition cursor
      let observed' = fromMaybe observed current
      if observed' >= targetPosition
        then pure (Right ())
        else do
          now <- liftIO getCurrentTime
          let elapsedMicros =
                Prelude.floor
                  (diffUTCTime now started Prelude.* 1000000)
          if elapsedMicros >= options ^. #timeoutMicros
            then do
              -- A genuine give-up: bump keiro.projection.wait.timeouts (no-op
              -- under a 'Nothing' handle) before surfacing the timeout.
              recordProjectionWaitTimeouts metrics 1
              pure
                (Left (ReadModelWaitTimeout (readModelName readModel) targetPosition observed'))
            else do
              liftIO (threadDelay (options ^. #pollMicros))
              poll started observed'

-- Note: the read model's 'schema' field is deliberately NOT persisted here. The
-- registry keys on name/version/shapeHash/status (the model's schema identity);
-- where the application's data table physically lives is a deployment/wiring
-- concern, not part of that identity. See EP-4's Decision Log.
ensureReadModel ::
  (Store :> es) =>
  ReadModel q r ->
  Eff es (Either ReadModelError ())
ensureReadModel readModel = do
  found <- lookupReadModel (readModelName readModel)
  pure $ case found of
    Just metadata -> validateMetadata readModel metadata
    Nothing -> Left (ReadModelUnregistered (readModelName readModel))

validateMetadata :: ReadModel q r -> ReadModelMetadata -> Either ReadModelError ()
validateMetadata readModel metadata
  | "$legacy-read-model:" `Text.isPrefixOf` (metadata ^. #rebuildGroupId) =
      Left (ReadModelRetiredRegistration (readModelName readModel))
  | metadata ^. #version /= readModelVersion readModel =
      stale
  | metadata ^. #shapeHash /= readModelShapeHash readModel =
      stale
  | metadata ^. #status /= Live =
      Left (ReadModelNotLive (readModelName readModel) (metadata ^. #status))
  | otherwise =
      Right ()
  where
    stale =
      Left
        ( ReadModelStaleSchema
            (readModelName readModel)
            (readModelVersion readModel)
            (metadata ^. #version)
            (readModelShapeHash readModel)
            (metadata ^. #shapeHash)
        )

waitForFreshness ::
  (IOE :> es, Store :> es) =>
  Maybe KeiroMetrics ->
  QueryFreshness ->
  ReadModel q r ->
  Eff es (Either ReadModelError ())
waitForFreshness _ Immediate _ = pure (Right ())
waitForFreshness metrics requested@(WaitForHead scope) readModel =
  withCursor requested readModel $ \cursor -> do
    target <- case scope of
      EntireVisibleLog -> storeHeadPosition
      CategoryVisibleHead category -> categoryHeadPosition category
    waitForCursor
      metrics
      (defaultHeadWaitOptions & #target ?~ target)
      readModel
      cursor
      target
waitForFreshness metrics requested@(WaitForPosition options) readModel =
  case options ^. #target of
    Nothing -> pure (Left (ReadModelMissingPosition (readModelName readModel)))
    Just targetPosition ->
      withCursor requested readModel $ \cursor ->
        waitForCursor metrics options readModel cursor targetPosition

withCursor ::
  (Applicative f) =>
  QueryFreshness ->
  ReadModel q r ->
  (Text -> f (Either ReadModelError ())) ->
  f (Either ReadModelError ())
withCursor requested readModel action =
  case readModelCursorAuthority readModel of
    NoQueryCursor ->
      pure (Left (ReadModelMissingCursor (readModelName readModel) requested))
    DurableQueryCursor cursor -> action cursor

readSubscriptionPosition ::
  (Store :> es) =>
  Text ->
  Eff es (Maybe GlobalPosition)
readSubscriptionPosition name =
  subscriptionPositionFromInventory (SubscriptionName name)
    <$> subscriptionCheckpointInventory

-- | Derive one subscription's durable position from a captured inventory.
-- Consumer-group members share the subscription name, so the subscription-wide
-- position is the slowest member's checkpoint. A missing durable row is
-- represented by 'Nothing', not a synthetic position zero.
subscriptionPositionFromInventory ::
  SubscriptionName ->
  SubscriptionCheckpointInventory ->
  Maybe GlobalPosition
subscriptionPositionFromInventory wanted inventory =
  minimumMay
    [ position
    | SubscriptionCheckpoint name _member position _updatedAt <-
        Vector.toList (checkpoints inventory),
      name == wanted
    ]
  where
    minimumMay [] = Nothing
    minimumMay positions = Just (Prelude.minimum positions)

-- | The global position of the newest visible event in the @$all@ stream, or
-- @GlobalPosition 0@ when no event is visible. This is deliberately not
-- Kiroku's authoritative @$all@ append counter (the inventory's
-- 'Kiroku.Store.Subscription.storePosition'), which counts hard-deleted
-- events: subscription checkpoints advance only at delivered batch tails, so
-- after tail hard-deletion (for example workflow GC) the authoritative
-- counter is unreachable until an unrelated append lands, while the visible
-- head is reachable by any caught-up subscription. Kiroku observes this with
-- one payload-free statement through its public Store effect;
-- Catalog group promotion guards transactionally on the same
-- visible-head basis.
storeHeadPosition :: (Store :> es) => Eff es GlobalPosition
storeHeadPosition = visibleGlobalHeadPosition

-- | The latest global position originating in a Kiroku category, or
-- @GlobalPosition 0@ when that category has no events. This deliberately reads
-- Kiroku's indexed @streams@ and @$all@ membership tables because Kiroku 0.3 does
-- not export a category-head query.
categoryHeadPosition :: (Store :> es) => Text -> Eff es GlobalPosition
categoryHeadPosition category =
  runTransaction
    $ Tx.statement category categoryHeadPositionStmt

categoryHeadPositionStmt :: Statement Text GlobalPosition
categoryHeadPositionStmt =
  preparable
    """
    SELECT COALESCE(max(se.stream_version), 0)
    FROM streams s
    JOIN stream_events se
      ON se.original_stream_id = s.stream_id
     AND se.stream_id = 0
    WHERE s.category = $1
    """
    (E.param (E.nonNullable E.text))
    (D.singleRow (GlobalPosition <$> D.column (D.nonNullable D.int8)))
