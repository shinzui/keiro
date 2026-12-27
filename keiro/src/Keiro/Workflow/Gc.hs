-- | Optional garbage collection for terminal workflow instances.
--
-- The hot-path schema modules keep lifecycle writes and lookup statements. This
-- module owns only cleanup statements used by an operator-scheduled GC pass.
-- Eligibility is based on the derived @keiro_workflows@ row: terminal instances
-- older than the retention cutoff are deleted, except completed children whose
-- parent is still non-terminal and may still attach to their result. Cleanup
-- removes workflow-sleep timers in every lifecycle state so no scheduled timer
-- can later recreate a collected workflow.
--
-- The converse of that exception is deliberate and not a leak: collecting an
-- eligible terminal /parent/ also deletes the link rows of its children that are
-- still running. Nothing awaits those children any more — the parent that would
-- have received their results is gone — so they finish as ordinary workflows and
-- become eligible for collection on their own terms.
module Keiro.Workflow.Gc
  ( WorkflowGcPolicy (..),
    WorkflowGcCandidate (..),
    WorkflowGcSummary (..),
    listWorkflowGcCandidates,
    gcWorkflowsOnce,
    runWorkflowGcWorker,
    runWorkflowGcWorkerWith,
  )
where

import Contravariant.Extras (contrazip2, contrazip3, contrazip4)
import Control.Concurrent (threadDelay)
import Control.Monad (forever)
import Data.Int (Int16, Int32)
import Data.Text qualified as Text
import Data.Time (NominalDiffTime, addUTCTime)
import Data.UUID (UUID)
import Effectful (Eff, IOE, (:>))
import Effectful.Error.Static (Error)
import Effectful.Error.Static qualified as Error
import Effectful.Exception (catchSync)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (Statement, preparable)
import Keiro.Prelude
import Keiro.Workflow.Identity (storedWorkflowCoordinates)
import Keiro.Workflow.Schema (currentGeneration)
import Keiro.Workflow.Types (workflowGenerationStreamName)
import Kiroku.Store.Effect (Store)
import Kiroku.Store.Error (StoreError (..))
import Kiroku.Store.Lifecycle (hardDeleteStream)
import Kiroku.Store.Read (lookupStreamId)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (StreamId (..))
import System.IO (hPutStrLn, stderr)
import "hasql-transaction" Hasql.Transaction qualified as Tx

data WorkflowGcPolicy = WorkflowGcPolicy
  { retention :: !NominalDiffTime,
    batchSize :: !Int
  }
  deriving stock (Generic, Eq, Show)

data WorkflowGcCandidate = WorkflowGcCandidate
  { workflowId :: !Text,
    workflowName :: !Text,
    -- | The row's @stream_share@ (migration @0035@). A duplicate (2) is
    -- collected without its stream, which its group's representative keeps.
    streamShare :: !Int16
  }
  deriving stock (Generic, Eq, Show)

data WorkflowGcSummary = WorkflowGcSummary
  { -- | Terminal instances eligibility returned this pass.
    scanned :: !Int,
    -- | Of those, how many were actually collected. A pass where
    --     @deleted < scanned@ can reflect a lost claim, changed eligibility
    --     or a cleanup failure. An uncertain claim requires recovery.
    deleted :: !Int
  }
  deriving stock (Generic, Eq, Show)

-- | Run one garbage-collection pass.
--
-- Each eligible workflow is deleted in isolation: a store error or synchronous
-- exception on one workflow leaves the rest of the batch untouched and is
-- reported as the gap between 'scanned' and 'deleted'. Only a collector
-- holding the committed owner token may delete streams by name. Never
-- time out a claim while its owner could still be deleting a stream.
gcWorkflowsOnce ::
  (Store :> es, Error StoreError :> es) =>
  UTCTime ->
  WorkflowGcPolicy ->
  Eff es WorkflowGcSummary
gcWorkflowsOnce now policy = do
  let cutoff = addUTCTime (negate (policy ^. #retention)) now
  eligible <- candidates cutoff policy
  outcomes <- traverse (deleteWorkflowIsolated cutoff) eligible
  pure WorkflowGcSummary {scanned = length eligible, deleted = length (filter id outcomes)}

-- | Preview the exact candidates one garbage-collection pass would attempt.
--
-- The CLI and other operator surfaces use this instead of reproducing the
-- eligibility query. A later 'gcWorkflowsOnce' call re-evaluates eligibility,
-- so the preview is informational rather than a lock or reservation.
listWorkflowGcCandidates ::
  (Store :> es) =>
  UTCTime ->
  WorkflowGcPolicy ->
  Eff es [WorkflowGcCandidate]
listWorkflowGcCandidates now policy = do
  let cutoff = addUTCTime (negate (policy ^. #retention)) now
  map fst <$> candidates cutoff policy

candidates :: (Store :> es) => UTCTime -> WorkflowGcPolicy -> Eff es [(WorkflowGcCandidate, UUID)]
candidates cutoff policy =
  runTransaction (Tx.statement (cutoff, fromIntegral (max 0 (policy ^. #batchSize))) eligibleWorkflowsStmt)

-- | 'runWorkflowGcWorkerWith' with a compact stderr logger.
runWorkflowGcWorker ::
  (IOE :> es, Store :> es, Error StoreError :> es) =>
  WorkflowGcPolicy ->
  Int ->
  Eff es ()
runWorkflowGcWorker policy pollMicros =
  runWorkflowGcWorkerWith policy pollMicros defaultGcLog

-- | Poll-and-collect loop: run 'gcWorkflowsOnce' every @pollMicros@
-- microseconds, forever.
--
-- A failed pass is logged through the supplied hook and retried on the next
-- tick, mirroring 'Keiro.Workflow.Resume.runWorkflowResumeWorkerWith'. Before
-- this loop had per-pass isolation it was a bare @forever@: the first transient
-- database error ended garbage collection until the process restarted. A pass
-- that collected fewer workflows than it scanned is logged too — the shortfall
-- is otherwise invisible, because the loop discards the summary.
runWorkflowGcWorkerWith ::
  (IOE :> es, Store :> es, Error StoreError :> es) =>
  WorkflowGcPolicy ->
  Int ->
  -- | Logging hook for pass failures and partial passes.
  (Text -> IO ()) ->
  Eff es ()
runWorkflowGcWorkerWith policy pollMicros logPass = forever $ do
  now <- liftIO getCurrentTime
  onePass now
    `Error.catchError` (\_ (e :: StoreError) -> logFailure (Text.pack (show e)))
    `catchSync` (logFailure . Text.pack . show)
  liftIO (threadDelay pollMicros)
  where
    onePass now = do
      summary <- gcWorkflowsOnce now policy
      let skipped = (summary ^. #scanned) - (summary ^. #deleted)
      when (skipped > 0) $
        liftIO . logPass $
          "pass collected "
            <> Text.pack (show (summary ^. #deleted))
            <> " of "
            <> Text.pack (show (summary ^. #scanned))
            <> " eligible workflows; the remaining "
            <> Text.pack (show skipped)
            <> " were skipped or failed; check outstanding GC claims"
    logFailure msg = liftIO (logPass ("pass failed: " <> msg))

defaultGcLog :: Text -> IO ()
defaultGcLog msg = hPutStrLn stderr ("keiro workflow gc: " <> Text.unpack msg)

-- | 'deleteWorkflow' with per-workflow error isolation. 'False' means this
-- workflow was not (fully) collected; the batch continues either way.
deleteWorkflowIsolated ::
  (Store :> es, Error StoreError :> es) =>
  UTCTime ->
  (WorkflowGcCandidate, UUID) ->
  Eff es Bool
deleteWorkflowIsolated cutoff candidate =
  deleteWorkflow cutoff candidate
    `Error.catchError` (\_ (_ :: StoreError) -> pure False)
    `catchSync` (\_ -> pure False)

deleteWorkflow :: (Store :> es, Error StoreError :> es) => UTCTime -> (WorkflowGcCandidate, UUID) -> Eff es Bool
deleteWorkflow cutoff (candidate, token) = do
  let key = (candidate ^. #workflowId, candidate ^. #workflowName, token)
  -- Re-evaluate eligibility in a fresh statement after waiting for revival.
  -- Commit this fence before even looking up snapshots. A failed pass leaves
  -- it in place even if the exclusive claim can be released.
  reserved <- runTransaction $ do
    locked <- Tx.statement key lockCandidateStmt
    if locked then Tx.statement (cutoff, key) reserveStmt else pure Nothing
  case reserved of
    Nothing -> pure False
    Just owner -> do
      let claim = (key, owner)
          release = runTransaction (Tx.statement claim releaseClaimStmt)
      collected <-
        collectReserved candidate claim
          `Error.catchError` ( \_ (err :: StoreError) -> do
                                 -- Only release after a definitive refusal or server rollback.
                                 -- Connection loss can leave a deletion running on the server.
                                 case err of
                                   StreamNameTooLong {} -> release
                                   HistoryRetentionActive {} -> release
                                   UnexpectedServerError {} -> release
                                   TransientTransactionFailure {} -> release
                                   _ -> pure ()
                                 Error.throwError err
                             )
      unless collected release
      pure collected

type Claim = ((Text, Text, UUID), UUID)

collectReserved :: (Store :> es) => WorkflowGcCandidate -> Claim -> Eff es Bool
collectReserved candidate key = do
  -- Deletion uses the exact stored text of row keys and stream names, so a row
  -- the 0.28 constructors refuse is still collected. Only an id ending in
  -- '#<digits>' makes a stream name ambiguous, and eligibility never selects it.
  let widText = candidate ^. #workflowId
      nameText = candidate ^. #workflowName
      (name, wid) = storedWorkflowCoordinates nameText widText
  gen <- currentGeneration name wid
  -- A duplicate member of a shared stream (2) never deletes the stream or its
  -- snapshots: the group's representative keeps them, and eligibility holds
  -- the representative back until every duplicate is gone.
  when (candidate ^. #streamShare /= 2) $ for_ [0 .. gen] $ \generation -> do
    let streamName = workflowGenerationStreamName name wid generation
    mStreamId <- lookupStreamId streamName
    for_ mStreamId $ \(StreamId sid) ->
      runTransaction (Tx.statement sid deleteSnapshotStmt)
    void (hardDeleteStream streamName)
  runTransaction $ do
    reserved <- Tx.statement key lockReservationStmt
    if not reserved
      then pure False
      else do
        Tx.statement (widText, nameText) deleteStepsStmt
        Tx.statement (nameText, widText) deleteAwakeablesStmt
        Tx.statement (widText, nameText, widText, nameText) deleteChildrenStmt
        -- Eligibility is already terminal, so remove every owned sleep timer:
        -- a scheduled survivor could otherwise recreate this workflow later.
        -- Keep this literal in sync with Keiro.Workflow.Sleep.workflowSleepKind.
        Tx.statement (widText, nameText, workflowSleepKindLiteral) deleteSleepTimersStmt
        deleted <- Tx.statement key deleteWorkflowStmt
        unless deleted Tx.condemn
        pure deleted

workflowSleepKindLiteral :: Text
workflowSleepKindLiteral = "keiro.workflow.sleep"

-- Shared by preview and reservation. $1 is the retention cutoff.
eligibility :: Text
eligibility =
  """
  WHERE w.gc_owner IS NULL
    AND w.status IN ('completed', 'cancelled', 'failed')
    AND w.completed_at IS NOT NULL
    AND w.completed_at <= $1
    AND w.workflow_id !~ '#[0-9]+$'
    AND NOT (w.stream_share = 1 AND EXISTS (
      SELECT 1 FROM keiro.keiro_workflows d
      WHERE d.stream_share = 2
        AND d.workflow_name || '-' || d.workflow_id = w.workflow_name || '-' || w.workflow_id))
    AND NOT EXISTS (
      SELECT 1
      FROM keiro.keiro_workflow_children c
      JOIN keiro.keiro_workflows p
        ON p.workflow_id = c.parent_id
       AND p.workflow_name = c.parent_name
      WHERE c.child_id = w.workflow_id
        AND c.child_name = w.workflow_name
        AND p.status NOT IN ('completed', 'cancelled', 'failed')
    )
  """

candidateParams :: E.Params (Text, Text, UUID)
candidateParams = contrazip3 (E.param (E.nonNullable E.text)) (E.param (E.nonNullable E.text)) (E.param (E.nonNullable E.uuid))

claimParams :: E.Params Claim
claimParams = contrazip2 candidateParams (E.param (E.nonNullable E.uuid))

lockCandidateStmt :: Statement (Text, Text, UUID) Bool
lockCandidateStmt =
  preparable
    "SELECT true FROM keiro.keiro_workflows WHERE workflow_id=$1 AND workflow_name=$2 AND incarnation=$3 FOR UPDATE"
    candidateParams
    (isJust <$> D.rowMaybe (D.column (D.nonNullable D.bool)))

claimPredicate :: Text
claimPredicate = " WHERE workflow_id=$1 AND workflow_name=$2 AND incarnation=$3 AND gc_started AND gc_owner=$4"

lockReservationStmt :: Statement Claim Bool
lockReservationStmt =
  preparable
    ("SELECT true FROM keiro.keiro_workflows" <> claimPredicate <> " FOR UPDATE")
    claimParams
    (isJust <$> D.rowMaybe (D.column (D.nonNullable D.bool)))

releaseClaimStmt :: Statement Claim ()
releaseClaimStmt =
  preparable
    ("UPDATE keiro.keiro_workflows SET gc_owner=NULL" <> claimPredicate)
    claimParams
    D.noResult

reserveStmt :: Statement (UTCTime, (Text, Text, UUID)) (Maybe UUID)
reserveStmt =
  preparable
    ( "UPDATE keiro.keiro_workflows w SET gc_started=true, gc_owner=gen_random_uuid() "
        <> eligibility
        <> " AND w.workflow_id=$2 AND w.workflow_name=$3 AND w.incarnation=$4 RETURNING gc_owner"
    )
    (contrazip2 (E.param (E.nonNullable E.timestamptz)) candidateParams)
    (D.rowMaybe (D.column (D.nonNullable D.uuid)))

eligibleWorkflowsStmt :: Statement (UTCTime, Int32) [(WorkflowGcCandidate, UUID)]
eligibleWorkflowsStmt =
  preparable
    ( "SELECT w.workflow_id, w.workflow_name, w.stream_share, w.incarnation FROM keiro.keiro_workflows w "
        <> eligibility
        <> " ORDER BY w.completed_at LIMIT $2"
    )
    (contrazip2 (E.param (E.nonNullable E.timestamptz)) (E.param (E.nonNullable E.int4)))
    (D.rowList ((,) <$> (WorkflowGcCandidate <$> col D.text <*> col D.text <*> col D.int2) <*> col D.uuid))
  where
    col = D.column . D.nonNullable

deleteSnapshotStmt :: Statement Int64 ()
deleteSnapshotStmt =
  preparable
    """
    DELETE FROM keiro.keiro_snapshots
    WHERE stream_id = $1
    """
    (E.param (E.nonNullable E.int8))
    D.noResult

deleteStepsStmt :: Statement (Text, Text) ()
deleteStepsStmt =
  preparable
    """
    DELETE FROM keiro.keiro_workflow_steps
    WHERE workflow_id = $1 AND workflow_name = $2
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

deleteAwakeablesStmt :: Statement (Text, Text) ()
deleteAwakeablesStmt =
  preparable
    """
    DELETE FROM keiro.keiro_awakeables
    WHERE owner_workflow_name = $1 AND owner_workflow_id = $2
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

deleteChildrenStmt :: Statement (Text, Text, Text, Text) ()
deleteChildrenStmt =
  preparable
    """
    DELETE FROM keiro.keiro_workflow_children
    WHERE (parent_id = $1 AND parent_name = $2)
       OR (child_id = $3 AND child_name = $4)
    """
    ( contrazip4
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

deleteSleepTimersStmt :: Statement (Text, Text, Text) ()
deleteSleepTimersStmt =
  preparable
    """
    DELETE FROM keiro.keiro_timers
    WHERE correlation_id = $1
      AND process_manager_name = $2
      AND payload->>'kind' = $3
    """
    ( contrazip3
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

deleteWorkflowStmt :: Statement Claim Bool
deleteWorkflowStmt =
  preparable
    ("DELETE FROM keiro.keiro_workflows" <> claimPredicate)
    claimParams
    ((== 1) <$> D.rowsAffected)
