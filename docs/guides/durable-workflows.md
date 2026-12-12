---
type: Tutorial
title: Durable Workflows
description: Build a durable workflow with persisted progress, retryable effects, and resumable execution.
docId: DOC-17
tags: [keiro, workflows, durability, tutorial]
generated:
  by: human:nadeem
  at: 2026-08-14T17:05:11Z
timestamp: 2026-12-12T04:30:00Z
---

# Durable Workflows

For commands run from this repository, enter `nix develop` first. It supplies
the project compiler, PostgreSQL, and Z3 used by the tests.

This guide walks a **durable workflow** end to end: a named `reserve-inventory`
step, a durable `cooling-off` sleep, a `payment-webhook` awakeable resolved by an
external signal, a `charge` step, and a `ship-order` child workflow — then the
resume worker that drives the whole thing across a simulated process restart. The
source is real and compiles as part of this workspace:
[`../../jitsurei/src/Jitsurei/DurableWorkflow.hs`](../../jitsurei/src/Jitsurei/DurableWorkflow.hs),
driven by the `workflow` subcommand of the demo
([`../../jitsurei/app/Main.hs`](../../jitsurei/app/Main.hs)). Run it with:

```bash
cabal run jitsurei:exe:jitsurei-demo -- workflow
```

## What durable execution is, and when to use it

A *durable workflow* is an ordinary imperative Haskell function whose step
results are recorded — "journaled" — at *named
checkpoints*, so the function can pause (across a crash, a redeployment, or an
idle wait) and resume by re-invoking it from the top while *short-circuiting* the
checkpoints it already completed. "Short-circuit" means: on a re-run, a `step
(StepName "charge") …` whose result is durable returns that recorded result.
An external effect can still happen twice if the process crashes after the
effect succeeds but before its result is journaled.

Reach for a durable workflow when you have **a single long-running function that
drives a multi-step process with in-line waits** — a sleep, an external callback,
or a child job. Contrast it with a process manager
([Process Managers And Timers](process-managers-and-timers.md)): a process manager
reacts to *one event at a time* and emits commands, holding all its memory in its
own event-sourced state between deliveries; a durable workflow is *one long-lived
function* you read top to bottom, with the waits written in line. When the
coordination reads naturally as "do this, then wait, then do that", a workflow is
the clearer tool; when it reads as "whenever X happens, react", a process manager
is.

The four primitives, the journal stream, the resume worker, awakeables, child
workflows, and snapshots follow.

## The four primitives

A workflow is a `do`-block in the `Workflow` effect. Here is the parent
order-fulfillment workflow verbatim from the source module:

```haskell
type PublishPaymentAwakeable es = AwakeableId -> Eff es ()

orderFulfillmentWorkflow ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  PublishPaymentAwakeable es ->
  OrderId ->
  Eff es Text
orderFulfillmentWorkflow publishPaymentAwakeable orderId = do
  _reservation <- step (StepName "reserve-inventory") (reserveInventory orderId)
  sleepNamed (StepName "cooling-off") coolingOffDelay
  (awakeableId, awaitPayment) <- awakeableNamed (StepName "payment-webhook")
  _publication <-
    step
      (StepName "publish-payment-webhook-id")
      (publishPaymentAwakeable awakeableId)
  payment <- awaitPayment
  _charge <- step (StepName "charge") (chargeCard orderId payment)
  childHandle <- spawnChild shipOrderWorkflowName (shipChildId orderId) (shipOrderWorkflow orderId)
  awaitChild childHandle
```

**`step` — a named, journaled, replay-skipping checkpoint.**

```haskell
step :: (Workflow :> es, ToJSON a, FromJSON a) => StepName -> Eff es a -> Eff es a
```

`step (StepName "reserve-inventory") action` runs `action` and then journals its
JSON-encoded result. Once that record commits, replay returns it without running
`action` again. A crash after an external effect succeeds but before the append
commits leaves no record, so the next run invokes `action` again. Step effects
are therefore **at-least-once** across this action-to-journal window; use an
application idempotency key for every external effect. The name (not the source
position) is the journal identity, so reordering or inserting code elsewhere in
the workflow does not corrupt an in-flight instance.

**`sleepNamed` / `sleep` — a durable delay.**

```haskell
sleepNamed :: (Workflow :> es, Store :> es, IOE :> es) => StepName -> NominalDiffTime -> Eff es ()
```

`sleepNamed (StepName "cooling-off") delta` schedules a row in the existing
`keiro.keiro_timers` table and suspends the run. When a timer worker fires the row, it
appends a `sleep:cooling-off` completion to the journal, so the next run continues
past the sleep. The delay survives a process restart with no external scheduler.
`sleep delta` is the ordinal convenience form (`sleep:0`, `sleep:1`, …); prefer
the named form for anything that must survive a code edit mid-flight.

**`awakeableNamed` / `awakeable` + `signalAwakeable` / `cancelAwakeable` — an
external callback.**

```haskell
awakeableNamed  :: (Workflow :> es, Store :> es, IOE :> es, FromJSON a) => StepName -> Eff es (AwakeableId, Eff es a)
signalAwakeable :: (IOE :> es, Store :> es, ToJSON r) => AwakeableId -> r -> Eff es Bool
cancelAwakeable :: (Store :> es) => AwakeableId -> Eff es Bool
```

`awakeableNamed (StepName "payment-webhook")` allocates an opaque, random
`AwakeableId`, journals it under `awkid:payment-webhook`, and returns it with an
`await` action. Publish that returned id to the external callback system before
awaiting; it cannot be recomputed from the workflow name, id, and label. The
workflow blocks on `await` until the external system calls
`signalAwakeable awkId payload`, which records the payload in the journal; the
next run replays past the `await` and decodes it. Publication is itself a
journaled step action, so its callback must upsert or deduplicate on
`AwakeableId` across the same at-least-once crash window.
`cancelAwakeable awkId` abandons a stuck one — a workflow that re-enters a
cancelled awakeable throws `WorkflowAwakeableCancelled`.

**Child workflows — `spawnChild` / `awaitChild` / `cancelChild`.**

```haskell
spawnChild  :: (Workflow :> es, Store :> es) => WorkflowName -> WorkflowId -> Eff (Workflow : es) a -> Eff es (ChildHandle a)
awaitChild  :: (Workflow :> es, Store :> es, IOE :> es, FromJSON a) => ChildHandle a -> Eff es a
cancelChild :: (IOE :> es, Store :> es) => ChildHandle a -> Eff es Bool
```

`spawnChild` records a child handle in the *parent's* journal (so a replay never
re-spawns) and registers the parent↔child link; `awaitChild` blocks the parent
like an awakeable until the child completes and propagates its result;
`cancelChild` cancels it. The child is an ordinary workflow — here a one-step
`ship-order`:

```haskell
shipOrderWorkflow ::
  (Workflow :> es, IOE :> es) =>
  OrderId ->
  Eff es Text
shipOrderWorkflow orderId =
  step (StepName "create-shipment") (createShipment orderId)
```

> **Parent and child must use distinct `WorkflowId`s.** The resume worker's
> unfinished-workflow discovery groups by `workflow_id` alone, so a parent and
> child that share an id would let the child's terminal marker hide the parent's
> incompleteness. The example gives the child a distinct id: `shipChildId`
> builds it with `mkWorkflowId (orderIdText orderId <> "-ship")`, which refuses
> an empty id or one containing `:` or `#`.

## Running a workflow

```haskell
data WorkflowOutcome a = Completed a | Suspended | Cancelled | Failed | ContinuedAsNew
runWorkflow :: (IOE :> es, Store :> es, Error StoreError :> es) => WorkflowName -> WorkflowId -> Eff (Workflow : es) a -> Eff es (WorkflowOutcome a)
```

`runWorkflow name wfId action` runs (or resumes) the workflow and returns
`Completed a` when it finishes, `Suspended` when it parks at an unresolved wait,
`Cancelled` when its journal carries a cancellation marker, or `ContinuedAsNew`
when the run rotated its journal via `continueAsNew` (see *Versioning a running
workflow* below). Running the same `(name, wfId)` again replays the journal and
short-circuits completed steps.

## Journaling and replay

Every workflow instance owns a kiroku stream named `wf:<name>-<id>`
(`workflowStreamName`). Each `step` appends a `StepRecorded` event; the terminal
`WorkflowCompleted` event closes the journal. The suspension primitives journal
their completions and allocations as the *same* `StepRecorded` event under
reserved step-name prefixes — `sleep:`, `awkid:`, `awk:`, `child:` — so the
replay loop stays uniform and the codec never fragments. The journal from the
demo run:

```text
[jitsurei:workflow] order-fulfillment journal (wf:order-fulfillment-workflow-20260603…)
  StreamVersion 1 … StepRecorded {stepName = "reserve-inventory", result = String "RES-workflow-…", …}
  StreamVersion 2 … StepRecorded {stepName = "sleep:cooling-off", result = Null, …}
  StreamVersion 3 … StepRecorded {stepName = "awkid:payment-webhook", result = String "<opaque-uuid>", …}
  StreamVersion 4 … StepRecorded {stepName = "publish-payment-webhook-id", result = Array [], …}
  StreamVersion 5 … StepRecorded {stepName = "awk:<opaque-uuid>", result = Object […paymentRef…amountCents…], …}
  StreamVersion 6 … StepRecorded {stepName = "charge", result = String "CHG-workflow-…", …}
  StreamVersion 7 … StepRecorded {stepName = "child:workflow-…-ship", result = Array [], …}
  StreamVersion 8 … StepRecorded {stepName = "child:workflow-…-ship:result", result = Object (fromList [("ok", String "TRK-…-ship")]), …}
  StreamVersion 9 … WorkflowCompleted {…}
```

The opaque allocation is journaled under `awkid:payment-webhook`, publication
has its own replay-skipping record, and the resolved payload is journaled under
`awk:<opaque-uuid>`. A child contributes two entries: the `child:<id>` spawn
record and the `child:<id>:result` completion the parent awaits.

## Versioning a running workflow: preserve a step, add a step, or patch

Step durability is keyed on the **name**, not the source position. A pure source
refactor must therefore keep the existing `StepName` and a result codec capable
of decoding every retained result. Renaming `charge` to `charge-v2` creates a
new durable action: an in-flight workflow that already recorded `charge` will
not find `charge-v2` and will execute the action again. Use a new name only when
that execution is intentional, its side effect is safe, and the rollout has
explicitly accounted for all in-flight instances. A rename is not a decoder
migration and never repairs an incompatible old result.

When adopting a checked mapped value as a step result, first run the old and new
application-owned codecs over identical retained journal rows in an isolated
database with outbound effects replaced by recorded interpreters. Compare the
decoded result, generation, step/await/child/timer keys, patches, carried seed,
and subsequent continuations. A stored-result decode failure must remain a
failure; it must not be treated as a missing step and re-run. Keep the old result
reader reachable for every retained generation.

The `patch` primitive is the escape hatch for a change that **cross-cuts several
steps**, where an instance already past some of them must take one stable branch
for the rest of its life:

```haskell
patch :: (Workflow :> es) => PatchId -> Eff es Bool
```

`patch (PatchId "fraud-check-v2")` returns `True` for an instance that is fresh at
this point (run the new branch) and `False` for one already in flight when the
patch shipped (keep the old branch); the decision is journaled once under
`patch:<id>` and replayed verbatim forever. For example, wrapping two existing
steps in a fraud check:

```haskell
orderFlow orderId = do
  useFraudCheck <- patch (PatchId "fraud-check-v2")
  if useFraudCheck
    then do
      _ <- step (StepName "reserve-inventory") (reserveInventoryWithHold orderId)
      _ <- step (StepName "fraud-review")      (fraudReview orderId)
      _ <- step (StepName "charge")            (chargeWithHold orderId)
      pure ()
    else do
      _ <- step (StepName "reserve-inventory") (reserveInventory orderId)
      _ <- step (StepName "charge")            (chargeCard orderId)
      pure ()
```

An order already mid-flight (it reserved inventory under the old logic, with no
hold to release) observes `useFraudCheck == False` and finishes on the old path; a
fresh order observes `True`. Reach for `patch` *only* when an in-flight instance
would be left incoherent by the new code, and never reuse a retired `PatchId`.

For a workflow that runs an *unbounded* number of steps (a poller, a per-day
rolling process), `continueAsNew seed` rotates its journal onto a fresh generation
so the per-generation history stays bounded; read the carried state back at the
top of the body with `restoreSeed`. A rotating run returns `ContinuedAsNew`, and
the resume worker drives it forward on its current generation.

## The resume worker

A background **resume worker** finds workflows whose journal lacks a terminal
`WorkflowCompleted` and re-invokes them, short-circuiting already-journaled steps.

```haskell
data WorkflowDef es = forall a. (ToJSON a) => WorkflowDef { runDef :: WorkflowId -> Eff (Workflow : es) a }
type WorkflowRegistry es = Map WorkflowName (WorkflowDef es)
resumeWorkflowsOnce :: (IOE :> es, Store :> es, Error StoreError :> es) => WorkflowResumeOptions -> WorkflowRegistry es -> Eff es ResumeSummary
```

You supply a `WorkflowRegistry` mapping each workflow name to a `WorkflowDef` that
rebuilds the workflow body from its id alone (the worker only knows the journal's
id). The example registers both the parent and the child:

```haskell
jitsureiWorkflowRegistryWith ::
  (Store :> es, IOE :> es) =>
  PublishPaymentAwakeable es ->
  WorkflowRegistry es
jitsureiWorkflowRegistryWith publishPaymentAwakeable =
  Map.fromList
    [ ( orderFulfillmentWorkflowName
      , WorkflowDef
          (\wid ->
             orderFulfillmentWorkflow
               (raise . publishPaymentAwakeable)
               (orderIdFromWf wid))
      )
    , (shipOrderWorkflowName, WorkflowDef (\wid -> shipOrderWorkflow (orderIdFromWf wid)))
    ]
```

The direct run and every resume pass use the same application publisher. The
convenience `jitsureiWorkflowRegistry` installs a visible logging publisher, but
a real application uses `jitsureiWorkflowRegistryWith` to durably upsert the id
into its callback system.

`resumeWorkflowsOnce` runs one discover-and-reinvoke pass and returns a
`ResumeSummary`
(`discovered`/`advanced`/`resumed`/`completed`/`stillSuspended`/`unknownName`/
`failed`/`transientErrors`/`leaseSkipped`/`paced`/`sleepDue`/
`unregisteredNames`);
`runWorkflowResumeWorker` loops it on a poll interval. Discovery is a single
index query over the `keiro.keiro_workflows` instance table, and it is **exact**: an
instance is returned when it is `running`, or `suspended` with a due wake hint,
and never otherwise. It does **not** use a kiroku `wf:` prefix subscription, so
the runtime has no upstream dependency. An unfinished workflow whose name is
absent from the registry is surfaced as `unknownName`, never silently dropped.
`advanced` counts only durable movement: a fresh journal append, a terminal
failure recorded at the crash ceiling, or an external wake observed mid-pass.
Repeat bounded passes while `advanced > 0`. A pass with `advanced == 0` and
`sleepDue > 0` is blocked on the timer worker; run or repair that worker rather
than repeating resume passes.

Mount the registry in `Keiro.Ops.AppHooks` to expose the same one-shot boundary
as an operator command in the candidate application binary:

```console
yourapp ops wf resume-once --limit 100
```

The command previews the exact admitted candidates and runs only with
`--force`. The database-only `wf list`, `wf show`, `wf steps`, and `wf journal`
commands remain available from the standalone `keiro-ops` executable.

By default a pass advances its candidates one at a time. Raise
`maxConcurrentAdvances` to advance several at once when step bodies are slow —
the pass reports the same summary either way, since each candidate contributes
its own counts. Size it against your store's connection pool, and make
`logEvent` thread-safe if you replace the default.

### Lease sizing and lease loss

The resume worker claims each instance for `leaseTtl` and passes those
coordinates to the workflow as a `LeaseHeartbeat`. Before every fresh step
action and unresolved await arm, the runtime renews the lease for another full
TTL. Replay hits do not write or renew.

Set `leaseTtl` longer than the slowest single step action or await arm, including
its normal timeout. It no longer needs to cover the entire multi-step advance,
because each fresh boundary renews it. If another worker owns the row at a
boundary, the runtime throws `WorkflowLeaseLost` before running further side
effects; the resume worker counts that as `leaseSkipped` and consumes no crash
attempt. Direct `runWorkflow` calls use no heartbeat by default.

### Failure, retries, and resurrection

A synchronous exception escaping a workflow body consumes one workflow attempt.
The worker schedules retries with exponential delays of 2, 4, 8, 16, 32, then
64 seconds (capped there). With the default `maxAttempts = 5`, the fifth failure
is terminal, so there are about 30 seconds of scheduled backoff before it, plus
polling time and the duration of each workflow attempt. Store errors are
classified separately as transient and do not consume attempts.

Choose `maxAttempts` for the longest application outage you expect the worker to
ride through, taking both the backoff sum and the workflow's own runtime into
account. Once the ceiling is reached, the runtime appends `WorkflowFailed`, sets
the instance status to `failed`, and excludes it from ordinary resume discovery.
A direct `runWorkflow` then returns `Failed`.

After repairing the underlying problem, an operator previews and returns the
instance to the runnable pool with:

```console
keiro-ops wf resurrect order-fulfillment order-123
keiro-ops wf resurrect order-fulfillment order-123 --force
```

The command wraps the supported API:

```haskell
name <- either (fail . show) pure (mkWorkflowDefinitionName "order-fulfillment")
identifier <- either (fail . show) pure (mkWorkflowId "order-123")
outcome <- resurrectFailedWorkflow name identifier

case outcome of
  WorkflowResurrected -> pure ()
  WorkflowNotFailed   -> putStrLn "instance is not terminally failed"
  WorkflowNotFound    -> putStrLn "instance does not exist"
```

`resurrectFailedWorkflow` is transactional: it resets attempts, error, retry,
and lease state; removes the current generation's derived failure-marker index
row; and revives a failed child link when the instance is a child. It does not
delete journal history. The old `WorkflowFailed` event remains for audit, and
the next resume skips every step whose result is already journaled. Any external
effect whose step result never committed remains eligible to run again. If the
workflow fails again in the same generation, a new failure event is appended. A
failure sentinel already delivered to a parent journal is also
immutable; resurrect the parent separately if its own terminal failure should
be retried.

## Awakeables in depth

The external signaller must target the same opaque id the workflow allocated.
The example publishes the returned value inside a named step before it awaits:

```haskell
(awakeableId, awaitPayment) <- awakeableNamed (StepName "payment-webhook")
_publication <-
  step
    (StepName "publish-payment-webhook-id")
    (publishPaymentAwakeable awakeableId)
payment <- awaitPayment
```

`publishPaymentAwakeable` must upsert or deduplicate on `awakeableId`. If its
external handoff succeeds and the process crashes before the publication step's
journal append, replay calls it again with the same journaled allocation. Once
that publication record is durable, replay skips the callback.

`signalAwakeable` is idempotent and crash-safe: it returns `True` only on the
`pending → completed` transition, but re-appends the stored payload to the journal
whenever the row is `completed`, so a crash between the row update and the journal
append heals on a later signal. A workflow parked on an awakeable that will never
arrive is repaired with `cancelAwakeable`, which flips the owning instance row in
the same transaction so the workflow is re-examined and can observe the
cancellation.

One sharp edge: **`continueAsNew` abandons outstanding awakeable ids.** The
allocated id is journaled under an `awkid:<label>` step, and a rotation opens a
generation whose journal has no such step, so the next run allocates a *fresh*
id under the same label. A signal against the id you handed out before rotating
settles that awakeable's own row and wakes nothing. If a workflow both rotates
and hands ids to the outside world, publish again from the new generation's
allocation path. The new generation allocates and publishes a fresh opaque id;
the publisher still has at-least-once execution and must deduplicate on that new
id. (The child-workflow analogue is deriving a fresh child id from the carried
seed.)

## Writing your own wake source

The three built-in wake sources are ordinary code. Anything that appends a
`StepRecorded` under an awaited step name resolves that `awaitStep` — but
`appendJournalEntry` alone is not enough to be correct, because it resolves the
target generation with one query and commits in another. A `continueAsNew`
landing in between strands your entry on a closed generation, which never
resolves a live one.

The shape that works, and what every built-in does (a sketch — `lookupMyRow`,
`registerMyRow`, `resolvedPayload`, and the row type are yours):

```haskell
-- 1. A durable row keyed by the LOGICAL workflow, not a generation. It outlives
--    rotation and is the authority on pending / resolved / abandoned.
--    (keiro_timers, keiro_awakeables, keiro_workflow_children are the built-ins.)

-- 2. The arm re-checks that row on every resume and re-delivers.
myWakeSource :: (Workflow :> es, Store :> es, IOE :> es) => Text -> Eff es Payload
myWakeSource key = awaitStep (StepName ("mysrc:" <> key)) $ do
  (name, wid) <- currentWorkflow
  lookupMyRow key >>= \case
    -- First arm: register the durable row and schedule the external work.
    Nothing -> registerMyRow key name wid
    -- Repair: the result exists, but a rotation may have stranded its delivery
    -- on a closed generation, so deliver it again onto the current one. The
    -- append is idempotent, so doing this on every resume is free.
    Just row
      | Just payload <- resolvedPayload row -> do
          now <- liftIO getCurrentTime
          appendJournalEntry name wid
            (StepRecorded ("mysrc:" <> key) payload now)
      -- Still pending: the external system has not answered yet.
      | otherwise -> pure ()

-- 3. The external completion path appends under the awaited step name. It may be
--    declined (the workflow went terminal) — settle your own row regardless.
```

The fourth obligation has no code in that sketch because it is easy to miss:
**every lifecycle transition of your durable row must leave the owning
`keiro.keiro_workflows` row discoverable, in the same transaction.** Delivering through
`appendJournalEntry` gets this for free. A transition that appends *nothing* —
abandoning a pending wake — must write the instance row itself. Skip it and the
workflow is never re-examined; under exact discovery that is a permanent strand,
not a delayed one.

The governing records are
[ADR 5](../adr/0005-workflow-awaits-fall-back-to-the-step-index-on-replay-misses.md)
(the step index is the authoritative replay-visibility fallback),
[ADR 6](../adr/0006-workflow-wake-source-rows-govern-exposure-and-terminal-races.md)
(wake-source rows govern exposure and terminal races), and
[ADR 23](../adr/0023-workflow-discovery-is-exact-and-the-instance-row-is-the-complete-wake-ledger.md)
(discovery is exact and the instance row is the complete wake ledger).

## What suspension costs

A workflow parked on an awakeable, a child, or a future-dated sleep costs the
resume worker nothing until something happens to it. Idle cost does not scale
with the number of parked workflows: a thousand pending approvals are a thousand
rows, not a thousand replays per poll tick.

Three things still cost passes, and are worth configuring for:

- **Due sleeps waiting on a timer worker.** A single-claim worker
  (`runWorkflowTimerWorker`) drains one timer per invocation, so a backlog of `K`
  due sleeps takes `K` ticks to clear. Use `drainWorkflowSleepTimers` with a
  batch limit when many sleeps come due together.
- **Crash retries**, paced by the backoff ladder on the instance row.
- **Journal replay on every re-invocation.** `defaultWorkflowRunOptions` sets
  `snapshotPolicy = Never`, which means a resume replays the journal from the
  start. For workflows with long journals or many suspend/resume cycles, set
  `Every n` (or `OnTerminal`) — this is the single most effective knob for
  suspend-heavy workloads, and it is off by default.

## Child workflows

The parent records the child as a journal step at spawn, so a parent replay never
re-spawns it; `awaitChild` parks the parent like an awakeable until the child's
`child:<id>:result` entry is journaled. The relationship survives a crash because
both the spawn record and the parent↔child link row are durable. When the resume
worker drives a workflow that is some parent's child, it propagates the child's
result to the parent on completion, which wakes the awaiting parent on the next
pass.

## Snapshots

For long journals, enable snapshots so a resume does not replay every step:

```haskell
data WorkflowRunOptions = WorkflowRunOptions
  { snapshotPolicy :: SnapshotPolicy WorkflowState
  , pageSize        :: Int32
  , metrics         :: Maybe KeiroMetrics
  , tracer          :: Maybe Tracer
  , activePatches   :: Set PatchId
  , leaseHeartbeat  :: Maybe LeaseHeartbeat
  }
runWorkflowWith :: (IOE :> es, Store :> es, Error StoreError :> es) => WorkflowRunOptions -> WorkflowName -> WorkflowId -> Eff (Workflow : es) a -> Eff es (WorkflowOutcome a)
```

Set the policy with the generic-lens label (a bare record update is ambiguous —
`WorkflowRunOptions.snapshotPolicy` shares a name with keiki's `EventStream`
field):

```haskell
defaultWorkflowRunOptions & #snapshotPolicy .~ Every 2
```

The accumulated step-result map is snapshotted via `workflowStateCodec`, whose
shape hash is the fixed sentinel `"keiro.workflow.stepmap.v1"` — per-step
result-type evolution stays each step's own `ToJSON`/`FromJSON` concern.
Snapshots are safe to combine with awakeables, child workflows, and sleeps: if
a snapshot shadows a wake completion journaled concurrently with its run, an
await miss falls back to the transactionally maintained workflow-step index
before arming or suspending.

## Observability

When you thread a `KeiroMetrics`/`Tracer` through `WorkflowRunOptions`
(`opts & #metrics .~ Just m`), the runtime records six instruments under the
`keiro.workflow.*` namespace — `steps.executed`, `steps.replayed`, `resumed`,
`active`, `journal.length`, `awakeables.pending` — and opens a `workflow <name>`
span. The resume worker reads its handle from `WorkflowResumeOptions.runOptions`,
so a resumed run instruments itself. See [Operations](../user/operations.md).

## Operational notes

- Run `resumeWorkflowsOnce` on a polling loop in production (the same
  claim-process-commit-poll shape as the timer and outbox workers) so suspended
  workflows resume after their waits resolve and after process restarts. Use
  the embedded `yourapp ops wf resume-once --limit N` for a bounded manual pass.
  Repeat bounded passes only while `advanced > 0`. If a stopped pass reports
  `sleep_due > 0`, the timer worker is behind, down, or its sleep timer was
  cancelled; run or repair the timer worker (for example, with embedded
  `yourapp ops timer drain-once --limit N`) instead of issuing more resume passes.
- Set `leaseTtl` above the longest individual step or await-arm timeout. A live
  worker renews at fresh boundaries; expiry remains the dead-worker takeover
  delay.
- Inspect or repair a stuck awakeable with `keiro-ops wf awakeable show UUID`
  and `keiro-ops wf awakeable cancel UUID`; these wrap `lookupAwakeable` and
  `cancelAwakeable`. Repair a parent stuck on a never-finishing child by driving
  or cancelling the child.
- Enable a `snapshotPolicy` for workflows with long journals.
- Drain due sleeps in batches rather than one timer per tick when many sleeps
  can come due together. The application-embedded
  `yourapp ops timer drain-once --limit N` command invokes the mounted fire
  action through `drainDueTimersWith`.
- If you write your own loop rather than using `runWorkflowResumeWorker` or
  `runWorkflowGcWorkerWith`, isolate failures **per pass and per item**, and
  report partial progress honestly. Every keiro worker loop does: a transient
  database error must lose one tick, not end the worker, and one bad instance
  must not take its whole batch. A summary that restates "how many I looked at"
  as "how many I finished" turns a stalled worker into a silent one. The
  contract is
  [ADR 25](../adr/0025-worker-loops-isolate-failures-per-pass-and-per-item-and-report-partial-progress.md).

See [Operations](../user/operations.md) for the consolidated operational
checklist and [Durable Workflows (user reference)](../user/durable-workflows.md)
for the API surface.

## Running it

```bash
cabal run jitsurei:exe:jitsurei-demo -- workflow
cabal run jitsurei:exe:jitsurei-demo -- ops --help
```

The demo runs the workflow to its first suspension, fires the cooling-off sleep
timer, resumes past it, signals the payment-webhook awakeable, drives the resume
worker until the parent and its child both complete, dumps both journals, and
re-opens the store to prove the completed parent journal survived restart. Its
essential proof is:

```text
published payment-webhook awakeable id: <opaque-uuid>
signalAwakeable payment-webhook -> True
final outcome: Completed "TRK-…-ship"
durability proven: completed workflow journal survived restart
```

The command exits non-zero on missing publication, a `False` signal, exhausted
timer or resume bounds, an unexpected outcome, a missing parent/child
`WorkflowCompleted`, or remaining parent/child work after restart. The full
source is
[`../../jitsurei/src/Jitsurei/DurableWorkflow.hs`](../../jitsurei/src/Jitsurei/DurableWorkflow.hs).
