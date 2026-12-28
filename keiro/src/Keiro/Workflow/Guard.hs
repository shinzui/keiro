-- | Fence application publication against rotation and collection. Lock the
-- application's roots first, then guard the entire membership once. Never
-- append, mutate workflows or take further contended locks inside the guard.
-- Only read-write Read Committed transactions are supported.
module Keiro.Workflow.Guard
  ( WorkflowKey,
    WorkflowExpectation (..),
    WorkflowObservation,
    expectation,
    createdAt,
    WorkflowGuardFailure (..),
    WorkflowReview,
    lockWorkflowInstancesTx,
    withExpectedWorkflowsTx,
    lookupReviewedStepTx,
  )
where

import Contravariant.Extras (contrazip2, contrazip5)
import Control.Monad (unless, when)
import Data.Aeson (Value)
import Data.ByteString qualified as BS
import Data.Int (Int16, Int32)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (Statement, preparable)
import Keiro.Workflow.Identity (mkWorkflowIdentity, storedIdentityProblem, storedWorkflowCoordinates, unWorkflowId, unWorkflowName)
import Keiro.Workflow.ReviewedCancel (WorkflowExpectation (..), WorkflowKey)
import Keiro.Workflow.Schema (currentGenerationTx, lookupStepResultTx)
import Keiro.Workflow.Types (StepName (..), continueSeedStepName, continuedAsNewStepName)
import "hasql-transaction" Hasql.Transaction qualified as Tx

-- | Only protected in the acquiring transaction. Persist the expectation.
data WorkflowObservation = WorkflowObservation !WorkflowExpectation !UTCTime
  deriving stock (Eq, Show)

expectation :: WorkflowObservation -> WorkflowExpectation
expectation (WorkflowObservation value _) = value

createdAt :: WorkflowObservation -> UTCTime
createdAt (WorkflowObservation _ time) = time

type WorkflowReview = Map WorkflowKey WorkflowObservation

data WorkflowGuardFailure
  = EmptyReview
  | TooManyMembers
  | InvalidCoordinate
  | InvalidGeneration
  | DuplicateMember WorkflowKey
  | UnsupportedTransaction
  | -- | Missing or locked by a writer.
    Unavailable WorkflowKey
  | AmbiguousIdentity WorkflowKey
  | GuardCollectionStarted WorkflowKey
  | InconsistentHistory WorkflowKey
  | InstanceReplaced WorkflowKey
  | GenerationChanged WorkflowKey
  deriving stock (Eq, Show)

-- | Lock 1–100 distinct pairs in name, id order. A refusal leaves any
-- already acquired locks in place until transaction end.
lockWorkflowInstancesTx :: [WorkflowKey] -> Tx.Transaction (Either WorkflowGuardFailure WorkflowReview)
lockWorkflowInstancesTx = acquire . map (,Nothing)

-- | Run the continuation once per successful transaction attempt. A refusal
-- skips it without rolling back earlier work. Even a successful result is
-- provisional until commit. Use 'Tx.condemn' to request rollback.
withExpectedWorkflowsTx ::
  [WorkflowExpectation] ->
  (WorkflowReview -> Tx.Transaction a) ->
  Tx.Transaction (Either WorkflowGuardFailure a)
withExpectedWorkflowsTx expected publish = do
  result <- acquire [(key e, Just e) | e <- expected]
  traverse publish result

-- | Read the indexed value at this statement in the observed generation.
-- Absence is distinct from a recorded JSON null and can change later.
lookupReviewedStepTx :: WorkflowObservation -> StepName -> Tx.Transaction (Maybe Value)
lookupReviewedStepTx (WorkflowObservation (WorkflowExpectation (name, wid) gen _) _) (StepName label) =
  lookupStepResultTx (unWorkflowId wid) (unWorkflowName name) (fromIntegral gen) label

type Member = (WorkflowKey, Maybe WorkflowExpectation)

validate :: [Member] -> Either WorkflowGuardFailure [Member]
validate [] = Left EmptyReview
validate members = do
  unless (null (drop 100 members)) (Left TooManyMembers)
  mapM_ check members
  let ordered = sortOn fst members
  mapM_ distinct (zip ordered (drop 1 ordered))
  pure ordered
  where
    distinct ((a, _), (b, _)) = when (a == b) (Left (DuplicateMember a))
    check (k@(name, wid), expected) = do
      let n = unWorkflowName name
          w = unWorkflowId wid
      unless
        ( fits n
            && fits w
            && mkWorkflowIdentity n w == Right k
            && storedIdentityProblem n w == Nothing
        )
        (Left InvalidCoordinate)
      when (maybe False ((< 0) . generation) expected) (Left InvalidGeneration)
    fits t = Text.compareLength t 512 /= GT && BS.length (encodeUtf8 t) <= 512 && not (Text.any (== '\0') t)

acquire :: [Member] -> Tx.Transaction (Either WorkflowGuardFailure WorkflowReview)
acquire members = case validate members of
  Left err -> pure (Left err)
  Right ordered -> do
    supported <-
      Tx.statement () $
        preparable
          "SELECT current_setting('transaction_isolation') = 'read committed' AND current_setting('transaction_read_only') = 'off'"
          E.noParams
          (D.singleRow (col D.bool))
    if supported then go Map.empty ordered else pure (Left UnsupportedTransaction)
  where
    go acc [] = pure (Right acc)
    go acc ((k@(name, wid), expected) : rest) = do
      let n = unWorkflowName name
          w = unWorkflowId wid
      locked <- Tx.statement (n, w) lockStmt
      case locked of
        Nothing -> pure (Left (Unavailable k))
        Just (obs, share, collecting)
          | key actual /= k || share /= 0 -> pure (Left (AmbiguousIdentity k))
          | collecting -> pure (Left (GuardCollectionStarted k))
          | gen < 0 -> pure (Left (InconsistentHistory k))
          | Just e <- expected, incarnation e /= incarnation actual -> pure (Left (InstanceReplaced k))
          | Just e <- expected, generation e /= gen -> pure (Left (GenerationChanged k))
          | otherwise -> do
              -- Use fresh statement snapshots after locking. No lifecycle
              -- or step locks here, since journal writers take those first.
              latest <- currentGenerationTx name wid
              intact <- Tx.statement (w, n, gen, continuedAsNewStepName, continueSeedStepName) markersStmt
              if latest == fromIntegral gen && intact
                then go (Map.insert k obs acc) rest
                else pure (Left (InconsistentHistory k))
          where
            actual = expectation obs
            gen = generation actual

lockStmt :: Statement (Text, Text) (Maybe (WorkflowObservation, Int16, Bool))
lockStmt =
  preparable
    """
    SELECT workflow_name, workflow_id, generation, incarnation, created_at, stream_share, gc_started
    FROM keiro.keiro_workflows
    WHERE workflow_name = $1 AND workflow_id = $2
    FOR SHARE SKIP LOCKED
    """
    (contrazip2 textParam textParam)
    (D.rowMaybe ((,,) <$> (WorkflowObservation <$> target <*> col D.timestamptz) <*> col D.int2 <*> col D.bool))
  where
    target = WorkflowExpectation <$> (storedWorkflowCoordinates <$> col D.text <*> col D.text) <*> col D.int4 <*> col D.uuid

markersStmt :: Statement (Text, Text, Int32, Text, Text) Bool
markersStmt =
  preparable
    """
    SELECT NOT EXISTS (
      SELECT 1 FROM keiro.keiro_workflow_steps
      WHERE workflow_id=$1 AND workflow_name=$2 AND generation=$3 AND step_name=$4
    ) AND ($3 = 0 OR EXISTS (
      SELECT 1 FROM keiro.keiro_workflow_steps
      WHERE workflow_id=$1 AND workflow_name=$2 AND generation=$3 AND step_name=$5
    ))
    """
    (contrazip5 textParam textParam (E.param (E.nonNullable E.int4)) textParam textParam)
    (D.singleRow (col D.bool))

col :: D.Value a -> D.Row a
col = D.column . D.nonNullable

textParam :: E.Params Text
textParam = E.param (E.nonNullable E.text)
