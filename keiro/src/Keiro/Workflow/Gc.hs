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
import Kiroku.Store.Error (StoreError)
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
    --     @deleted < scanned@ hit a per-workflow error; the survivors stay
    --     eligible and are re-scanned next pass.
    deleted :: !Int
  }
  deriving stock (Generic, Eq, Show)

-- | Run one garbage-collection pass.
--
-- Each eligible workflow is deleted in isolation: a store error or synchronous
-- exception on one workflow leaves the rest of the batch untouched and is
-- reported as the gap between 'scanned' and 'deleted'. A partially deleted
-- workflow converges by construction — its instance row is what makes it
-- eligible, and that row is deleted last, so anything left behind is selected
-- again on the following pass.
gcWorkflowsOnce ::
  (Store :> es, Error StoreError :> es) =>
  UTCTime ->
  WorkflowGcPolicy ->
  Eff es WorkflowGcSummary
gcWorkflowsOnce now policy = do
  eligible <- listWorkflowGcCandidates now policy
  outcomes <- traverse deleteWorkflowIsolated eligible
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
      limit = max 0 (policy ^. #batchSize)
  map (\(wid, name, share) -> WorkflowGcCandidate wid name share)
    <$> runTransaction
      (Tx.statement (cutoff, fromIntegral limit :: Int32) eligibleWorkflowsStmt)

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
            <> " stay eligible and are retried next pass"
    logFailure msg = liftIO (logPass ("pass failed: " <> msg))

defaultGcLog :: Text -> IO ()
defaultGcLog msg = hPutStrLn stderr ("keiro workflow gc: " <> Text.unpack msg)

-- | 'deleteWorkflow' with per-workflow error isolation. 'False' means this
-- workflow was not (fully) collected; the batch continues either way.
deleteWorkflowIsolated ::
  (Store :> es, Error StoreError :> es) =>
  WorkflowGcCandidate ->
  Eff es Bool
deleteWorkflowIsolated candidate =
  deleteWorkflow candidate
    `Error.catchError` (\_ (_ :: StoreError) -> pure False)
    `catchSync` (\_ -> pure False)

deleteWorkflow :: (Store :> es) => WorkflowGcCandidate -> Eff es Bool
deleteWorkflow candidate = do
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
    Tx.statement (widText, nameText) deleteStepsStmt
    Tx.statement (nameText, widText) deleteAwakeablesStmt
    Tx.statement (widText, nameText, widText, nameText) deleteChildrenStmt
    -- Eligibility is already terminal, so remove every owned sleep timer:
    -- a scheduled survivor could otherwise recreate this workflow later.
    -- Keep this literal in sync with Keiro.Workflow.Sleep.workflowSleepKind.
    Tx.statement (widText, nameText, workflowSleepKindLiteral) deleteSleepTimersStmt
    Tx.statement (widText, nameText) deleteWorkflowStmt
  pure True

workflowSleepKindLiteral :: Text
workflowSleepKindLiteral = "keiro.workflow.sleep"

eligibleWorkflowsStmt :: Statement (UTCTime, Int32) [(Text, Text, Int16)]
eligibleWorkflowsStmt =
  preparable
    """
    SELECT w.workflow_id, w.workflow_name, w.stream_share
    FROM keiro.keiro_workflows w
    WHERE w.status IN ('completed', 'cancelled', 'failed')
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
    ORDER BY w.completed_at
    LIMIT $2
    """
    ( contrazip2
        (E.param (E.nonNullable E.timestamptz))
        (E.param (E.nonNullable E.int4))
    )
    (D.rowList ((,,) <$> D.column (D.nonNullable D.text) <*> D.column (D.nonNullable D.text) <*> D.column (D.nonNullable D.int2)))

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

deleteWorkflowStmt :: Statement (Text, Text) ()
deleteWorkflowStmt =
  preparable
    """
    DELETE FROM keiro.keiro_workflows
    WHERE workflow_id = $1 AND workflow_name = $2
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult
