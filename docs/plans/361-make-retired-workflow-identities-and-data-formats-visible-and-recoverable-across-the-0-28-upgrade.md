---
id: 361
slug: make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade
title: "Make retired workflow identities and data formats visible and recoverable across the 0.28 upgrade"
kind: exec-plan
created_at: 2026-12-10T00:27:36Z
intention: "intention_01m9enj4v5e5z8ek8vm51j02wy"
master_plan: "docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-10T00:27:36Z
---

# Make retired workflow identities and data formats visible and recoverable across the 0.28 upgrade

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Keiro 0.27.0.0 let an application name a durable workflow with any text. Keiro 0.28.0.0
checks stored names and ids on every read, and a stored row that fails the check is skipped
by the resume worker with one log line per pass, is never garbage-collected, makes the timer
worker throw, and cannot be shown or cancelled with `keiro-ops`. Three older data formats
that 0.28.0.0 no longer reads fail just as quietly. Nothing tells an operator to look before
upgrading.

After this plan an operator on 0.27.0.0 or 0.28.0.0 runs one read-only command and sees
what the new release will not run:

```bash
keiro-ops --database-url "$DATABASE_URL" --json preflight stored-data
```

It prints a count and sample keys for each category (workflow rows whose identity cannot be
replayed safely, sleep timers without a generation, child results without an envelope,
awakeables no journal records, unmanaged read-model registrations) and exits 3 when any
blocking count is non-zero. A row that reaches 0.28.0.0 anyway is no longer retried for
ever: a workflow is parked once with a reason an operator can read in `keiro-ops wf show`
and can end with `keiro-ops wf cancel`, a timer is dead-lettered with its real reason, and
the rest of the batch proceeds. Stored rows that fail today's constructor check but derive
their identities unambiguously keep running exactly as they did on 0.27.0.0.


## Progress

- [ ] M1. Stored workflow identities are classified instead of refused: unambiguous rows run
  and are collected, ambiguous rows are parked once with a reason, and the wake paths settle
  their own rows instead of throwing (`keiro/test/RetiredStoredDataSpec.hs` identity cases
  pass).
- [ ] M2. A timer whose fire action fails is recorded and does not stop the batch; a
  retired or parked sleep timer is dead-lettered with its reason and a terminal owner is
  checked first (timer cases in the same spec pass).
- [ ] M3. `keiro-ops preflight stored-data` reports every category on a 0.27 or 0.28
  schema, and `keiro-ops wf show|cancel` work for any stored identity
  (`keiro-ops:keiro-ops-test` passes).
- [ ] M4. `Keiro.Workflow.Recording` decides patches as the runtime does, the `awaitChild`
  Haddock is true, `deterministicRouterCommandId` has a frozen literal, and the positional
  manager form is no longer named "legacy" in the API.
- [ ] M5. ADR-69, user documentation and changelogs are written and
  `nix develop -c just verify` passes.


## Surprises & Discoveries

Found while drafting, by reading the code at commit `43edc0f6`. Each differs from REV-21
or from this plan's brief and shapes the design.

- A stored id containing `:` or ending in `#<digits>` is not merely "rejected by the new
  constructor": its derived identities collide with another instance's. REV-21 F17 treats
  the refusal as the only problem. `sleepTimerId` in `keiro/src/Keiro/Workflow/Sleep.hs`
  joins `name:id:step` for generation 0 and `name:id:gen:step` afterwards, so id `b:1` at
  generation 0 and id `b` at generation 1 produce the same timer id.
  `deterministicJournalId` in `keiro/src/Keiro/Workflow/Journal.hs` joins
  `name:id:gen:key` the same way. `childSpawnStepName` and `childResultStepName` in
  `keiro/src/Keiro/Workflow/Child.hs` are `child:<id>` and `child:<id>:result`, so child
  `x:result` spawns under the step that carries child `x`'s result.
  `workflowGenerationStreamName` in `keiro/src/Keiro/Workflow/Types.hs` appends `#<gen>`,
  so id `x#2` at generation 0 and id `x` at generation 2 share the stream `wf:n-x#2`, and
  garbage-collecting one hard-deletes the other's journal. These collisions existed on
  0.27.0.0. They are why this plan parks those shapes instead of trusting them.

- No code splits a stream name back into coordinates. The only reader of the `wf:` prefix
  is `workflowExpected` in `keiro-ops/src/Keiro/Ops/Snapshot.hs`, a prefix test. The step
  lock key (`workflowStepLockKey`, joined with `/`) is hashed for an advisory lock, where
  a collision only serializes two writers.

- REV-21 says a name is accepted "only if one of two validators does". True, and it
  matters which shapes fail both: a name with `:`, or a name with `-` or `#` together with
  whitespace or a control character. No 0.28 application can construct such a name, so no
  registry can hold it. This plan reports it as an unregistered name, not as parked.

- The runtime's patch-set key is `__workflow_patches__` (`patchSetStepName`), not
  `__patches__` as REV-21 F20 and the brief write it.

- `workflowSleepFireActionTraced` returns `Nothing` both for "not a sleep" and for "a
  sleep whose owner is terminal, timer cancelled", and its Haddock says a mixed worker
  then hands the row to the process-manager fallback. So a cancelled sleep row is passed
  to the application's fire action today. M2 stops that.

- The string `legacy-positional-v1` is stored in event metadata (the `keiro.pm` frame,
  `keiro/src/Keiro/ProcessManager/Provenance.hs`) and served in inspection JSON as
  `family`. Only the Haskell names can change.

- The preflight cannot detect a retired dispatch dedupe id: it is a one-way UUID with no
  marker. ADR-49 already says no universal detector is claimed. The command prints that
  category as not detectable.


## Decision Log

- Decision: separate "construct a new identity" (strict, unchanged) from "read a stored
  identity" (trusted unless its derivations are ambiguous). A stored pair is *parked*
  exactly when the name or id is empty, the name or id contains `:`, or the id ends in `#`
  followed by ASCII digits. Every other stored pair is read without validation.
  Rationale: a coordinate already in `keiro_workflows` was accepted by an earlier release
  and its stream name, journal ids and timer ids were derived from that exact text, so
  re-deriving from the same text is replay-exact. That argument fails only where two
  different coordinates derive the same identity, which is the three shapes above (see
  Surprises). The owner may overturn this towards trusting ids with `:` too; the cost is
  keeping a collision that needs a sibling id which is a `:`-prefix of the stored one.
  Date: 2026-12-10

- Decision: garbage collection skips only ids ending in `#<digits>`, in SQL, and deletes
  every other terminal row by its exact stored text.
  Rationale: deletion uses row keys and the stream name. Only the `#<digits>` shape makes
  the stream name ambiguous. A deployment that used ids such as `tenant:42` has many
  terminal rows of that shape and must be able to collect them.
  Date: 2026-12-10

- Decision: record parking in existing columns (`status = 'suspended'`, `wake_after =
  NULL`, `last_error = 'parked: <reason>'`) and add no migration.
  Rationale: the reason is a pure function of the key, so a marker column could only go
  stale; a suspended row with no due wake hint is already never discovered; and the
  preflight must run unchanged on a 0.27 schema. Rejected: a `parked_reason` column
  (migration 0035, expected-schema and lock regeneration for a value the key implies).
  Date: 2026-12-10

- Decision: a parked workflow is cancelled in its derived tables only (instance row, step
  index marker, sleep timers, awakeables, child link); no event is appended to its stream.
  Rationale: the stream name or the event id is the ambiguous part. The instance row is
  what discovery and garbage collection read.
  Date: 2026-12-10

- Decision: a wake aimed at a parked workflow settles its own row and parks the owner; it
  is reported as a new `JournalRefusedParked` outcome, handled like
  `JournalRefusedTerminal` at every site.
  Rationale: every wake site already has a correct arm for "the target will not accept
  this". A magic marker inside `JournalRefusedTerminal` would loop `cancelTopLevel`.
  Date: 2026-12-10

- Decision: a synchronous exception from a timer fire action no longer leaves
  `runTimerWorkerWith` or `drainDueTimersWith`; it is written to `last_error`, counted in
  `keiro.timer.fire.errors`, and the drain continues. Owner may overturn (re-throw after
  the batch).
  Rationale: one bad row must not starve the due timers behind it (F18).
  Date: 2026-12-10

- Decision: parked workflows are counted when parked (`ResumeSummary.parked`, counter
  `keiro.workflow.parked`), not sampled by a gauge.
  Rationale: a gauge needs a statement on every resume pass; the preflight gives the
  standing list on demand.
  Date: 2026-12-10

- Decision: rename `ReadLegacyProvenance` to `ReadPositionalProvenance` and
  `legacyProvenanceFamily` to `positionalProvenanceFamily`; keep the stored string.
  Rationale: ADR-49 says hand-written positional managers remain supported.
  Date: 2026-12-10

- Decision: `Keiro.Workflow.Schema`, `Keiro.Workflow.Instance`,
  `Keiro.Workflow.Awakeable.Schema`, `Keiro.Workflow.Child.Schema` and
  `Keiro.Timer.Schema` stay exposed with `Text` coordinates for 0.28.0.0, with a module
  header stating that they are the storage layer and bypass identity validation. Owner may
  overturn before 1.0 by moving the writers to an internal library.
  Rationale: `keiro-ops` and the test suites import them, `Keiro.Timer.Schema` carries
  process-manager names that are legitimately free text, and after M1 a row written
  through them is parked visibly instead of stranded.
  Date: 2026-12-10

- Decision: the retired readers are not restored and no adoption path is added for
  unmanaged read models.
  Rationale: ADR-49 removed them on purpose; this plan adds detection.
  Date: 2026-12-10


## Outcomes & Retrospective

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original purpose. Before marking the plan complete,
distill durable project context from the Decision Log, Surprises & Discoveries, and
this section into docs/adr/. Keep task-local execution details here.

(To be filled during and after implementation.)


## Context and Orientation

This is child plan EP-5 of
`docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`.
It addresses findings F16 to F21 of the review record
`docs/reviews/keiro-0-22-to-0-28-candidate-review.md` (REV-21). It has no dependency on
another child plan. It owns the stored-data preflight: the SQL below and the `keiro-ops`
command. `docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md`
documents the preflight in the upgrade edge and must quote these queries, not restate
them. `docs/plans/362-close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock.md`
also edits `keiro-ops`; it adds no command, so the only shared file is
`keiro-ops/src/Keiro/Ops.hs`.

Terms used below.

A *durable workflow* is a Haskell computation whose steps are recorded so it can stop and
continue after a crash. Its *identity* is a pair of texts, a `WorkflowName` and a
`WorkflowId`. Its record, the *journal*, is an event stream named `wf:<name>-<id>`. A
workflow may *rotate* onto a new *generation* (`continueAsNew`); generation `g > 0` uses
the stream `wf:<name>-<id>#<g>`. The table `keiro.keiro_workflows` holds one *instance
row* per identity (status `running`, `suspended`, `completed`, `cancelled` or `failed`),
and `keiro.keiro_workflow_steps` holds one row per recorded step (the *step index*).

The *resume worker* (`resumeWorkflowsOnceUpTo` in `keiro/src/Keiro/Workflow/Resume.hs`)
asks `findUnfinishedWorkflowIds` (`keiro/src/Keiro/Workflow/Schema.hs`) for instances that
are `running`, or `suspended` with a due `wake_after`, ordered by name and id, and re-runs
each from an application-supplied *registry* (a map from `WorkflowName` to code). It
returns a `ResumeSummary`. *Garbage collection* (`gcWorkflowsOnce` in
`keiro/src/Keiro/Workflow/Gc.hs`) deletes terminal instances older than a retention,
selecting them with `ORDER BY completed_at LIMIT n`.

A *wake source* is something that lets a suspended workflow continue by appending a step
to its journal: a *sleep timer* (a row in `keiro.keiro_timers` fired by the timer worker,
`keiro/src/Keiro/Timer.hs` and `keiro/src/Keiro/Workflow/Sleep.hs`), an *awakeable* (a
promise with a UUID that an outside party signals, `keiro/src/Keiro/Workflow/Awakeable.hs`,
table `keiro.keiro_awakeables`; the UUID is recorded under a step named `awkid:<label>`),
or a *child workflow* finishing (`keiro/src/Keiro/Workflow/Child.hs` and
`Child/Cancel.hs`, table `keiro.keiro_workflow_children`; the parent awaits the step
`child:<childId>:result`, whose value is an *envelope* `{"ok": …}`, `{"cancelled": true}`
or `{"failed": "…"}`). A timer can be *dead-lettered*: moved to the terminal status `dead`
with a `last_error` (`deadLetterTimer` in `keiro/src/Keiro/Timer/Schema.hs`).

A *patch* is a named switch for changing a running workflow's code. A generation records
the set of active patch ids once, under the step `__workflow_patches__`, when its journal
is fresh; each later `patch` call answers from that recorded set
(`keiro/src/Keiro/Workflow.hs`, `recordPatchSetIfFresh` and the `Patch` arm).

`keiro-ops` is the operator command line (`keiro-ops/src/Keiro/Ops.hs`). Each area has a
module with a parser, a `runCommand` and an `isMutation` classifier; the top-level
`isMutation` is what `keiro-ops-http` uses to serve a command by GET (read) or by a
confirmed POST (mutation). The HTTP routes are derived from the same parser
(`keiro-ops-http/src/Keiro/Ops/Http/Route.hs`), so a new command is served without a route
table. `runInvocation` warns about schema drift and refuses only mutations, so a 0.28
binary can run a read against a 0.27 schema.

What the code does today, verified at `43edc0f6`. `keiro/src/Keiro/Workflow/Identity.hs`
(not exposed by `keiro/keiro.cabal`) defines the newtypes and `mkWorkflowIdentity`, which
rejects an id containing `:` or `#` and a name that fails both `mkWorkflowName` and
`mkWorkflowDefinitionName`. At tag `keiro-0.27.0.0` the raw constructors were exported
from `Keiro.Workflow.Types` and only deprecated. Every reader of stored coordinates calls
`mkWorkflowIdentity`: the resume worker logs `ResumeRetiredIdentity` and returns an empty
summary, so the row stays `running` and is rediscovered every pass; `deleteWorkflow` in
`Gc.hs` returns `False`, so the oldest such rows fill every batch; the sleep fire action
throws; `decodeWorkflowIdentity` in `Journal.hs` throws at seven call sites in
`Awakeable.hs`, `Child.hs`, `Child/Cancel.hs` and `Resume.hs`; `cancelAwakeable` returns
`False`; and `validateWorkflowRef` in `keiro-ops/src/Keiro/Ops/Workflow.hs` refuses the
reference with `invalid_workflow_identity` before any store access. In `Timer.hs`,
`claimAndFireOne` runs the fire action with no handler, so an exception leaves the row
`firing`, ends `drainDueTimersWith`, and recurs after `requeueStuckAfter` (300 seconds by
default, with no attempt ceiling). `parseSleepPayload` fails for a payload without `gen`
before the terminal-owner check runs.

Relevant ADRs. `docs/adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md`
ends support for retired data contracts at 0.28.0.0, forbids keeping their readers, asks
for "actionable guidance" on recognizable unsupported formats, says no universal detector
is claimed, and notes that replay may keep stored raw text that a new-admission
constructor rejects. `docs/adr/0024-deterministic-ids-hash-utf-8-seed-bytes-and-are-frozen-replay-identity.md`
freezes the identity derivations this plan must not change.
`docs/adr/0055-legacy-reaction-provenance-is-bounded-explicit-opt-in-metadata.md` fixes
the `legacy-positional-v1` frame. `docs/adr/0053-the-http-operational-surface-is-a-transport-over-the-ops-command-tree.md`
is why the new command needs only a classifier. `docs/adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md`
governs the benchmark guard named below. No cross-repository ADR applies. This plan adds
ADR-69.


## Plan of Work

### M1. Classify stored identities

In `keiro/src/Keiro/Workflow/Identity.hs` add a pure classifier and an unchecked reader.

```haskell
data StoredIdentityProblem
  = StoredNameEmpty
  | StoredIdEmpty
  | StoredNameContainsColon
  | StoredIdContainsColon
  | StoredIdGenerationSuffix
  deriving stock (Eq, Show)

-- | 'Nothing' when every identity derived from the pair is unambiguous.
storedIdentityProblem :: Text -> Text -> Maybe StoredIdentityProblem

-- | Text stored as 'last_error' and shown to operators; begins with "parked: ".
renderStoredIdentityProblem :: StoredIdentityProblem -> Text

-- | Row decoders only. Never validates; 'Left' means parked.
readStoredWorkflowIdentity :: Text -> Text -> Either StoredIdentityProblem (WorkflowName, WorkflowId)

-- | Exact-key reads and deletes only; derives nothing new.
storedWorkflowCoordinates :: Text -> Text -> (WorkflowName, WorkflowId)
```

The generation-suffix test is "the id ends in `#` followed by one or more of the
characters `0` to `9`", written with an explicit range so it equals the SQL
`workflow_id ~ '#[0-9]+$'`. Export the first three from `Keiro.Workflow.Types` (they
construct nothing); keep the last two package-private. Correct the Haddock of
`mkWorkflowIdentity`: it checks new coordinates and is no longer used on rows.

Replace every `mkWorkflowIdentity` and `decodeWorkflowIdentity` use on stored text:

- `Resume.hs`, `advance`: on `Left problem`, run a new `parkInstanceTx` (in
  `keiro/src/Keiro/Workflow/Instance.hs`: `UPDATE … SET status = 'suspended', wake_after
  = NULL, last_error = $3, leased_by = NULL, lease_expires_at = NULL, updated_at = now()
  WHERE workflow_id = $1 AND workflow_name = $2 AND status IN ('running','suspended')`),
  log `ResumeWorkflowParked name id reason` (renames the unreleased
  `ResumeRetiredIdentity`), call a new `recordWorkflowParked` (counter
  `keiro.workflow.parked`, unit `{workflow}`, in `keiro/src/Keiro/Telemetry.hs`) and
  return a summary with the new field `parked = 1`. Add `parked` to `ResumeSummary`,
  `emptyResumeSummary` and the `Semigroup` instance. On `Right`, proceed as today; a name
  no registry holds is the existing `unknownName` arm.
- `Gc.hs`: `deleteWorkflow` uses `storedWorkflowCoordinates`, and `eligibleWorkflowsStmt`
  gains `AND w.workflow_id !~ '#[0-9]+$'`.
- `Journal.hs`: replace `decodeWorkflowIdentity` with a pure
  `resolveStoredIdentity = readStoredWorkflowIdentity` and add the constructor
  `JournalRefusedParked !Text` to `JournalAppendOutcome`. At each of the seven call sites,
  a parked target means: perform the site's own row transition, run `parkInstanceTx` for
  the target in the same transaction, append nothing, and report `JournalRefusedParked`.
  Concretely: `signalAwakeableFromTraced` completes the awakeable row and returns whether
  it transitioned; `cancelAwakeable` cancels the row; `awaitChild`'s arm and
  `childCompletionHookWithMetadata` store the child result without a parent append;
  `ensureChildCancelled` skips the append for whichever side is parked and still marks the
  child row; `appendFailedChildAndWakeParent` in `Resume.hs` records the child failure
  without the parent sentinel. Add a `JournalRefusedParked` arm beside every
  `JournalRefusedTerminal` arm, including `cancelTopLevel`.

Tests: new module `keiro/test/RetiredStoredDataSpec.hs`, added to `other-modules` of
`test-suite keiro-test` in `keiro/keiro.cabal` and called from `keiro/test/Main.hs` as
`RetiredStoredDataSpec.spec fixture`, the way `WorkflowContinuationSpec` is. Its top
`describe` is named "retired stored data" so the command in Concrete Steps selects it.
Seed rows
with raw `INSERT` statements, because the point is rows the 0.28 API cannot write. Cases:
a table for `storedIdentityProblem` (not parked: `("orders","42")`,
`("order-fulfillment v2","x")`, `("orders","inv#A12")`, `("orders","x#0a")`; parked:
`("orders","tenant:42")`, `("or:ders","1")`, `("orders","x#2")`, `("orders","")`,
`("","x")`) plus the property that nothing `mkWorkflowIdentity` accepts is parked; the
same table inserted and selected back through the preflight predicate, asserting SQL and
Haskell agree; a resume pass with limit 1 over a parked `running` row that sorts before a
valid one (first pass: `parked == 1`, status `suspended`, `last_error` begins `parked:`,
one log event; second pass completes the valid row; third pass discovers nothing); a
`running` row `("orders","inv#A12")` that completes on `wf:orders-inv#A12`; a row whose
name is `order-fulfillment v2` counted in `unknownName`; a collection pass with batch 2
over old terminal rows `tenant:42` and `x#2`, a sibling `("orders","x")` whose generation
2 stream holds an event, and two newer valid rows (assert `tenant:42` and its steps,
awakeables and stream are gone, `x#2` is not scanned, the sibling's event survives, a
valid row is collected); a signal and a cancel on awakeables owned by `tenant:42` (row
settled, no step row, no stream, owner parked, no exception); a child completing under a
parked parent; and cancelling a parked child of a valid parent (parent receives the
cancelled envelope).

### M2. Timers record failure and continue

In `Sleep.hs`, give the fire action an internal result `NotASleep | SleepSettled (Maybe
EventId)` and reorder it: test the `kind` field; resolve the owner with
`storedWorkflowCoordinates` and, if its instance is terminal, cancel the timer; only then
decode `step` and `gen`. A decode failure calls `deadLetterTimer` with the parser's
message; a parked owner calls it with `renderStoredIdentityProblem`. Both are settled.
`workflowSleepOrPmFire` delegates to the process-manager fallback only for `NotASleep`.
The exported `workflowSleepFireAction` and `workflowSleepFireActionTraced` keep their
types (settled without an event is `Nothing`); correct their Haddock. `parseSleepPayload`
keeps its signature.

In `Timer.hs`, wrap `fire timer` in `claimAndFireOne` with `catchSync` from
`Effectful.Exception` (the handler `Gc.hs` already uses; it lets asynchronous exceptions
through). On an exception, run a new
`recordTimerFireErrorStmt` in `Timer/Schema.hs` (`UPDATE keiro.keiro_timers SET
last_error = $2, updated_at = now() WHERE timer_id = $1 AND status = 'firing'`), call a
new `recordTimerFireErrors` (counter `keiro.timer.fire.errors`, unit `{error}`), and
return the claimed row so the drain continues. The row stays `firing` and is requeued as
before; a configured `maxAttempts` still dead-letters it.

Tests, same spec: a drain over a gen-less sleep for a running workflow followed by a
valid sleep (first is `dead` with "missing gen" in `last_error`, second fires, drain
returns 2); a gen-less sleep for a completed workflow (`cancelled`, not `dead`); a sleep
owned by `tenant:42` (`dead`, reason begins `parked:`, fallback not called, checked with
an `IORef`); a throwing fallback action followed by a good timer (first row `firing` with
`last_error` set, second fired).

### M3. Preflight and operator access

Add the exposed module `keiro/src/Keiro/StoredDataPreflight.hs` with
`runStoredDataPreflight :: (Store :> es) => Int -> Eff es StoredDataReport`, where the
argument caps the sample rows per category (clamp to 1..500) and the report holds, per
category, a total and the samples. It uses only columns present at migration 0033, the
last one in 0.27.0.0. The statements, each followed by a matching `count(*)`:

```sql
-- 1. Workflow identities 0.28 parks. One-off sequential scan of keiro_workflows;
--    no index can serve a text-shape test. Report active and terminal counts apart.
SELECT workflow_name, workflow_id, status, last_error
FROM keiro.keiro_workflows
WHERE workflow_name = '' OR workflow_id = ''
   OR strpos(workflow_name, ':') > 0 OR strpos(workflow_id, ':') > 0
   OR workflow_id ~ '#[0-9]+$'
ORDER BY workflow_name, workflow_id LIMIT $1;

-- 1b. Names of active instances. keiro_workflows_active_idx finds the rows; the
--     command reports each name that neither mkWorkflowName nor
--     mkWorkflowDefinitionName accepts (checked in Haskell: the rule is Unicode-aware).
SELECT DISTINCT workflow_name FROM keiro.keiro_workflows
WHERE status IN ('running', 'suspended');

-- 2. Pending sleep timers without a generation. keiro_timers_due_idx (partial on
--    scheduled and firing) supplies the rows in fire_at order; payload is filtered.
SELECT timer_id, process_manager_name, correlation_id, fire_at, status
FROM keiro.keiro_timers
WHERE status IN ('scheduled', 'firing')
  AND payload->>'kind' = 'keiro.workflow.sleep' AND NOT (payload ? 'gen')
ORDER BY fire_at, timer_id LIMIT $1;

-- 3. Child results without an envelope that an active parent will replay.
--    keiro_workflows_active_idx, then the step primary key
--    (workflow_id, workflow_name, generation, step_name).
SELECT s.workflow_name, s.workflow_id, s.generation, s.step_name
FROM keiro.keiro_workflows w
JOIN keiro.keiro_workflow_steps s
  ON s.workflow_id = w.workflow_id AND s.workflow_name = w.workflow_name
 AND s.generation = w.generation
WHERE w.status IN ('running', 'suspended')
  AND s.step_name LIKE 'child:%:result'
  AND NOT (jsonb_typeof(s.result) = 'object'
           AND (s.result ? 'ok' OR s.result->'cancelled' = 'true'::jsonb
                OR jsonb_typeof(s.result->'failed') = 'string'))
ORDER BY s.workflow_name, s.workflow_id, s.step_name LIMIT $1;

-- 4. Pending awakeables whose id no awkid: step of the owner records, so 0.28
--    allocates a new id and never observes a signal to this one.
--    keiro_awakeables_pending_idx, then the step primary key prefix per owner.
SELECT a.awakeable_id, a.owner_workflow_name, a.owner_workflow_id, a.created_at
FROM keiro.keiro_awakeables a
WHERE a.status = 'pending'
  AND NOT EXISTS (
    SELECT 1 FROM keiro.keiro_workflow_steps s
    WHERE s.workflow_id = a.owner_workflow_id AND s.workflow_name = a.owner_workflow_name
      AND s.step_name LIKE 'awkid:%' AND s.result = to_jsonb(a.awakeable_id::text))
ORDER BY a.created_at, a.awakeable_id LIMIT $1;

-- 5. Unmanaged read-model registrations (group id written by migration 0022).
--    Scan of keiro_read_models, one row per read model.
SELECT name, version, status, rebuild_group_id
FROM keiro.keiro_read_models
WHERE rebuild_group_id LIKE '$legacy-read-model:%' ORDER BY name LIMIT $1;
```

Query 4 is narrower than the brief's "generation-zero awakeable whose owner lacks an
`awkid:` step": it matches the awakeable id against the recorded value, so an id recorded
in an earlier generation is not reported and one that was never recorded is. Query 3
cannot see a raw result that is itself an object with an `ok` key; the report says so,
and lists retired dispatch dedupe ids as not detectable.

Add `keiro-ops/src/Keiro/Ops/Preflight.hs` (`Command = StoredData { limit }`,
`commandParser`, `isMutation = const False`, `runCommand`), a `Preflight` constructor in
`Keiro.Ops.Command`, the subcommand `preflight` with child `stored-data` and option
`--limit N` (default 20), and the corresponding arms in `isMutation`, `validateCommand`
and `runCommand`. The result has one row per category (`category`, `count`, `blocking`,
`sample`) and a JSON object with the same data; when any blocking count is non-zero it is
returned as `SucceededWithExit result (ExitFailure 3)`. Blocking: active parked
identities, unconstructible active names, categories 2 to 5. Terminal parked rows are
informational (those ending in `#<digits>` are never collected).

Operator input. In `keiro/src/Keiro/Workflow/Instance.hs` add
`lookupStoredWorkflow :: (Store :> es) => Text -> Text -> Eff es (Maybe StoredWorkflow)`
(the instance row, its coordinates, and `Maybe StoredIdentityProblem`): the only public
way to obtain coordinates that fail validation is to show the row exists. Add
`cancelParkedWorkflow`, one transaction that sets the instance `cancelled` with
`completed_at` and `last_error`, records a `__workflow_cancelled__` step-index row,
cancels its pending sleep timers and awakeables, marks its child link cancelled and, when
the parent is not parked, appends the parent's cancelled envelope. In
`keiro-ops/src/Keiro/Ops/Workflow.hs`, `validateWorkflowRef` stops refusing on identity;
`withWorkflowRef` uses `mkWorkflowIdentity` when it succeeds (no added statement) and
`lookupStoredWorkflow` otherwise, answering "was not found" when there is no row.
`Keiro.Ops.WorkflowHeaderCache` goes through the same resolver. `wf show` prints the
parked reason; `wf cancel` on a parked identity previews and then calls
`cancelParkedWorkflow`; `wf resurrect` on one fails with `parked_workflow_identity`; `wf
journal` fails with the same code only for an id ending in `#<digits>`. Add `parked` to
`resumeSummaryResult`.

Rewrite the refusal text in `reconcileQueryRegistration`
(`keiro/src/Keiro/ReadModel/Rebuild/Group.hs`) to say that the registration must be
adopted under the catalog with Keiro 0.27.0.0 and that `keiro-ops preflight stored-data`
lists such rows.

Tests: preflight cases in `RetiredStoredDataSpec.hs` (one seeded row per category plus a
near miss for each: a completed parent with a raw child result, an awakeable recorded by
an `awkid:` step in generation 0 of a workflow now at generation 1, a sleep with `gen`;
an empty database reports zeros). In `keiro-ops/test/Main.hs`: replace "checks workflow
references before inspection or mutation" with cases for the new resolver; `preflight
stored-data` parses, is not a mutation, exits 3 with a seeded parked row and 0 without;
`wf show billing order:2` succeeds for a seeded row and is "not found" otherwise; a forced
`wf cancel` leaves status `cancelled`, timers and awakeables `cancelled`, and no stream.

### M4. Recording, Haddock, frozen literal, naming

`keiro/src/Keiro/Workflow/Recording.hs`: before running the body, if the supplied journal
has no key other than `continueSeedStepName` and `activePatches` is not empty, store
`patchSetStepName` with the encoded set, as `recordPatchSetIfFresh` does. A fresh `Patch`
decision is membership in the set decoded from that key (absent means `False`). The
record is not added to `labels`. State in the Haddock of `recordWorkflow` and
`activePatches` that fresh steps run their real actions in the caller's effects, so a
body using `spawnChild`, `sleep` or `awakeable` against a real store writes durable rows.
In `keiro/test/recording/Main.hs` keep the existing patch case and add: a journal holding
an ordinary step plus an active patch gives `False`; a journal holding only the seed
gives `True`; a journal holding `__workflow_patches__ = ["p"]` with no active patch gives
`True`; a malformed patch set raises `WorkflowStepDecodeError`.

Remove "with a legacy raw success fallback" from the `awaitChild` Haddock in `Child.hs`
and say a value without an envelope raises `WorkflowStepDecodeError`. In the
`Keiro.Router` group of `keiro/test/Main.hs` add a case pinning
`deterministicRouterCommandId "router" "key" (EventId sampleUuid) (StreamName "target") 0`
and one non-ASCII vector to UUID literals; obtain each literal from a first run and
confirm it independently as the version 5 UUID in the URL namespace of the fields
`keiro`, `router`, name, key, source id, target and occurrence, each encoded as
`<utf8 byte length>:<bytes>`.

Rename `ReadLegacyProvenance` and `legacyProvenanceFamily` as decided, in
`keiro/src/Keiro/ProcessManager/Inspect.hs`, `Provenance.hs` and `ProcessManager.hs`;
assert in a test that the value is still `legacy-positional-v1`. Add the storage-layer
header to the five schema modules.

### M5. ADR, documentation, changelogs

Write `docs/adr/0069-stored-data-in-a-retired-format-is-counted-parked-and-reported.md`
(docId ADR-69, originating plan this file) recording: new admission is strict and stored
reads are trusted unless derivations are ambiguous; the three parked shapes and why; a
retired format is counted, parked or dead-lettered once with its reason, reported by a
preflight, never retried for ever and never dropped; parking uses no schema change.
Update `docs/adr/index.md` and `docs/adr/log.md`.

Update `docs/user/durable-workflows.md` (identity rules for stored rows, parking, the
recording section), `docs/user/operations.md` (a "Stored-data preflight" section holding
the queries above, the timer runbook, both new counters in the metric catalogue),
`docs/user/process-managers-and-timers.md` and `docs/user/api-reference.md` (the renamed
constructor; remove the sentence that the positional form retires). Add entries to
`CHANGELOG.md`, `keiro/CHANGELOG.md`, `keiro-ops/CHANGELOG.md` and
`keiro-ops-http/CHANGELOG.md` under Unreleased. Breaking Changes: `ResumeSummary.parked`,
`JournalRefusedParked`, the rename, timer fire exceptions no longer propagating, the end
of `invalid_workflow_identity`. New Features: the preflight command and module,
`lookupStoredWorkflow`, the two counters. Bug Fixes: F17, F18 and F20 behaviour. The
existing Unreleased bullets about `invalid_workflow_identity` in `keiro-ops` and
`keiro-ops-http` are superseded; leave them for plan 363, which alone rewrites entries.


## Concrete Steps

All commands run from the repository root. Commit at each milestone using Conventional
Commits (for example `fix(workflow): park stored identities with ambiguous derivations`),
each with the trailers `MasterPlan: docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`,
`ExecPlan: docs/plans/361-make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade.md`
and `Intention: intention_01m9enj4v5e5z8ek8vm51j02wy`.

Write the M1 resume case first and run it before changing the library; it reproduces F17
(the row stays `running` and `parked` does not exist). If the owner wants a bug report,
file it then under `docs/bug-reports/` and run `nix develop -c just bug-reports-validate`.

```bash
nix develop -c cabal test keiro:test:keiro-test --test-show-details=direct --test-options='--match "retired stored data"'
nix develop -c cabal test keiro:test:workflow-recording-test --test-show-details=direct
nix develop -c cabal test keiro-ops:test:keiro-ops-test --test-show-details=direct
nix develop -c cabal test keiro-ops-http:test:keiro-ops-http-test --test-show-details=direct
nix develop -c just adr-validate
nix develop -c just verify
```

After M3, against any development database migrated to 0.27.0.0 or 0.28.0.0 (on the
older schema the command first prints schema-drift warnings, which is expected for a
read), insert one row and run the command:

```bash
psql "$DATABASE_URL" -c "INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name) VALUES ('tenant:42', 'orders')"
nix develop -c cabal run -v0 keiro-ops -- --database-url "$DATABASE_URL" preflight stored-data; echo "exit=$?"
```

```text
category                         count  blocking  sample
parked-workflow-identity-active  1      yes       orders tenant:42 (workflow id contains ':')
…
exit=3
```


## Validation and Acceptance

Required acceptance, as behaviour:

- With a `running` row `("orders","tenant:42")`, one resume pass reports `parked = 1`;
  the row is then `suspended` with `last_error` beginning `parked:`; later passes do not
  discover it; a valid row behind it in a limit-1 pass completes on the next pass.
- A stored id `inv#A12` and every identity `mkWorkflowIdentity` accepts run to completion
  on the same stream name as before.
- Garbage collection deletes an old terminal `tenant:42` row and never selects `x#2`,
  whose sibling's generation stream keeps its events.
- A drain over a gen-less sleep, a parked-owner sleep, a throwing action and a valid
  timer processes all four; the first two are `dead` with their reasons, the third is
  `firing` with `last_error`, the fourth is `fired`.
- `keiro-ops preflight stored-data` reports each seeded category, exits 3, and exits 0 on
  a clean database; `wf show` and a forced `wf cancel` work on a parked row.
- Recording with a seeded journal and an active patch returns `False`.

Guarantees this change must not weaken, with the evidence for each:

- Replay and identity for current-format data. `prepareJournalAppendWithMetadata`,
  `deterministicJournalId`, `sleepTimerId`, `workflowStreamName` and
  `workflowGenerationStreamName` are not edited. Evidence: the existing identity cases in
  `keiro/test/Main.hs`, `CurrentEventReplaySpec` and `WorkflowContinuationSpec` pass
  unchanged, plus the new property that no accepted identity is parked.
- Generated and wire bytes. No `keiro-dsl` source changes. Evidence:
  `nix develop -c just conformance-corpus-policy` and `nix develop -c just
  generated-name-policy` pass with no tracked file modified.
- Performance. Per step: nothing on the step, await or patch path changes; the `workflow`
  guard in `scripts/bench-regression.sh` (`fresh.steps-16`, `replay.steps-16`,
  `suspend.await-1`, `patch.steps-4`) measures it and is run once after M1 with
  `nix develop -c scripts/bench-regression.sh workflow`, expecting
  `BENCH_REGRESSION=PASSED`. Resume: per candidate, two text scans replace two text
  scans; one `UPDATE` per parked row, once; no statement per pass. Collection: one regular
  expression per candidate row inside the existing statement; no statement added. Timer:
  one exception handler per fired timer and no statement on success; one `UPDATE` only
  when an action throws or a row is dead-lettered. Awakeable signal and child completion:
  a pure test replaces validation; no statement on the supported branch. No default guard
  measures resume discovery, collection, timer claim and fire, awakeable signal or child
  completion, as REV-21 notes, so the evidence for those is the diff (no `Tx.statement` or
  `runTransaction` added on a non-parked branch), which the reviewer confirms by reading.
  Adding guards for them is not in scope.
- Capability gating, solver exactness, fold identity and snapshot admission are untouched;
  `nix develop -c just verify` is the evidence.


## Idempotence and Recovery

Every step is additive or a pure code change; there is no migration. `parkInstanceTx` and
`deadLetterTimer` match only non-terminal rows, so repeating them changes nothing. A
concurrent wake that flips a parked row to `running` is parked again on the next pass.
The preflight only reads. To undo a park by hand, an operator sets the row back to
`running`, which a worker of this release parks again; the supported exits are `wf
cancel` or finishing the workflow on 0.27.0.0 before upgrading. If a milestone's tests
fail midway, revert that milestone's commit; milestones do not depend on later ones.


## Interfaces and Dependencies

No new library dependency. No prerequisite from another child plan.

New or changed in package `keiro`: `Keiro.Workflow.Types` exports
`StoredIdentityProblem (..)`, `storedIdentityProblem`, `renderStoredIdentityProblem`;
`Keiro.Workflow.Resume.ResumeSummary` gains `parked :: !Int` and `ResumeLogEvent` has
`ResumeWorkflowParked` in place of `ResumeRetiredIdentity`;
`Keiro.Workflow.Instance` exports `StoredWorkflow`, `lookupStoredWorkflow`,
`cancelParkedWorkflow` and the `JournalRefusedParked` constructor; `Keiro.Timer` behaviour
changes as in M2; `Keiro.Telemetry` gains `recordWorkflowParked` and
`recordTimerFireErrors`; `Keiro.ProcessManager.Inspect` exports
`ReadPositionalProvenance`; new module `Keiro.StoredDataPreflight` exports
`StoredDataReport` and `runStoredDataPreflight`.

New in package `keiro-ops`: module `Keiro.Ops.Preflight` and the `Preflight` constructor
of `Keiro.Ops.Command`; `Keiro.Ops.Workflow.validateWorkflowRef` no longer returns
`invalid_workflow_identity`. `keiro-ops-http` changes only through the command tree.

Consumed by plan 363: the SQL in M3 (kept in `Keiro.StoredDataPreflight` and in
`docs/user/operations.md`), the command name `preflight stored-data`, exit code 3, and
the category names.
