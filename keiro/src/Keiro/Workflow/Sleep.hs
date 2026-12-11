-- | Durable @sleep@ for workflows, backed by the existing @keiro_timers@ table.
--
-- == What this gives you
--
-- A workflow author can insert a durable pause between steps:
--
-- @
-- demo :: ('Workflow' ':>' es, 'Store' ':>' es, IOE ':>' es) => Eff es (Int, Int)
-- demo = do
--   a <- 'step' (StepName \"a\") (liftIO incr)   -- side effect #1
--   'sleepNamed' (StepName \"cool\") 300          -- durable wait, survives a restart
--   b <- 'step' (StepName \"b\") (liftIO incr)   -- side effect #2
--   pure (a, b)
-- @
--
-- On the __first__ run, @demo@ executes @a@, journals it, arms a Postgres timer
-- for the sleep, and __suspends__ — 'Keiro.Workflow.runWorkflow' returns
-- 'Suspended' and the journal @wf:demo-\<id\>@ holds only the @StepRecorded \"a\"@
-- event. The @b@ side effect has not run. The process can now crash, be
-- redeployed, or sit idle for the full delay: the only durable state of the pause
-- is a single row in 'keiro_timers', so the wait survives a restart with __no
-- external scheduler and no in-memory timer thread__.
--
-- When the timer becomes due, the existing timer worker
-- ('Keiro.Timer.runTimerWorker') fires it through 'workflowSleepFireAction',
-- which recognises the row as a workflow sleep (by the JSON payload
-- discriminator), reconstructs the journal stream, and appends a
-- @StepRecorded \"sleep:cool\"@ completion. A later run replays: @step \"a\"@
-- short-circuits to its recorded result, @sleepNamed \"cool\"@ sees its completion
-- already journaled and returns immediately, and only @step \"b\"@ runs for real.
--
-- == 'sleepNamed' vs. 'sleep'
--
-- * 'sleepNamed' is the __stable primitive__. Replay matches the sleep on its
--   (prefixed) 'StepName', so the name must be deterministic across replays. A
--   user-supplied name is unconditionally stable: the same source always produces
--   the same name regardless of how surrounding code is reordered between deploys.
--
-- * 'sleep' is an ordinal convenience built on 'sleepNamed' via
--   'Keiro.Workflow.freshOrdinal' (the @N@th sleep in a run gets @sleep:N@). Its
--   determinism is __conditional__: reordering or inserting sleeps between deploys
--   shifts the ordinals and can make a resumed in-flight workflow re-arm a
--   /different/ timer. Prefer 'sleepNamed' for anything that must survive a code
--   change mid-flight.
--
-- == Operational contract
--
-- * __Payload discriminator.__ A workflow-sleep timer row carries
--   @{\"kind\":\"keiro.workflow.sleep\",\"step\":\"sleep:\<suffix\>\",\"gen\":0}@
--   in its @payload@ (see 'sleepTimerPayload' / 'parseSleepPayload'). This is how
--   a single timer worker distinguishes workflow sleeps from ordinary
--   process-manager timers, routes each correctly, and pins a fire to the
--   generation that armed it. The generation field is required.
--
-- * __Deterministic timer id.__ The timer id is a v5 UUID over
--   @(\"keiro\":\"workflow-sleep\":name:id:generation:sleepStepName)@ for
--   generation 1 and later, while generation 0 keeps the legacy
--   @(\"keiro\":\"workflow-sleep\":name:id:sleepStepName)@ shape. The workflow
--   sleep arm uses 'Keiro.Timer.scheduleTimerOnceTx', so the first arm's
--   @fire_at@ wins and every resume that re-enters the not-yet-resolved sleep
--   leaves the row untouched. The sleep duration is measured from the first arm,
--   not from the latest resume pass.
--
-- * __No @keiro_timers@ schema change.__ Routing is entirely a function of the
--   caller-supplied fire action and the JSON payload; this module owns no
--   migration.
--
-- * __A worker must drain the timers.__ A sleep only ever fires if some timer
--   worker runs 'workflowSleepFireAction' (via 'runWorkflowTimerWorker', or by
--   passing 'workflowSleepFireAction' directly to 'Keiro.Timer.runTimerWorker').
--   A sleep whose timer is never drained — or one whose timer an operator
--   'Keiro.Timer.cancelTimer's — stays suspended forever until an operator
--   intervenes. Workflow sleeps otherwise inherit the timer subsystem's recovery
--   surface ('Keiro.Timer.findStuckTimers' / 'Keiro.Timer.requeueStuckTimer' /
--   'Keiro.Timer.deadLetterTimer') for free.
module Keiro.Workflow.Sleep
  ( -- * Authoring surface
    sleepNamed,
    sleep,

    -- * Firing and worker wiring
    workflowSleepFireAction,
    workflowSleepFireActionTraced,
    runWorkflowTimerWorker,
    runWorkflowTimerWorkerWith,
    drainWorkflowSleepTimers,
    drainWorkflowSleepTimersWith,

    -- * Timer id, payload, and step-name helpers
    sleepTimerId,
    sleepStepName,
    sleepTimerPayload,
    parseSleepPayload,
    workflowSleepKind,
  )
where

import Data.Aeson (Value (..), object)
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (parseEither)
import Data.Bifunctor (first)
import Data.Text qualified as Text
import Data.Time (NominalDiffTime, addUTCTime)
import Data.UUID.V5 qualified as UUID.V5
import Effectful (Eff, IOE, (:>))
import Effectful.Exception (throwIO)
import Keiro.DeterministicId (identitySeedBytes)
import Keiro.Prelude
import Keiro.Telemetry (KeiroMetrics, Tracer)
import Keiro.Timer
  ( TimerId (..),
    TimerRequest (..),
    TimerRow,
    TimerWorkerOptions (..),
    cancelTimer,
    captureTimerTraceContext,
    deadLetterTimer,
    defaultTimerWorkerOptions,
    drainDueTimersWith,
    runTimerWorkerWith,
    scheduleTimerOnceTx,
  )
import Keiro.Workflow
  ( JournalAppendOutcome (..),
    StepName (..),
    Workflow,
    WorkflowError (..),
    WorkflowId,
    WorkflowJournalEvent (..),
    WorkflowName,
    awaitStep,
    clearWorkflowWakeAfterTx,
    currentRunGeneration,
    currentWorkflow,
    currentWorkflowTracer,
    deterministicJournalId,
    freshOrdinal,
    setWorkflowWakeAfterTx,
    sleepStepPrefix,
    unWorkflowId,
    unWorkflowName,
  )
import Keiro.Workflow.Identity (renderStoredIdentityProblem, storedIdentityProblem, storedWorkflowCoordinates)
import Keiro.Workflow.Instance qualified as Instance
import Keiro.Workflow.Journal (journalTraceMetadata, prepareJournalAppendWithMetadata)
import Kiroku.Store.Effect (Store)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (EventId)

-- ---------------------------------------------------------------------------
-- Discriminator and payload
-- ---------------------------------------------------------------------------

-- | The payload @"kind"@ tag that marks a 'keiro_timers' row as a workflow
-- sleep, distinguishing it from an ordinary process-manager timer so a single
-- timer worker can route each correctly.
workflowSleepKind :: Text
workflowSleepKind = "keiro.workflow.sleep"

-- | Build the JSON payload carried on a workflow-sleep timer row. The first
-- argument is the generation that armed the timer; the second is the full
-- @"sleep:\<suffix\>"@ journal step name the firing will record.
sleepTimerPayload :: Int -> Text -> Value
sleepTimerPayload gen fullStep =
  object
    [ "kind" Aeson..= workflowSleepKind,
      "step" Aeson..= fullStep,
      "gen" Aeson..= gen
    ]

-- | Whether a timer payload carries the workflow-sleep discriminator. Decoding
-- its fields is 'parseSleepPayload''s job.
isWorkflowSleepPayload :: Value -> Bool
isWorkflowSleepPayload = \case
  Object fields -> KeyMap.lookup "kind" fields == Just (String workflowSleepKind)
  _ -> False

-- | Recognise a workflow-sleep timer and read its journal step and generation.
-- Other timer kinds return @Right Nothing@ for dispatch to their own handler.
-- A sleep with missing or malformed fields is a decode failure.
parseSleepPayload :: Value -> Either Text (Maybe (Text, Int))
parseSleepPayload = \case
  Object fields
    | KeyMap.lookup "kind" fields == Just (String workflowSleepKind) ->
        if KeyMap.member "gen" fields
          then first Text.pack (Just <$> parseEither (\o -> (,) <$> o Aeson..: "step" <*> o Aeson..: "gen") fields)
          else Left "workflow sleep payload is missing gen. Finish these timers on Keiro 0.27.0.0 before upgrading."
  _ -> Right Nothing

-- ---------------------------------------------------------------------------
-- Deterministic ids and step names
-- ---------------------------------------------------------------------------

-- | The deterministic timer id for a sleep. Generation 0 keeps the legacy v5
-- UUID over @(\"keiro\":\"workflow-sleep\":name:id:fullStep)@ so in-flight
-- pre-change timers remain signalable. Generations 1 and later include the
-- generation component so a sleep after 'Keiro.Workflow.continueAsNew' never
-- collides with a prior generation's terminal timer row.
--
-- The seed is hashed as UTF-8 bytes ('identitySeedBytes'), which is
-- byte-identical to the original codepoint encoding for ASCII seeds and
-- collision-free for the rest; see
-- @docs\/adr\/0024-deterministic-ids-hash-utf-8-seed-bytes-and-are-frozen-replay-identity.md@.
sleepTimerId :: WorkflowName -> WorkflowId -> Int -> Text -> TimerId
sleepTimerId name wid gen fullStep =
  TimerId $
    UUID.V5.generateNamed UUID.V5.namespaceURL $
      identitySeedBytes $
        Text.intercalate
          ":"
          components
  where
    components
      | gen <= 0 =
          [ "keiro",
            "workflow-sleep",
            unWorkflowName name,
            unWorkflowId wid,
            fullStep
          ]
      | otherwise =
          [ "keiro",
            "workflow-sleep",
            unWorkflowName name,
            unWorkflowId wid,
            Text.pack (show gen),
            fullStep
          ]

-- | The durable journal step name for a sleep: the user's suffix prefixed with
-- 'sleepStepPrefix'. @'sleepStepName' (StepName \"cool\") == \"sleep:cool\"@. The
-- prefix keeps the journal self-describing — an operator scanning it sees
-- @sleep:@ and knows the entry is a durable wait, not an ordinary step.
sleepStepName :: StepName -> Text
sleepStepName (StepName suffix) = sleepStepPrefix <> suffix

-- ---------------------------------------------------------------------------
-- Authoring surface
-- ---------------------------------------------------------------------------

-- | 'awaitStep' specialised to a 'Value' result. The recorded sleep completion
-- carries JSON @null@; 'Value''s 'FromJSON' is the identity, so any recorded
-- result decodes, which decouples the sleep from a @FromJSON ()@ instance.
awaitValue :: (Workflow :> es) => StepName -> Eff es () -> Eff es Value
awaitValue = awaitStep

-- | Durably pause the workflow for @delta@ under the stable name @userStep@.
-- On the first encounter this arms a deterministic 'keiro_timers' row and
-- suspends the run; the suspension resolves when a timer worker fires the row
-- (see 'workflowSleepFireAction') and journals the sleep's completion, after which
-- a later run replays past the sleep without re-arming.
--
-- The arming action is idempotent (a resumed workflow re-runs it until the sleep
-- resolves): it inserts with a deterministic 'sleepTimerId' only when the row is
-- absent, so the first @fire_at@ persists across every resume pass.
sleepNamed ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  StepName ->
  NominalDiffTime ->
  Eff es ()
sleepNamed userStep delta = do
  (name, wid) <- currentWorkflow
  gen <- currentRunGeneration
  let full = sleepStepName userStep
      armedStep = StepName full
  void . awaitValue armedStep $ do
    now <- liftIO getCurrentTime
    let request =
          TimerRequest
            { traceContext = Nothing,
              timerId = sleepTimerId name wid gen full,
              processManagerName = unWorkflowName name,
              correlationId = unWorkflowId wid,
              fireAt = addUTCTime delta now,
              payload = sleepTimerPayload gen full
            }
    -- Only the arm that created the timer writes the wake hint. Replays
    -- leave both fire_at and wake_after untouched, so re-entering a due or
    -- already-fired sleep cannot postpone discovery. Firing clears the
    -- hint in the same transaction as its journal append.
    tracer <- currentWorkflowTracer
    tracedRequest <- captureTimerTraceContext tracer request
    runTransaction $ do
      inserted <- scheduleTimerOnceTx tracedRequest
      when inserted (setWorkflowWakeAfterTx name wid (request ^. #fireAt))

-- | Durably pause the workflow for @delta@ under an ordinal name (the @N@th
-- sleep in a run becomes @sleep:N@). Convenient but its determinism is
-- conditional — see the module header. Prefer 'sleepNamed' for anything that must
-- survive a code change mid-flight.
sleep :: (Workflow :> es, Store :> es, IOE :> es) => NominalDiffTime -> Eff es ()
sleep delta = do
  n <- freshOrdinal "sleep"
  sleepNamed (StepName (Text.pack (show n))) delta

-- ---------------------------------------------------------------------------
-- Firing and worker wiring
-- ---------------------------------------------------------------------------

-- | The fire action for workflow-sleep timers. For a 'TimerRow' whose payload
-- is a workflow-sleep discriminator, read the owning workflow from the row's
-- @processManagerName@ (= workflow name) and @correlationId@ (= workflow id),
-- resolve the generation that armed the timer, append a @StepRecorded@
-- completion (@result = null@) to that generation's journal, and return the
-- deterministic 'EventId' so the worker marks the timer @Fired@.
--
-- 'Nothing' means the row needs no @Fired@ mark: either its payload is not a
-- workflow sleep, or this action already settled it. A sleep owned by a
-- terminal workflow is cancelled. A sleep whose owner's stored identity is
-- parked, or whose payload a release before 0.28 wrote without @gen@, is
-- dead-lettered with the reason in @last_error@. Use 'workflowSleepOrPmFire'
-- (through 'runWorkflowTimerWorker' or 'drainWorkflowSleepTimers') to
-- delegate only non-sleep rows to a process-manager fire action.
--
-- Idempotent: 'prepareJournalAppend' pre-checks the generation-scoped step and
-- the event id is deterministic, so at-least-once timer firing yields
-- exactly-once journaling even after the workflow has rotated.
workflowSleepFireAction ::
  (Store :> es, IOE :> es) => TimerRow -> Eff es (Maybe EventId)
workflowSleepFireAction = workflowSleepFireActionTraced Nothing

-- | Explicitly trace the wake append using the timer fire span.
workflowSleepFireActionTraced :: (Store :> es, IOE :> es) => Maybe Tracer -> TimerRow -> Eff es (Maybe EventId)
workflowSleepFireActionTraced tracer row =
  sleepFire tracer row <&> \case
    NotASleep -> Nothing
    SleepSettled fired -> fired

-- | What the sleep fire action did with one claimed row.
data SleepFire
  = -- | Not a workflow sleep: another fire action owns the row.
    NotASleep
  | -- | A workflow sleep this action settled: fired (with the journal event to
    -- mark it by), or already cancelled or dead-lettered (with 'Nothing').
    SleepSettled !(Maybe EventId)

-- The owner is checked before the payload is decoded, so a malformed or
-- retired sleep of a terminal workflow is cancelled like any other, and only a
-- live owner's sleep is dead-lettered.
sleepFire :: (Store :> es, IOE :> es) => Maybe Tracer -> TimerRow -> Eff es SleepFire
sleepFire tracer row
  | not (isWorkflowSleepPayload (row ^. #payload)) = pure NotASleep
  | otherwise = do
      let nameText = row ^. #processManagerName
          widText = row ^. #correlationId
          (name, wid) = storedWorkflowCoordinates nameText widText
          deadLetter reason = SleepSettled Nothing <$ deadLetterTimer (row ^. #timerId) reason
      Instance.lookupInstance name wid >>= \case
        Just instanceRow
          | instanceRow ^. #status
              `elem` [Instance.WfCompleted, Instance.WfCancelled, Instance.WfFailed] ->
              SleepSettled Nothing <$ cancelTimer (row ^. #timerId)
        _ -> case storedIdentityProblem nameText widText of
          Just problem -> deadLetter (renderStoredIdentityProblem problem)
          Nothing -> case parseSleepPayload (row ^. #payload) of
            Left problem -> deadLetter problem
            -- Unreachable: the kind was checked above.
            Right Nothing -> pure NotASleep
            Right (Just (full, targetGen)) -> SleepSettled <$> fireSleep tracer name wid full targetGen

fireSleep :: (Store :> es, IOE :> es) => Maybe Tracer -> WorkflowName -> WorkflowId -> Text -> Int -> Eff es (Maybe EventId)
fireSleep tracer name wid full targetGen = do
  now <- liftIO getCurrentTime
  metadata <- journalTraceMetadata tracer
  appendTx <-
    prepareJournalAppendWithMetadata
      metadata
      name
      wid
      targetGen
      (StepRecorded {stepName = full, result = Null, recordedAt = now})
  -- Only a *fresh* append is a successful fire, and only a successful
  -- fire clears the wake hint. A re-fire (the first fire committed its
  -- append but the worker crashed before marking the timer fired) sees
  -- JournalAlreadyPresent; by then the workflow may have armed a
  -- \*different* sleep whose insert wrote the current hint, and only a
  -- first arm ever writes it, so clearing here would erase a live hint
  -- that nothing rewrites — hot-polling the workflow until the newer
  -- timer fires.
  outcome <-
    runTransaction $ do
      outcome <- appendTx
      case outcome of
        JournalAppended {} -> clearWorkflowWakeAfterTx name wid
        _ -> pure ()
      pure outcome
  case outcome of
    JournalAppended {} ->
      pure (Just (deterministicJournalId name wid targetGen full))
    JournalAlreadyPresent {} ->
      pure (Just (deterministicJournalId name wid targetGen full))
    -- The workflow went terminal between the instance lookup above and
    -- this transaction, so the sleep completion was declined. The timer
    -- is still this action's to settle: returning the id marks it fired
    -- rather than leaving it to be requeued forever against a workflow
    -- that will never accept it.
    JournalRefusedTerminal {} ->
      pure (Just (deterministicJournalId name wid targetGen full))
    JournalRefusedParked {} ->
      pure (Just (deterministicJournalId name wid targetGen full))
    JournalAppendConflict err ->
      throwIO (WorkflowJournalAppendError (Text.pack (show err)))

-- | A timer worker pass that handles __both__ workflow-sleep timers and
-- ordinary process-manager timers. For each claimed timer: if its payload is a
-- workflow sleep, wake the workflow; otherwise delegate to the supplied
-- process-manager fire action.
--
-- A deployment that runs only workflows can pass @\\_ -> pure Nothing@ as the
-- fallback (or use 'workflowSleepFireAction' directly with
-- 'Keiro.Timer.runTimerWorker'). A deployment that mixes process-manager timers
-- and workflow sleeps passes its existing PM fire action so one worker drains
-- both kinds.
runWorkflowTimerWorker ::
  (IOE :> es, Store :> es) =>
  Maybe KeiroMetrics ->
  UTCTime ->
  -- | Fallback fire action for non-sleep (process-manager) timers.
  (TimerRow -> Eff es (Maybe EventId)) ->
  Eff es (Maybe TimerRow)
runWorkflowTimerWorker = runWorkflowTimerWorkerWith defaultTimerWorkerOptions

runWorkflowTimerWorkerWith :: (IOE :> es, Store :> es) => TimerWorkerOptions -> Maybe KeiroMetrics -> UTCTime -> (TimerRow -> Eff es (Maybe EventId)) -> Eff es (Maybe TimerRow)
runWorkflowTimerWorkerWith options metrics now pmFire =
  runTimerWorkerWith metrics options now (workflowSleepOrPmFire (options ^. #tracer) pmFire)

-- | 'runWorkflowTimerWorker' over a whole batch: drain up to @limit@ due timers
-- in one pass, routing each to the workflow-sleep fire action or the supplied
-- process-manager fallback exactly as the single-claim worker does.
--
-- This is what a deployment wants when many sleeps come due together. The
-- single-claim worker drains a backlog of @K@ due sleeps at one per poll tick,
-- so the last sleeping workflow waits @K@ ticks to wake; one drain pass with a
-- large enough limit wakes them all. Per-timer semantics are unchanged
-- ('Keiro.Timer.drainDueTimersWith'), so a sleep still fires at-least-once and
-- still pins to the generation that armed it.
drainWorkflowSleepTimers ::
  (IOE :> es, Store :> es) =>
  Maybe KeiroMetrics ->
  UTCTime ->
  -- | Maximum timers to process in this pass.
  Int ->
  -- | Fallback fire action for non-sleep (process-manager) timers.
  (TimerRow -> Eff es (Maybe EventId)) ->
  Eff es Int
drainWorkflowSleepTimers = drainWorkflowSleepTimersWith defaultTimerWorkerOptions

drainWorkflowSleepTimersWith :: (IOE :> es, Store :> es) => TimerWorkerOptions -> Maybe KeiroMetrics -> UTCTime -> Int -> (TimerRow -> Eff es (Maybe EventId)) -> Eff es Int
drainWorkflowSleepTimersWith options metrics now limit pmFire =
  drainDueTimersWith metrics options now limit (workflowSleepOrPmFire (options ^. #tracer) pmFire)

-- | Route one claimed timer: a workflow sleep wakes its workflow, anything else
-- falls through to the caller's process-manager action.
workflowSleepOrPmFire ::
  (IOE :> es, Store :> es) =>
  Maybe Tracer ->
  (TimerRow -> Eff es (Maybe EventId)) ->
  TimerRow ->
  Eff es (Maybe EventId)
workflowSleepOrPmFire tracer pmFire row =
  sleepFire tracer row >>= \case
    SleepSettled fired -> pure fired
    NotASleep -> pmFire row
