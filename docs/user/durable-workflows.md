---
type: Reference
title: Durable Workflows
description: Reference named steps, durable waits, awakeables, child workflows, resume workers, and journal snapshots.
docId: DOC-8
tags: [keiro, workflows, durability, reference]
generated:
  by: human:nadeem
  at: 2026-08-14T15:06:34Z
timestamp: 2026-12-28T05:20:31Z
---

# Durable Workflows

For commands run from this repository, enter `nix develop` first. It supplies
the project compiler, PostgreSQL, and Z3 used by the tests.

Durable workflows let you write a long-running, multi-step process as an ordinary
imperative function whose **named** checkpoints are journaled, so it can pause —
across a crash, a redeployment, or an idle wait — and resume by re-invoking it
from the top while short-circuiting the steps it already completed. The runtime
lives in the `Keiro.Workflow` module family. For a worked, runnable example see
the [Durable Workflows guide](../guides/durable-workflows.md) and the `jitsurei`
demo (`cabal run jitsurei:exe:jitsurei-demo -- workflow`).

## Import surface

```haskell
import Keiro.Workflow              -- the effect, step, runWorkflow, runWorkflowWith, the journal codec
import Keiro.Workflow.Sleep        -- sleepNamed / sleep, runWorkflowTimerWorker
import Keiro.Workflow.Awakeable    -- awakeableNamed / awakeable, signalAwakeable, cancelAwakeable
import Keiro.Workflow.Child        -- spawnChild, awaitChild, cancelChild
import Keiro.Workflow.Resume       -- resumeWorkflowsOnce, the registry, the resume worker
import Keiro.Workflow.Snapshot     -- workflowStateCodec (snapshot discriminant)
```

The umbrella `Keiro` module does **not** re-export the workflow surface; import
`Keiro.Workflow*` directly, the same way you import `Keiro.Timer` or
`Keiro.Outbox`.

## The effect, the type, and running

```haskell
data Workflow :: Effect
data WorkflowOutcome a = Completed a | Suspended | Cancelled | Failed | ContinuedAsNew

runWorkflow     :: (IOE :> es, Store :> es, Error StoreError :> es) => WorkflowName -> WorkflowId -> Eff (Workflow : es) a -> Eff es (WorkflowOutcome a)
runWorkflowWith :: (IOE :> es, Store :> es, Error StoreError :> es) => WorkflowRunOptions -> WorkflowName -> WorkflowId -> Eff (Workflow : es) a -> Eff es (WorkflowOutcome a)

data WorkflowRunOptions = WorkflowRunOptions
  { snapshotPolicy :: SnapshotPolicy WorkflowState
  , pageSize       :: Int32
  , metrics        :: Maybe KeiroMetrics
  , tracer         :: Maybe Tracer
  , activePatches  :: Set PatchId
  , leaseHeartbeat :: Maybe LeaseHeartbeat
  }
defaultWorkflowRunOptions :: WorkflowRunOptions
```

`runWorkflowWith` is the single canonical entry point; `runWorkflow` is it with
`defaultWorkflowRunOptions`. The resume worker re-invokes through `runWorkflowWith`
so a resumed run honours the same options. Set option fields with the generic-lens
label (`opts & #snapshotPolicy .~ p`, `opts & #metrics .~ Just m`) — a bare record
update is ambiguous because `snapshotPolicy` collides with keiki's `EventStream`
field of the same name.

The resume worker supplies `leaseHeartbeat` automatically and renews before
fresh step actions and unresolved await arms. Leave it `Nothing` for direct
runs. Size `WorkflowResumeOptions.leaseTtl` above the longest single action or
arm; a lost lease throws `WorkflowLeaseLost` before further side effects and is
counted as a lease skip rather than a crash.

## The four primitives

```haskell
step            :: (Workflow :> es, ToJSON a, FromJSON a) => StepName -> Eff es a -> Eff es a
sleepNamed      :: (Workflow :> es, Store :> es, IOE :> es) => StepName -> NominalDiffTime -> Eff es ()
awakeableNamed  :: (Workflow :> es, Store :> es, IOE :> es, FromJSON a) => StepName -> Eff es (AwakeableId, Eff es a)
signalAwakeable :: (IOE :> es, Store :> es, ToJSON r) => AwakeableId -> r -> Eff es Bool
cancelAwakeable :: (Store :> es) => AwakeableId -> Eff es Bool
spawnChild      :: (Workflow :> es, Store :> es) => WorkflowName -> WorkflowId -> Eff (Workflow : es) a -> Eff es (ChildHandle a)
awaitChild      :: (Workflow :> es, Store :> es, IOE :> es, FromJSON a) => ChildHandle a -> Eff es a
cancelChild     :: (IOE :> es, Store :> es) => ChildHandle a -> Eff es Bool
```

- `step name action` runs `action` and then journals its result. Once that record
  is durable, replay returns it without re-running the action. A crash after an
  external effect succeeds but before the journal append commits runs the action
  again, so step effects are at-least-once and must be idempotent.
- `sleepNamed name delta` arms a `keiro.keiro_timers` row and suspends; the timer
  worker's fire appends a `sleep:<name>` completion. `sleep delta` is the ordinal
  convenience form. Drain workflow-sleep timers with `runWorkflowTimerWorker`.
- `awakeableNamed name` allocates an opaque, random `AwakeableId`, journals it
  under `awkid:<name>`, and returns it with an `await` action. Publish or hand
  that returned id to the external system before awaiting; it cannot be
  recomputed from workflow coordinates. The publication action must upsert or
  deduplicate on the id because it has the same at-least-once step boundary.
- `spawnChild` records a child handle in the parent journal; `awaitChild` blocks
  the parent until the child completes. **Use a `WorkflowId` for the child that is
  distinct from the parent's** (discovery groups by `workflow_id`).

## Record journal keys in unit tests

Use `Keiro.Workflow.Recording.recordWorkflow` with `runPureEff` when the body
uses pure effects. Supply the workflow name and ID with
`defaultRecordingOptions`. Preload any step or await results the test should
replay and set the effective patch set for the simulated generation. The trace
returns raw journal keys in encounter order, including keys read from the
preload. `recordedKeys` returns distinct keys in first-encounter order.

Patch decisions follow the runtime's rule. When the preloaded journal holds no
key except the continuation seed, the recorder first records the active patch
set under `__workflow_patches__`, as a fresh generation does. A fresh `patch`
decision is then membership in the recorded set, and an absent set means
`False`. A test that preloads an ordinary step and activates a patch therefore
sees the patch as off, as a worker would. A recorded set the active patches do
not include still decides `True`. A malformed set raises
`WorkflowStepDecodeError`.

An unresolved await ends the recording at that label and skips its arming
action. The recording models one invocation with an in-memory journal. Fresh
steps still run their real actions in the caller's effects: only the journal is
replaced. A body that calls `spawnChild`, `sleep` or `awakeable` against a real
store writes those durable rows. Use the durable runner to exercise the
step-index fallback, leases, cancellation, and arming actions. Helpers whose
types require `Store` still need a handler.

## Versioning and rotation

```haskell
continueAsNew :: (Workflow :> es, ToJSON s) => s -> Eff es a
restoreSeed   :: (Workflow :> es, ToJSON s, FromJSON s) => s -> Eff es s
patch         :: (Workflow :> es) => PatchId -> Eff es Bool
newtype PatchId = PatchId { unPatchId :: Text }
```

- `continueAsNew seed` (EP-48) rotates a long-running workflow onto a fresh
  journal *generation*, carrying `seed` forward so the per-generation journal
  stays bounded even for an unbounded number of steps. Read the seed back at the
  top of the body with `restoreSeed def` (a journaled step that returns the
  carried value on a rotated generation or `def` on the first). A rotating run
  returns the `ContinuedAsNew` outcome; the resume worker drives it forward on
  its current generation. Generation 0 keeps the legacy `wf:<name>-<id>` stream
  name; generation `g > 0` uses `wf:<name>-<id>#<g>`.
  Any `awakeableNamed` allocation in the new generation returns a fresh opaque
  id. Publish that new id again using an idempotent callback keyed by the id;
  the id handed out by the prior generation no longer wakes the live one.
- `patch pid` (EP-49) returns a **stable, journaled** branch decision: `True` for
  an instance that is fresh at this point (run the new logic), `False` for one
  already in flight when the patch shipped (keep the old logic). The decision is
  journaled once under `patch:<pid>` and replayed verbatim forever. This is an
  escape hatch for changes that cross-cut multiple steps. Preserve a retained
  step's name and result reader for source refactors. A new `StepName` creates
  a fresh action, so use it only when repeating that action for in-flight runs
  is intentional and safe. Renaming does not migrate an incompatible recorded
  result. Never reuse a retired `PatchId`.

Changing a journaled step-result type in place makes resume fail. See
[Deploy Ordering](deploy-ordering.md#8-treat-workflow-step-results-as-permanent)
for the rollout and current recovery boundary.

## Guarding application writes

Suppose an operator reviews two runs before stopping admissions to a resource.
Use `Keiro.Workflow.Guard` when both runs must still match at application
commit. First follow the [migration 0036 rollout](migrations.md#reviewed-workflow-cancellation-and-collection).
A review saves each exact name, ID, generation and incarnation UUID. Rotation
keeps the UUID. Recreating a collected key changes it, even at generation zero
with identical timestamps. Refresh any review that lacks this UUID.

Run preview and confirmation as **separate read-write Read Committed
transactions** on the primary, for example with
`Kiroku.Store.Transaction.runTransaction`. In each one, lock the application
roots in stable order, recheck authorization and enumerate membership under
those locks. Every admission and membership writer must follow that protocol.
Finish taking contended application locks before making one guard call for
the entire set. Never chain calls to split a large request.

Here the owner supplies `lockAndList`, which locks the resource and reads
first admission time and all keys, and `writeBoth`, which inserts a command
receipt bound to the saved review and the stop record. The example accepts
two distinct runs at generation zero created by first admission. It requires
a recorded ingest step for each and compares the exact values on confirmation.
Other policies may accept later generations.

```haskell
{-# LANGUAGE OverloadedStrings #-}
module StopAdmissions where

import Data.Aeson (Value)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Time (UTCTime)
import Hasql.Transaction qualified as Tx
import Keiro.Workflow (StepName(..))
import Keiro.Workflow.Guard

type Members = Tx.Transaction (UTCTime, [WorkflowKey])
type Saved = [(WorkflowExpectation, Value)]

facts :: UTCTime -> WorkflowReview -> Tx.Transaction (Maybe Saved)
facts admitted rows = sequence <$> traverse readOne (Map.elems rows)
  where
    readOne row
      | createdAt row > admitted || generation (expectation row) /= 0 =
          pure Nothing
      | otherwise = do
          result <- lookupReviewedStepTx row (StepName "ingest")
          pure (fmap (\v -> (expectation row, v)) result)

preview :: Members -> Tx.Transaction (Either WorkflowGuardFailure (Maybe Saved))
preview lockAndList = do
  (admitted, keys) <- lockAndList
  locked <- lockWorkflowInstancesTx keys
  traverse (\rows -> if Map.size rows == 2
                     then facts admitted rows else pure Nothing) locked

confirm :: Members -> Saved -> (Saved -> Tx.Transaction ())
        -> Tx.Transaction (Either WorkflowGuardFailure Bool)
confirm lockAndList saved writeBoth = do
  (admitted, keys) <- lockAndList
  if length keys /= 2 || sort keys /= map (key . fst) saved
    then pure (Right False)
    else withExpectedWorkflowsTx (map fst saved) $ \rows -> do
      current <- facts admitted rows
      if current == Just saved
        then writeBoth saved >> pure True
        else pure False
```

Store only a successful `Right (Just saved)` preview in trusted application
storage. The expectation has JSON instances. Pass that saved value to
`confirm`. A membership mismatch returns `Right False` before the guard.
A guard refusal returns `Left` and skips the callback. A policy mismatch
inside it returns `Right False` without writes. The runnable PostgreSQL
example in [WorkflowGuardSpec](../../keiro/test/WorkflowGuardSpec.hs) includes
the root, membership, JSON storage and both inserts.

**Confirm commit before reporting a stop.** Even `Right True` can come back
after `Tx.condemn`. A typed refusal leaves earlier writes and locks in the
transaction. Condemn it to roll them back, or commit only intended audit
work. Never rely on locks after rolling back to an earlier savepoint.
Let SQL errors propagate. A runner may retry the whole transaction, so keep
external actions out. After connection loss, resolve the command against
the durable receipt and exact review in a fresh transaction before retrying.

### Bounds and refusals

- Supply 1–100 distinct name and ID pairs. Each component must pass identity
  validation, contain no zero byte and fit in 512 UTF-8 bytes. The store's
  stream-name limit applies separately. Empty, oversized, duplicate and
  malformed input and negative expectations fail before locking.
- Read-only, Repeatable Read and Serializable return `UnsupportedTransaction`.
  The guard requires fresh statement views after locking each instance.
- Shared locks are acquired in name then ID order. `Unavailable` means a
  missing or writer-locked row. Retry a busy review unchanged in a fresh
  transaction. For `InstanceReplaced` or `GenerationChanged`, review again.
  Never substitute a fresh expectation automatically.
- A terminal row is eligible until collection starts. Stop on
  `GuardCollectionStarted`. Investigate `AmbiguousIdentity` (including
  legacy shared streams) and `InconsistentHistory` separately. The guard
  never repairs history. A step-free generation zero is valid.

Keep transactions short and set statement, lock and transaction timeouts.
Skipping busy rows does not bound schema waits. Overlapping readers can
proceed, but shared locks can delay ordinary workflow updates. Inside the
guard, use selected reads and application writes only. Never append to the
store, mutate a workflow or take another root lock. A step read observes
the indexed value at that statement in the locked generation. `Nothing`
differs from `Just Null` and an absent step may appear later. Observations
carry no locks outside the transaction.

## Cancelling a reviewed execution

Use `cancelWorkflow name wid` when the intent follows the current workflow
through rotation. For a confirmation screen use `previewWorkflowCancellation`
and `cancelReviewedWorkflow` from `Keiro.Workflow`. A review binds the instance
UUID (its **incarnation**) and generation. A linked child also binds the parent
incarnation, generation and exact result step. A review grants no authority.
Authorize the caller, show the reviewed coordinates, and keep the saved request
in trusted application storage.

This example uses `Data.Aeson` as `A` and `Data.UUID.V4` as `UUID`.
`confirm` returns only after approval. `save` durably records the bytes before
sending. `showRefusal` and `report` are application callbacks.

```haskell
confirmCancellation name wid = do
  preview <- previewWorkflowCancellation name wid
  case preview of
    Left why -> showRefusal why
    Right reviewed -> do
      confirm reviewed
      op <- liftIO UUID.nextRandom
      let command = CancellationRequest reviewed op "ticket-1043"
      save op (A.encode command)
      cancelReviewedWorkflow command >>= report

recoverCancellation bytes =
  case A.eitherDecode bytes of
    Left problem -> invalidSavedRequest problem
    Right command -> cancelReviewedWorkflow command >>= report
```

After a timeout or lost reply, retry those exact bytes. `CancellationAccepted`
and `CancellationReplayed` carry the same receipt, including the original time
and marker ID. A receipt proves a past commit even after collection or reuse.
Keep the nonempty attribution free of secrets. Use a fresh UUID per command
across the store. Keiro retains receipts independently of workflows without
automatic expiry. Preserve them in backups for the full retry lifetime.

On `CancellationStale`, obtain a fresh review, approval and key. A missing
target, unsupported review or already terminal workflow leaves the key unbound.
`CancellationKeyConflict` means that key already identifies another request.
Check the saved request before proceeding. A different key cannot recover a
receipt. Treat storage errors as errors and recover using the saved command.

A child cancellation normally delivers the cancellation result to the parent.
`DeliveryAlreadyPresent` confirms an identical result was indexed earlier.
`DeliveryWithheld` records that a failed or cancelled parent refused the wake.
The child still stopped. A completed parent can receive a result and stays
completed. A new spawn against an unlinked terminal or collecting child raises
`WorkflowJournalAppendError` before the spawn step succeeds. An existing link
can still be reattached to recover its recorded outcome. In-flight actions may
finish. Neither cancellation API cascades to descendants.


## Resolving a reviewed awakeable

Use `Keiro.Workflow.Awakeable` when you need to answer which operator or
timeout resolved a particular approval. Ordinary `signalAwakeable` remains
available for early signals, legacy waits and repair. Its Boolean reports a
promise transition. A failed workflow can accept that transition without a
journal entry.

Call `reviewAwakeable name wid generation (StepName "approval") aid` with the
allocation label and the opaque ID returned by the workflow. A successful
`ReviewedAwakeable` contains a `WorkflowExpectation` (coordinates, generation
and incarnation UUID), the label and the ID. Compare any previously bound
incarnation. Save the entire JSON value in trusted storage with the request.
Review can fail between allocation and actual suspension, or when the workflow
is waiting on a different promise. Retry an early review. Never replace a
submitted target with a newer review.

### Committing and confirming a decision

The application owns the grant, deadline and receipt tables in the same
PostgreSQL database. Give each request a stable, globally unique operation key
and each call a fresh attempt UUID outside any transaction retry. Bind the
actor, immutable inputs, decision and exact target to the operation. Retain
receipts independently of workflow collection through the retry and timer
recovery windows. Enforce uniqueness on both the operation and the tuple
of incarnation, generation and awakeable ID.

Prepare `prepareGuardedAwakeableSignal tracer reviewed answer reserve finalCheck`
once. Run the returned transaction with `Kiroku.Store.Transaction.runTransaction`
at Read Committed. The following order keeps competing submissions consistent.

1. Lock the application decision row even when no receipt exists. Protect
   mutable authority inputs in the same order on every path. Check receipts
   by operation and by target before testing whether the promise is pending.
   An existing decision goes straight to confirmation.
2. For fresh work, execute the prepared action inside that transaction. Enter
   without holding a workflow row lock. Keiro locks the generation, result
   step and promise, then rechecks the reviewed suspension, allocation,
   lifecycle and index. On `PromiseBusy`, retry the operation after the
   competing writer finishes.
3. In `reserve`, verify the `WakeCandidate` against the bound request and
   current permissions. Use PostgreSQL `clock_timestamp()` after lock waits.
   Insert the receipt with the attempt UUID and candidate event ID only on
   acceptance. Never overwrite a winner. Keiro completes the promise, appends
   the ordinary result, inserts a fresh index entry and changes that exact
   suspended owner to running. In `finalCheck`, recheck the deadline on the
   locked facts. Return `Left` to veto either callback. Both callbacks must
   contain only short, retry-safe SQL. Any refusal rolls back the transaction.
4. **Confirm on the primary in a new transaction.** Even a returned
   `Right eventId` can accompany a rollback if any code called `Tx.condemn`.
   Recheck read authority. Read the winning receipt by both keys and verify
   the same row, actor, inputs, decision, exact target and event ID. Only a
   matching attempt UUID proves this call won. Defer notifications until
   confirmation.

A matching operation with another attempt is a replay, even after completion
or rotation. Changed inputs, actor or coordinates under that key are a
conflict. A different operation for the same target lost. Verify the winner's
own bound request before disclosing it. Equal answers and deterministic event
IDs cannot identify the actor. An ordinary settlement without a receipt is
unattributed. Never create a receipt during repair. After an uncertain commit
or failed confirmation, withhold success and retry the lookup with the saved
key. Retry delivery only after a successful read finds no receipt and the
same wait still qualifies. A wake makes the owner discoverable. Later actions
can still fail or run more than once.

### Timeouts and deployment

For an application decision timer, persist its ID, owner, deadline and private
payload token with the request. Verify all four against the claimed row in
`runTimerWorkerWith`. Use a stable timeout operation. Admit a human decision
before the deadline and a timeout at or after it. Return `Just` the confirmed
winner's event ID for this wait, including a replay or another winner.
Return `Nothing` for an early or unconfirmed fire. A stale firing can be
requeued and recover the receipt without appending again. Cancel an abandoned
timer. If cleanup after consumption cancels first, the timer stays `Cancelled`
without a fired event ID. If acknowledgement wins, it stays `Fired` with the
receipt ID and cancellation returns `False`. Read `lookupTimer` for final
state. The worker returns the row as claimed.

Apply migrations 0036 and 0037 first. Budget for 0036's exclusive table
rewrite. Drain old collectors and upgrade all collection, resurrection and
workflow writers before enabling guarded admissions. Version legacy waits
explicitly. Older waits start with unknown suspension evidence. A missing
binding on a new wait always fails closed. Route all resolvers for bound
waits through the guard, including timeouts.

To roll back, stop new admissions and drain writers. Keep the schema and
receipts. Finish reserved collections with a compatible collector. After
running older writers, stop writers and clear stale `awaiting_awakeable_id`
values before re-enabling the feature. Require fresh suspension and review.
Never downgrade a bound wait to ordinary signaling.

The [PostgreSQL example](../../keiro/test/GuardedAwakeableSpec.hs) demonstrates
receipt reservation, confirmation, timer recovery and the two cleanup orders.


## Journal stream and tables

```haskell
workflowStreamName   :: WorkflowName -> WorkflowId -> StreamName        -- "wf:<name>-<id>"
workflowJournalCodec :: Codec WorkflowJournalEvent
data WorkflowJournalEvent
  = StepRecorded { stepName :: Text, result :: Value, recordedAt :: UTCTime }
  | WorkflowCompleted { recordedAt :: UTCTime }
  | WorkflowCancelled { recordedAt :: UTCTime }
  | WorkflowFailed    { reason :: Text, recordedAt :: UTCTime }
  | WorkflowContinuedAsNew { generation :: Int, recordedAt :: UTCTime }  -- EP-48 rotation marker
```

Each instance journals to `wf:<name>-<id>` (generation 0; a rotated generation
`g` lives on `wf:<name>-<id>#<g>`). The suspension primitives journal their
completions as `StepRecorded` under reserved prefixes — `sleep:`, `awkid:`,
`awk:`, `child:` — never as new event types. `awkid:<label>` holds the journaled
opaque allocation; `awk:<uuid>` holds its resolved payload. The `patch` decision
(EP-49) is likewise a `StepRecorded` under the `patch:` prefix, and
`continueAsNew` (EP-48) adds the one terminal `WorkflowContinuedAsNew` rotation
marker. The runtime uses the following tables in the `keiro` schema, alongside the instance and receipt tables.
`keiro.keiro_workflow_steps` (the step-lookup index that backs replay and
unfinished-workflow discovery) and `keiro.keiro_awakeables` (pending external
completions); child links live in `keiro.keiro_workflow_children`.

## The resume worker

```haskell
data WorkflowDef es = forall a. (ToJSON a) => WorkflowDef { runDef :: WorkflowId -> Eff (Workflow : es) a }
type WorkflowRegistry es = Map WorkflowName (WorkflowDef es)

resumeWorkflowsOnce       :: (IOE :> es, Store :> es, Error StoreError :> es) => WorkflowResumeOptions -> WorkflowRegistry es -> Eff es ResumeSummary
resumeWorkflowsOnceUpTo   :: (IOE :> es, Store :> es, Error StoreError :> es) => Int -> WorkflowResumeOptions -> WorkflowRegistry es -> Eff es ResumeSummary
runWorkflowResumeWorker   :: (IOE :> es, Store :> es, Error StoreError :> es) => WorkflowRegistry es -> Eff es ()
defaultWorkflowResumeOptions :: WorkflowResumeOptions
```

`resumeWorkflowsOnce` discovers workflows with progress to make — one index
query over `keiro.keiro_workflows` returning instances that are `running`, or
`suspended` with a due wake hint — and re-invokes each through its registered
`WorkflowDef`, short-circuiting journaled steps. Discovery is *exact*: a
workflow parked on an unresolved awakeable, child, or future-dated sleep is
deliberately not returned. It returns a `ResumeSummary`
(`discovered`/`advanced`/`resumed`/`completed`/`stillSuspended`/`unknownName`/
`failed`/`transientErrors`/`leaseSkipped`/`paced`/`sleepDue`/`parked`/
`unregisteredNames`), which is a `Monoid` under field-wise addition.
`advanced` counts only durable movement; repeat bounded passes while it is
positive. A stopped pass with `sleepDue > 0` is waiting for a due sleep's timer
worker, so run or repair that worker instead of repeating resume passes.
`runWorkflowResumeWorker` loops on a poll interval. No `wf:` prefix subscription
is used, so there is no upstream dependency.

At the retry ceiling, only a newly committed failure marker increments
`failed` and `keiro.workflow.failed` or emits `ResumeWorkflowMarkedFailed`.
A crash that loses to cancellation still counts as a resume. An earlier fresh
step in that invocation counts once toward `advanced`.

Set `WorkflowResumeOptions.maxConcurrentAdvances` above its default of `1` to
advance several discovered workflows at once, so one slow step body does not
delay the rest of the pass. Size it against the store connection pool, not the
candidate count. With concurrency enabled, `logEvent` is called from several
threads and must be thread-safe.

The application-embedded operations console mounts the registry and options as
an `AppHooks.workflowResume` hook. `yourapp ops wf resume-once --limit N`
previews the candidates and, with `--force`, calls
`resumeWorkflowsOnceUpTo`. Database-only inspection and repair remain available
as `keiro-ops wf list|show|steps|journal|awakeable|cancel|resurrect|lease|gc`.

## Stored identities written by earlier releases

Keiro checks new coordinates strictly and trusts stored ones. `mkWorkflowIdentity`
checks every new workflow and every operator reference. Rows already in
`keiro.keiro_workflows`, `keiro_awakeables`, `keiro_workflow_children` and
`keiro_timers` are read by their exact stored text, because an earlier release
may have written a name or id that 0.28 refuses. Such a row runs normally unless
the identities derived from it are ambiguous. `storedIdentityProblem` reports
these shapes:

| Stored shape | Why it is ambiguous |
| --- | --- |
| empty name or empty id | there is no identity to address |
| `:` in the name or the id | journal and timer ids join their fields with `:`, so `('b', '1:x')` at generation 0 and `('b', '1')` at generation 1 derive the same ids |
| id ending in `#` and digits | `#<n>` is a rotated generation's stream suffix, so `x#2` at generation 0 names the stream of `x` at generation 2 |

A row with one of these shapes is *parked*. The resume pass sets it `suspended`
with `last_error` = `parked: <reason>`, logs `ResumeWorkflowParked`, increments
`keiro.workflow.parked`, reports `parked = 1` and does not discover it again. A
wake aimed at a parked workflow settles its own row and parks the owner instead
of throwing. A signalled or cancelled awakeable is settled. A finished child
keeps its result. A cancelled child link is marked. The parked recipient gets no
journal entry (`JournalRefusedParked`). A sleep timer owned by a parked workflow
is dead-lettered with the reason. Collection deletes terminal rows by their
exact text and never selects an id ending in `#<digits>`, because that stream
name could belong to another workflow's rotated generation.

A stored name that no registry can hold, such as `order-fulfillment v2`, is not
parked. It is counted in `unknownName`, as any unregistered name is.

An operator addresses such a row by its stored text: `keiro-ops wf show orders
tenant:42` prints the parked reason, and `wf cancel` previews and then settles
the workflow's rows without writing its stream. In code, `lookupStoredWorkflow`
returns the row and its coordinates, and `cancelParkedWorkflow` performs that
cancellation. Before upgrading, run `keiro-ops preflight stored-data` (see
[Operations](operations.md#stored-data-preflight)) to list parked identities and
the other formats 0.28 no longer reads.
[ADR-70](../adr/0070-stored-data-in-a-retired-format-is-counted-parked-and-reported.md)
records this rule and its scope.

## Writing your own wake source

Sleep timers, awakeables, and child workflows are not privileged: anything that
appends a `StepRecorded` under an awaited step name resolves that `awaitStep`.
What makes the built-ins correct is a property `appendJournalEntry` cannot give
you on its own. A custom wake source owes four things:

1. **A durable row keyed by the logical workflow, not by a generation** — the
   authority on whether the wake is pending, resolved, or abandoned. It must
   outlive a `continueAsNew` rotation.
   ([ADR 6](../adr/0006-workflow-wake-source-rows-govern-exposure-and-terminal-races.md))
2. **Delivery by appending under the awaited step name**, accepting that the
   append resolves the current generation with one query and commits in another,
   so a rotation landing in between strands the entry on the closed generation.
   A closed generation never resolves a live one.
   ([ADR 5](../adr/0005-workflow-awaits-fall-back-to-the-step-index-on-replay-misses.md))
3. **An arm that re-checks the row and re-delivers.** The arming action re-runs
   on every resume until the result is journaled, so re-reading your row and
   re-appending an already-resolved result is what repairs a stranded delivery.
   An arm that only *schedules* leaves the rotation race unrepaired.
4. **An instance-row write on every lifecycle transition**, in the transaction
   that performs it. Delivering through `appendJournalEntry` does this for you.
   A transition that appends nothing — abandoning a pending wake, as
   `cancelAwakeable` does — must write `keiro.keiro_workflows` itself, or the workflow
   is never re-examined and never observes the abandonment.
   ([ADR 23](../adr/0023-workflow-discovery-is-exact-and-the-instance-row-is-the-complete-wake-ledger.md))

Delivering into a workflow that has gone terminal is declined, not failed:
settle your own row and deliver nothing.

## What suspension costs

A workflow parked on an awakeable, a child, or a future-dated sleep costs the
resume worker **nothing** until something happens to it. Idle cost does not
scale with the number of parked workflows, so a thousand pending approvals are
a thousand rows, not a thousand replays per second.

What still costs a pass:

- A workflow whose sleep is due, until a timer worker fires it. Drain backlogs
  with the application-embedded `timer drain-once --limit N` command (backed by
  `drainDueTimersWith`) rather than one timer per poll tick.
- A crashed workflow retrying on its backoff ladder.
- Every re-invocation replaying its journal from the start, because
  `defaultWorkflowRunOptions` sets `snapshotPolicy = Never`. For workflows with
  long journals or many suspend/resume cycles, set `Every n` (or `OnTerminal`)
  so a resume hydrates from a snapshot plus the tail. See
  [Snapshots](snapshots.md).

## Snapshots

```haskell
workflowStateCodec :: StateCodec WorkflowState   -- fixed shape hash "keiro.workflow.stepmap.v1"
```

Set `WorkflowRunOptions.snapshotPolicy` (e.g. `Every 2`, `OnTerminal`) to
snapshot the accumulated step-result map so a resume hydrates from the snapshot
plus the journal tail instead of replaying every step. The shape hash is a fixed
sentinel — distinct from the `regFileShapeHash` used by aggregate snapshots,
because step names are dynamic.

## See also

- [Durable Workflows guide](../guides/durable-workflows.md) — the full worked
  example, prose-first, with the demo transcript.
- [Operations](operations.md) — running the resume worker, awakeable repair, and
  journal snapshot policy.
- The runnable source:
  [`../../jitsurei/src/Jitsurei/DurableWorkflow.hs`](../../jitsurei/src/Jitsurei/DurableWorkflow.hs).


## Inspecting instances

`Keiro.Workflow.Inspection` supplies bounded observations for tools. Status
classes partition stored rows without a clock: `running` means running with
zero attempts; `retrying` means running with nonzero attempts; `sleeping`
means suspended with `wake_after`; `awaiting` means suspended without it.
`completed`, `cancelled`, and `failed` are the terminal stored statuses. A
failed row remains discoverable even if it retains a lease.

`listWorkflowInstancesPage` accepts classes, an exact workflow name, half-open
creation/update windows (since inclusive, before exclusive), and `ByKey` or
`ByCreatedDesc`. Key order is `(workflow_id, workflow_name)` and uses the existing
primary-key range for unfiltered first and continuation pages. Its versioned
`wf-key2` cursor rejects the old default-order token. Creation order remains
`(created_at, workflow_name, workflow_id)` descending. The published legacy
`listWorkflowInstances` API retains its original name-first order.

Classification is computed from stored status, attempts and wake fields; no
inspection column or index is maintained by writers. Status, exact-name and
time-window filters can examine much of the remaining ledger, including an
absent match. Creation order can scan and sort the ledger. A returned-row limit
bounds output cardinality; only unfiltered primary-key traversal has page-sized
range work. Wide ordinary writer keys remain valid and use that same query;
continuation and response byte limits still apply.

Use host SQL/read deadlines and admission limits for every inspection read.
HTTP's dedicated pool has a 2-second SQL timeout and a 5-second read deadline;
direct library/CLI hosts supply their own policy. Update windows and creation-order
class filtering remain manual reads outside automatic feeds. Measure filtered
views at the intended population and cadence before enabling them automatically;
sparse/absent matches have no page-sized scan guarantee. Retained custom/generic
plans at 10,000 and 100,000 rows are in
[the v2 query evidence](../../keiro/bench/results/inspection/query-readside-v2/README.md).

The header is `lookupInstance` rendered with `instanceToJson`. Journal and
step pages resolve the current generation unless explicitly selected. Child
and awakeable pages use immutable creation keys. Awakeables include allocated
rows whose allocation step has not yet been journaled.

Child and awakeable owner pages can scan/sort a large owner's rows. They remain
manual reads outside automatic feeds; use host statement/read deadlines.
HTTP's dedicated inspection pool supplies a 2-second SQL timeout and a 5-second
read deadline. Direct library/CLI hosts supply their own timeout policy.

Page sizes are 1 through 500. Responses contain `items`, a PostgreSQL
`observed_at`, and `next_cursor` only when a look-ahead row exists; a full final
page has no cursor. Tokens are opaque and at most 4096 encoded bytes. A stored
key that cannot fit a required continuation fails with `inspection_result_too_large`
(HTTP 413); the page never returns a truncated or unusable cursor. Change
filters or ordering and restart without a cursor. Detail cursors bind the
owner; journal/step cursors also bind the generation. Rotation between pages
returns `cursor_generation_mismatch`; restart or explicitly select the old
generation. Pages observe then-current rows, not a snapshot held across calls.
The observation clock does not make separate ReadCommitted reads share a
snapshot. Inserts behind a cursor require a refresh from page one.

```bash
keiro-ops wf inspect list --status-class sleeping --limit 50 --json
keiro-ops wf inspect header approval wf-1 --json
keiro-ops wf inspect journal approval wf-1 --limit 50 --json
keiro-ops wf inspect steps approval wf-1 --generation 0 --limit 50 --json
keiro-ops wf inspect children approval wf-1 --limit 50 --json
keiro-ops wf inspect awakeables approval wf-1 --limit 50 --json
```

Continue with `--after CURSOR`. HTTP exposes `/wf/inspect/...` with snake_case
query keys. Legacy `wf list/show/steps/journal` retain their outer shapes;
instances add `status_class`, and step rows add `recorded_at`. Whole-read
compatibility commands can drain many pages. Browser tools should use the
bounded subtree: header inspection reads only the instance row. The
[HTTP runbook](../guides/serve-keiro-ops-over-http.md) documents deadlines,
byte caps, and host policy.

### Current headers and selected steps

When you already know the workflow identities, pass exact name/id pairs and
a shared list of step labels to `lookupCurrentWorkflowsSession`. Each nonempty
valid call reads the headers and the selected results at each header's
generation in one PostgreSQL statement. For example, given a Hasql pool
and the `OverloadedStrings` extension, you can inspect two approvals together.

```haskell
import qualified Hasql.Pool as Pool
import Keiro.Workflow.Inspection (lookupCurrentWorkflowsSession)
import Keiro.Workflow.Types (mkWorkflowIdentity)

readApprovals pool = do
  keys <- either (fail . show) pure $
    traverse (mkWorkflowIdentity "approval") ["wf-1", "wf-9"]
  Pool.use pool (lookupCurrentWorkflowsSession keys ["review", "decision"])
```

On `Right (Right rows)`, each key has one slot in input order. A missing
instance yields `Nothing`. A hit yields `Just (CurrentWorkflow header selectedResults)`,
including suspended and terminal workflows. Each label has one result slot
in order. `Nothing` means no step at this generation and `Just Null` means
the step recorded JSON null. Pass `[]` for labels to read headers alone.
Duplicate keys and labels retain their positions and consume the same
budgets as any other occurrence.

| Limit | Maximum | Refusal |
| --- | ---: | --- |
| `maxWorkflowBatchKeys` | 100 pairs | `TooManyWorkflowKeys` |
| `maxWorkflowBatchLabels` | 8 labels | `TooManyWorkflowLabels` |
| `maxWorkflowBatchInputBytes` | 262,144 bytes | `WorkflowBatchInputTooLarge` |
| `maxWorkflowBatchResultBytes` | 4,194,304 bytes | `WorkflowBatchResultTooLarge` |

`validateWorkflowBatch` checks counts and the total UTF-8 bytes of names,
ids and labels. A zero character gives `InvalidWorkflowBatchText`. The
session always checks inputs, even with no keys. Invalid inputs and a valid
empty key list issue no SQL. The latter returns `Right (Right [])` through
the pool.

PostgreSQL counts the UTF-8 bytes of id, name, status, last error and lease
owner once per hit, plus each present result rendered as `jsonb::text`.
SQL null costs zero and JSON null costs four bytes. The cap excludes fixed
fields, array metadata and protocol framing. Rendering large values takes
server work. Set pool limits and statement and read deadlines in the host.

`Right (Left refusal)` rejects the whole batch without returning any rows.
An outer `Left` reports a pool, storage or decoding failure. Split large
requests by keys or labels if separate snapshots are acceptable. Even one
header or result may exceed the cap. The application owns authorization
and interpretation. A read cannot guard a later write against rotation.

### Exact status counts

`countWorkflowInstancesByStatus (WorkflowCountsQuery Nothing)` returns exact
current-header counts for all seven status classes in one database statement.
Use `WorkflowCountsQuery (Just name)` for exact workflow-name equality, including
Unicode and literal wildcard characters. All seven fields are present, including
zeroes for an empty table or unknown name. Retained terminal rows count; journal
history and previous generations do not add instances. Storage failures and
statement cancellation propagate; they never become zeroes or partial counts.

```bash
keiro-ops wf inspect counts --json
keiro-ops wf inspect counts --workflow-name order-fulfillment --json
```

The response is `{observed_at, counts: {running, retrying, sleeping, awaiting,
completed, cancelled, failed}}`. Counts are 64-bit integers. `observed_at` is the
database transaction observation clock, not a historical as-of token or a shared
snapshot across requests. Comparing against multiple list pages requires a
quiescent database.

An exact count scans the selected population; a small response does not imply
constant-time work. The normal planner may choose a sequential scan. No schema,
index, trigger, summary table, refresh job or writer-side counter is added.
Direct library and CLI callers must configure connection/statement deadlines;
the read does not alter a shared runtime connection's settings. HTTP uses the
existing admission budget, two-second SQL timeout and five-second read deadline.
[Plan 325 evidence](../../keiro/bench/results/workflow-counts/README.md) records
query costs at up to one million rows and the runtime measurement status.

The dedicated inspection-pool helper disables PostgreSQL parallel query workers
(`max_parallel_workers_per_gather=0`) so admitted count reads do not fan out into
parallel worker groups. This changes no ordinary writer connection. Admission
remains four and SQL/handler deadlines remain two/five seconds. Direct callers
manage their own connection, parallelism and deadline policy.


The measured HTTP envelope is one million balanced-class instance headers with
210 concurrent writer operations/sec: one unfiltered poll/sec, plus a tested
eight-client aligned overload mixture of unfiltered, common, rare and absent
names. All 500 measured successful reads completed without timeout; overload
returned admission refusals and recovered. Five matched capacity pairs and five
polling blocks passed the runtime guards. See the retained evidence for the
hardware, raw ranges and exact limits; larger datasets or other cadences require
their own measurements.
