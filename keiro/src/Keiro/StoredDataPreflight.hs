{-# LANGUAGE OverloadedRecordDot #-}

-- | Report stored data that Keiro 0.28 parks, dead-letters or refuses, before
-- an upgrade moves a deployment onto it.
--
-- Every statement is a plain @SELECT@ over columns present at migration
-- 0033, the last migration of Keiro 0.27.0.0, so the report runs against a
-- 0.27 or a 0.28 schema. Each statement and its count run in their own
-- transaction: no snapshot is held across the report. The largest costs grow
-- with table size, not with the number of matches: the parked-identity
-- statement and its count each read every row of @keiro_workflows@, and the
-- child-result statement reads every current-generation step row of every
-- active workflow. Run it at a quiet moment or against a replica when those
-- tables are large; it never runs on a worker path.
module Keiro.StoredDataPreflight
  ( StoredDataFinding (..),
    StoredDataReport (..),
    runStoredDataPreflight,
    reportBlocks,
    undetectableCategories,
  )
where

import Data.Either (isLeft)
import Data.Int (Int32)
import Data.List (sort)
import Data.Text qualified as Text
import Data.UUID qualified as UUID
import Effectful (Eff, (:>))
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (Statement, preparable)
import Keiro.Prelude
import Keiro.Workflow.Identity
  ( mkWorkflowDefinitionName,
    mkWorkflowName,
    renderStoredIdentityProblem,
    storedIdentityProblem,
  )
import Kiroku.Store.Effect (Store)
import Kiroku.Store.Transaction (runTransaction)
import "hasql-transaction" Hasql.Transaction qualified as Tx

-- | One category of stored data: how many rows match and a bounded sample.
data StoredDataFinding = StoredDataFinding
  { category :: !Text,
    count :: !Int64,
    -- | Whether a non-zero count must be resolved before upgrading.
    blocking :: !Bool,
    -- | At most the requested number of rows, rendered for an operator.
    samples :: ![Text]
  }
  deriving stock (Generic, Eq, Show)

newtype StoredDataReport = StoredDataReport
  { findings :: [StoredDataFinding]
  }
  deriving stock (Generic, Eq, Show)

-- | Whether any blocking category has a match.
reportBlocks :: StoredDataReport -> Bool
reportBlocks report = any (\finding -> finding.blocking && finding.count > 0) report.findings

-- | Retired data the report cannot see, with the reason.
undetectableCategories :: [(Text, Text)]
undetectableCategories =
  [ ( "retired-dispatch-dedupe-id",
      "a dispatch dedupe id is a one-way UUID; nothing stored says which rule produced it"
    ),
    ( "child-result-shaped-like-an-envelope",
      "a raw child result that is itself an object with an \"ok\" key cannot be told apart from an envelope"
    )
  ]

-- | Run every category. The argument caps the samples per category and is
-- clamped to 1..500.
runStoredDataPreflight :: (Store :> es) => Int -> Eff es StoredDataReport
runStoredDataPreflight requested = do
  let limit = fromIntegral (max 1 (min 500 requested)) :: Int32
  (activeParked, terminalParked) <- query () parkedCountsStmt
  activeParkedRows <- query limit (parkedSampleStmt True)
  terminalParkedRows <- query limit (parkedSampleStmt False)
  activeNames <- query () activeNamesStmt
  let unconstructible = sort (filter unconstructibleName activeNames)
  timerCount <- query () (countOf sleepTimersWhere)
  timerRows <- query limit sleepTimersSampleStmt
  childCount <- query () (countOf childResultsWhere)
  childRows <- query limit childResultsSampleStmt
  awakeableCount <- query () (countOf awakeablesWhere)
  awakeableRows <- query limit awakeablesSampleStmt
  readModelCount <- query () (countOf readModelsWhere)
  readModelRows <- query limit readModelsSampleStmt
  (activeShared, terminalShared) <- query () sharedStreamCountsStmt
  activeSharedRows <- query limit (sharedStreamSampleStmt True)
  terminalSharedRows <- query limit (sharedStreamSampleStmt False)
  pure
    StoredDataReport
      { findings =
          [ StoredDataFinding "parked-workflow-identity-active" activeParked True (map parkedSample activeParkedRows),
            StoredDataFinding "parked-workflow-identity-terminal" terminalParked False (map parkedSample terminalParkedRows),
            StoredDataFinding "unconstructible-workflow-name-active" (fromIntegral (length unconstructible)) True (take (fromIntegral limit) unconstructible),
            StoredDataFinding "sleep-timer-without-generation" timerCount True (map timerSample timerRows),
            StoredDataFinding "child-result-without-envelope" childCount True (map childSample childRows),
            StoredDataFinding "unrecorded-awakeable" awakeableCount True (map awakeableSample awakeableRows),
            StoredDataFinding "unmanaged-read-model-registration" readModelCount True (map readModelSample readModelRows),
            StoredDataFinding "shared-workflow-journal-stream-active" activeShared True (map sharedSample activeSharedRows),
            StoredDataFinding "shared-workflow-journal-stream-terminal" terminalShared False (map sharedSample terminalSharedRows)
          ]
      }
  where
    query :: (Store :> es) => params -> Statement params a -> Eff es a
    query params statement = runTransaction (Tx.statement params statement)
    unconstructibleName name =
      isLeft (mkWorkflowName name) && isLeft (mkWorkflowDefinitionName name)
    parkedSample (name, wid) =
      name
        <> " "
        <> wid
        <> " ("
        <> maybe "" (Text.drop (Text.length "parked: ") . renderStoredIdentityProblem) (storedIdentityProblem name wid)
        <> ")"
    timerSample (manager, correlation, fireAt, status) =
      manager <> " " <> correlation <> " fire_at=" <> Text.pack (show fireAt) <> " (" <> status <> ")"
    childSample (name, wid, generation, step) =
      name <> " " <> wid <> " generation " <> Text.pack (show generation) <> " " <> step
    awakeableSample (awakeable, name, wid) =
      UUID.toText awakeable <> " owned by " <> name <> " " <> wid
    readModelSample (name, version, status) =
      name <> " version " <> Text.pack (show version) <> " (" <> status <> ")"
    sharedSample (streamKey, members, active, identities) =
      "wf:"
        <> streamKey
        <> ": "
        <> Text.intercalate ", " identities
        <> " ("
        <> Text.pack (show active)
        <> " of "
        <> Text.pack (show members)
        <> " active)"

-- ---------------------------------------------------------------------------
-- 1. Workflow identities 0.28 parks
-- ---------------------------------------------------------------------------

parkedWhere :: Text
parkedWhere =
  """
  (workflow_name = '' OR workflow_id = ''
   OR strpos(workflow_name, ':') > 0 OR strpos(workflow_id, ':') > 0
   OR workflow_id ~ '#[0-9]+$')
  """

parkedCountsStmt :: Statement () (Int64, Int64)
parkedCountsStmt =
  preparable
    ( "SELECT count(*) FILTER (WHERE status IN ('running', 'suspended')), "
        <> "count(*) FILTER (WHERE status NOT IN ('running', 'suspended')) "
        <> "FROM keiro.keiro_workflows WHERE "
        <> parkedWhere
    )
    E.noParams
    (D.singleRow ((,) <$> D.column (D.nonNullable D.int8) <*> D.column (D.nonNullable D.int8)))

parkedSampleStmt :: Bool -> Statement Int32 [(Text, Text)]
parkedSampleStmt active =
  preparable
    ( "SELECT workflow_name, workflow_id FROM keiro.keiro_workflows WHERE "
        <> parkedWhere
        <> (if active then " AND status IN ('running', 'suspended')" else " AND status NOT IN ('running', 'suspended')")
        <> " ORDER BY workflow_name, workflow_id LIMIT $1"
    )
    (E.param (E.nonNullable E.int4))
    (D.rowList ((,) <$> text <*> text))

-- 1b. Names of active instances; the Unicode-aware name rule runs in Haskell.
activeNamesStmt :: Statement () [Text]
activeNamesStmt =
  preparable
    "SELECT DISTINCT workflow_name FROM keiro.keiro_workflows WHERE status IN ('running', 'suspended')"
    E.noParams
    (D.rowList text)

-- ---------------------------------------------------------------------------
-- 2. Pending sleep timers without a generation
-- ---------------------------------------------------------------------------

sleepTimersWhere :: Text
sleepTimersWhere =
  """
  FROM keiro.keiro_timers
  WHERE status IN ('scheduled', 'firing')
    AND payload->>'kind' = 'keiro.workflow.sleep'
    AND NOT (payload ? 'gen')
  """

sleepTimersSampleStmt :: Statement Int32 [(Text, Text, UTCTime, Text)]
sleepTimersSampleStmt =
  preparable
    ("SELECT process_manager_name, correlation_id, fire_at, status " <> sleepTimersWhere <> " ORDER BY fire_at, timer_id LIMIT $1")
    (E.param (E.nonNullable E.int4))
    (D.rowList ((,,,) <$> text <*> text <*> D.column (D.nonNullable D.timestamptz) <*> text))

-- ---------------------------------------------------------------------------
-- 3. Child results without an envelope that an active parent will replay
-- ---------------------------------------------------------------------------

childResultsWhere :: Text
childResultsWhere =
  """
  FROM keiro.keiro_workflows w
  JOIN keiro.keiro_workflow_steps s
    ON s.workflow_id = w.workflow_id AND s.workflow_name = w.workflow_name
   AND s.generation = w.generation
  WHERE w.status IN ('running', 'suspended')
    AND s.step_name LIKE 'child:%:result'
    AND NOT (jsonb_typeof(s.result) = 'object'
             AND (s.result ? 'ok' OR s.result->'cancelled' = 'true'::jsonb
                  OR jsonb_typeof(s.result->'failed') = 'string'))
  """

childResultsSampleStmt :: Statement Int32 [(Text, Text, Int32, Text)]
childResultsSampleStmt =
  preparable
    ( "SELECT s.workflow_name, s.workflow_id, s.generation, s.step_name "
        <> childResultsWhere
        <> " ORDER BY s.workflow_name, s.workflow_id, s.step_name LIMIT $1"
    )
    (E.param (E.nonNullable E.int4))
    (D.rowList ((,,,) <$> text <*> text <*> D.column (D.nonNullable D.int4) <*> text))

-- ---------------------------------------------------------------------------
-- 4. Pending awakeables whose id no awkid: step of the owner records
-- ---------------------------------------------------------------------------

awakeablesWhere :: Text
awakeablesWhere =
  """
  FROM keiro.keiro_awakeables a
  WHERE a.status = 'pending'
    AND NOT EXISTS (
      SELECT 1 FROM keiro.keiro_workflow_steps s
      WHERE s.workflow_id = a.owner_workflow_id AND s.workflow_name = a.owner_workflow_name
        AND s.step_name LIKE 'awkid:%' AND s.result = to_jsonb(a.awakeable_id::text))
  """

awakeablesSampleStmt :: Statement Int32 [(UUID.UUID, Text, Text)]
awakeablesSampleStmt =
  preparable
    ( "SELECT a.awakeable_id, a.owner_workflow_name, a.owner_workflow_id "
        <> awakeablesWhere
        <> " ORDER BY a.created_at, a.awakeable_id LIMIT $1"
    )
    (E.param (E.nonNullable E.int4))
    (D.rowList ((,,) <$> D.column (D.nonNullable D.uuid) <*> text <*> text))

-- ---------------------------------------------------------------------------
-- 5. Read-model registrations migration 0022 adopted as unmanaged
-- ---------------------------------------------------------------------------

readModelsWhere :: Text
readModelsWhere =
  """
  FROM keiro.keiro_read_models
  WHERE rebuild_group_id LIKE '$legacy-read-model:%'
  """

readModelsSampleStmt :: Statement Int32 [(Text, Int64, Text)]
readModelsSampleStmt =
  preparable
    ("SELECT name, version, status " <> readModelsWhere <> " ORDER BY name LIMIT $1")
    (E.param (E.nonNullable E.int4))
    (D.rowList ((,,) <$> text <*> D.column (D.nonNullable D.int8) <*> text))

-- ---------------------------------------------------------------------------
-- 6. Journal streams shared by more than one workflow identity (plan 365)
-- ---------------------------------------------------------------------------

-- Each identity of such a group has replayed the others' steps. Migration 0035
-- stops the active members; cancel them on 0.27.0.0 with @keiro-ops wf cancel@
-- first, or accept the stop. One sequential scan and one aggregate over
-- @keiro_workflows@; no column added by 0035 is read.
sharedStreamGroups :: Text
sharedStreamGroups =
  """
  SELECT workflow_name || '-' || workflow_id AS stream_key,
         count(*) AS members,
         count(*) FILTER (WHERE status IN ('running', 'suspended')) AS active_members,
         array_agg(workflow_name || ' / ' || workflow_id ORDER BY workflow_name, workflow_id) AS identities
  FROM keiro.keiro_workflows
  GROUP BY 1 HAVING count(*) > 1
  """

sharedStreamCountsStmt :: Statement () (Int64, Int64)
sharedStreamCountsStmt =
  preparable
    ( "SELECT count(*) FILTER (WHERE active_members > 0), count(*) FILTER (WHERE active_members = 0) FROM ("
        <> sharedStreamGroups
        <> ") AS shared_groups"
    )
    E.noParams
    (D.singleRow ((,) <$> D.column (D.nonNullable D.int8) <*> D.column (D.nonNullable D.int8)))

sharedStreamSampleStmt :: Bool -> Statement Int32 [(Text, Int64, Int64, [Text])]
sharedStreamSampleStmt active =
  preparable
    ( "SELECT stream_key, members, active_members, identities FROM ("
        <> sharedStreamGroups
        <> ") AS shared_groups WHERE "
        <> (if active then "active_members > 0" else "active_members = 0")
        <> " ORDER BY stream_key LIMIT $1"
    )
    (E.param (E.nonNullable E.int4))
    ( D.rowList
        ( (,,,)
            <$> text
            <*> D.column (D.nonNullable D.int8)
            <*> D.column (D.nonNullable D.int8)
            <*> D.column (D.nonNullable (D.listArray (D.nonNullable D.text)))
        )
    )

-- ---------------------------------------------------------------------------

countOf :: Text -> Statement () Int64
countOf body =
  preparable
    ("SELECT count(*) " <> body)
    E.noParams
    (D.singleRow (D.column (D.nonNullable D.int8)))

text :: D.Row Text
text = D.column (D.nonNullable D.text)
