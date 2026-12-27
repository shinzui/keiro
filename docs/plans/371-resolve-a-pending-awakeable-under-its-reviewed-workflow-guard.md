---
id: 371
slug: resolve-a-pending-awakeable-under-its-reviewed-workflow-guard
title: "Resolve a pending awakeable under its reviewed workflow guard"
kind: exec-plan
created_at: 2026-12-27T20:20:52Z
intention: "intention_01mawjhh2fecn9j77kanre18p5"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-27T20:20:52Z
---

# Resolve a pending awakeable under its reviewed workflow guard

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

An application that showed an operator a pending approval must be able to answer “Did my
decision wake that exact workflow?” Two people can submit the same answer. A timeout can arrive
while either submission is in flight. After this change an embedded resolver can commit one
named operation, its result and one workflow wake together. A retry after a lost response can
recover the winner even after the workflow has moved on.

This plan addresses
[IR-78](../improvement-requests/resolve-a-pending-awakeable-under-its-reviewed-workflow-guard.md).
Demonstrate it with a PostgreSQL test that parks a real workflow, races two identical
approvals, rejection and a timer, then compares the winning receipt with the result consumed on
replay and the event recorded by the timer. Ordinary signals retain their current behavior.


## Progress

- [ ] M1. A caller can identify the exact live wait with tracing disabled and a stale review cannot match a replacement.
- [ ] M2. A guarded signal commits a caller receipt, promise and replayable wake together or leaves all three unchanged under owner, policy and journal races.
- [ ] M3. Independent resolvers and the timer recover one attributable decision across contention, rollback, lost replies and restart, with documented adoption and legacy behavior.


## Surprises & Discoveries

The existing regression in `keiro/test/Main.hs` called “completes an awakeable owned by a
failed workflow but journals nothing” expects a successful Boolean, a completed row and an
absent step. That is deliberate behavior. All 13 focused examples in Concrete Steps passed
during request verification on 2026-12-27.


## Decision Log

On 2026-12-27 we chose one PostgreSQL transaction with an application-owned receipt. The
application can bind the operation to its principal, request and policy without handing Keiro
those domain concepts. A single commit removes the interruption window between recording a
decision and making the workflow runnable. The timer worker can acknowledge that commit
separately using the recorded event id.

On 2026-12-27 we chose to require evidence of actual suspension for this opt-in operation.
Allocation, notification and timer arming can all precede suspension. The caller can retry an
early attempt. A missing binding must never cause a guarded request to fall back to an ordinary
signal.


## Outcomes & Retrospective


## Context and Orientation

The consumer is
`mori://shinzui/shikigami/plans/172-list-and-resolve-pending-agent-approvals-under-operator-authority`,
milestone 2. Its current `resolveApproval` calls the Boolean API. Its
`approvalTimeoutFireAction` signals, reads the stored payload and calls a journal helper again
for an event id. Those separate calls cannot attribute a decision. This plan supplies a Keiro
library operation and a working test consumer. The downstream application owns its adapter
changes, version selection, credentials, authorization, audit content and deadlines. There is
no new operator command.

A workflow instance is the row for a name and id. An **incarnation** identifies one lifetime of
that row, even if those coordinates are reused after deletion. A **generation** is one segment
of its history. `continueAsNew` rotates the history while retaining the instance. In
`keiro/src/Keiro/Workflow/Awakeable.hs`, `awakeableNamed` registers a one-use promise and
records its random id under `awkid:<label>`. The workflow can allocate several promises before
waiting on one. The actual result belongs under `awk:<uuid>` in that generation's journal, the
ordered history the workflow reads on restart. The step index is a table of those results for
direct lookup. A **wake** here means a committed result and a discoverable running instance.
Execution of later workflow actions is separate.

At revision `d004ceb4`, `signalAwakeableFromTraced` resolves the generation before its write
transaction. In `keiro/src/Keiro/Workflow/Awakeable/Schema.hs`, `completeAwakeableTx` checks id
and pending status. It knows neither the active wait nor the operation. A terminal delivery
refusal still allows the promise to settle. In `keiro/src/Keiro/Workflow/Journal.hs`,
`appendJournalEntryReturningId` can return the deterministic id even on refusal. The id names
the step regardless of who supplied the answer. These observations and the failed-owner example
establish the gap in IR-78.

[Plan 260](260-make-fresh-awakeables-opaque-across-the-runtime-and-generated-workflows.md)
established journaled opaque ids.
[Plan 239](239-close-the-awakeable-cancel-versus-suspend-race-and-fix-the-drain-contract.md)
ordered cancellation and suspension under one step lock. In
`keiro/src/Keiro/Workflow/Instance.hs`, `markInstanceSuspendedAwaitingTraced` takes that lock
and checks the index and promise before choosing running or suspended. Its optional trace hint
can be absent or survive a wake. The original tables in
`keiro-migrations/migrations/0006-keiro-awakeables.sql` and
`keiro-migrations/migrations/0011-keiro-workflows-instances.sql` supply no incarnation or exact
current wait proof. The maximum step generation defaults to zero even without an owner.

[ADR-5](../adr/0005-workflow-awaits-fall-back-to-the-step-index-on-replay-misses.md),
[ADR-6](../adr/0006-workflow-wake-source-rows-govern-exposure-and-terminal-races.md) and
[ADR-23](../adr/0023-workflow-discovery-is-exact-and-the-instance-row-is-the-complete-wake-ledger.md)
require authoritative promise state, a real indexed result on delivery and a discoverable
instance in the same transaction. Preserve ordinary repair and cancellation.
[ADR-27](../adr/0027-workflow-lifecycle-markers-are-append-only-and-first-writer-wins.md)
serializes completion, cancellation, failure and rotation under a shared generation lock.
[ADR-8](../adr/0008-workflow-failure-history-is-immutable-and-derived-terminal-state-is-revivable.md)
allows removal of the derived failure marker on resurrection. Consult current markers, leaving
immutable failure history intact.

[ADR-59](../adr/0059-durable-trace-correlation-preserves-replay-and-exact-wake-identity.md)
confines trace hints to attribution.
[ADR-24](../adr/0024-deterministic-ids-hash-utf-8-seed-bytes-and-are-frozen-replay-identity.md)
freezes event identity.
[ADR-7](../adr/0007-workflow-sleep-timers-are-generation-owned-lifecycle-state.md) reserves
`wake_after` for sleep. An application's decision timer uses a fire callback in
`keiro/src/Keiro/Timer.hs`. It is independent of workflow sleep.

[ADR-70](../adr/0070-stored-data-in-a-retired-format-is-counted-parked-and-reported.md)
distinguishes validation of new coordinates from safe reading of stored ones.
[ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md)
keeps workflow mutations in Keiro and store appends in the owning library. The application
writes only its tables.
[ADR-9](../adr/0009-keiro-owns-live-schema-verification-under-pg-migrate.md) requires both
migration history and an independently checked live schema.


## Plan of Work

### M1. Identify exactly what was reviewed

Build a small public lookup in `keiro/src/Keiro/Workflow/Awakeable.hs`. Given the expected
owner, generation, allocation label and id, return a serializable reviewed target only for a
matching current wait. Include the incarnation in that target. Compare the exact values again
at resolution. Never substitute a fresh target for a stale submission. An application with a
previously bound incarnation must compare it at review as well.

Coordinate the incarnation with
[IR-76](../improvement-requests/guard-application-transactions-against-workflow-generation-changes.md)
and [Plan 372](372-guard-application-transactions-against-workflow-generation-changes.md).
Share the instance identity across guarded operations. Coordinate lifecycle lock ordering with
[Plan 369](369-cancel-only-the-reviewed-workflow-generation.md) when its guarded cancellation
lands. If that identity has not landed, introduce its minimal storage and read here. Use
`incarnation uuid NOT NULL DEFAULT gen_random_uuid()`, a database-generated identifier unique
to each insertion, stable across updates and rotation, with distinct values for existing rows.
Never derive it from timestamps or a generation. Reuse an equivalent established identity if
present. No multi-owner guard or cancellation implementation is required here.

Add a nullable `awaiting_awakeable_id` UUID on `keiro.keiro_workflows` in the next native
migration. Leave older waits unknown. Do not populate from trace hints, pending rows or journal
guesses. In `keiro/src/Keiro/Workflow/Instance/Schema.hs` add a private suspension write taking
the actual id separately from the trace hint. Keep the exported upsert signatures usable. Set
the field only for a real current-generation unresolved awakeable suspension under the existing
step lock. A stale generation must never install its id on a newer row. Clear the field on a
different wait, running, parking, terminal transition, resurrection and rotation. Audit direct
status writes in `keiro/src/Keiro/Workflow/Instance.hs`. Leave lease-only changes and trace
semantics alone.

Use an exact joined observation of the owner, promise and allocation/result keys in the owning
schema modules. Require the suspended, unparked, unshared owner, no collection in progress
(`gc_started` if present), matching generation and awaited id, the pending row with exact name
and id, the expected allocation value and no result or lifecycle marker. Read stored
coordinates via `keiro/src/Keiro/Workflow/Identity.hs`. Reject ambiguous identities, including
either member of a shared stream marked by `keiro-migrations/migrations/0035.sql`. Validate
generation bounds before narrowing to PostgreSQL integer. An observation is evidence for review
only.

Start `keiro/test/GuardedAwakeableSpec.hs`, register it in `keiro/keiro.cabal` and call its
`spec fixture` from `keiro/test/Main.hs`. Use the existing migrated PostgreSQL fixture and
fresh stores. Under “guarded awakeable” allocate A and B, pause before awaiting B and show
neither qualifies. After suspension only B qualifies, with tracing off and on. Compare the
target across ordinary rereads, another wait, rotation and deletion followed by recreation at
generation zero. Check an upgraded row without a binding still accepts the ordinary signal.
Pass the migration and focused M1 checks below.


### M2. Commit one guarded delivery

In `keiro/src/Keiro/Workflow/Awakeable.hs` expose the prepared transaction described in
Interfaces and Dependencies. First prove the public path with an untraced workflow, a test
application row and a unique receipt. In one call record operation A, approve, verify the
running owner and resume to the approved value. Repeat with a denied callback and require an
untouched pending wait. This proves the application can compose with the actual store
transaction before adding the other contenders.

Use `journalTraceMetadata`, the reviewed generation and the ordinary `StepRecorded` encoding.
Prepare the event outside the transaction once. Compute its id with
`deterministicJournalId name wid gen key`, where `key` is the result step. Keep receipt data
out of the payload and id. Factor the existing preparation in
`keiro/src/Keiro/Workflow/Journal.hs` so the guarded path shares encoding, append, index and
metadata handling but can conditionally update the owner instead of doing an unconditional
upsert. Preserve the existing public append outcomes and ordinary callers.

Run at PostgreSQL Read Committed, where each new statement sees commits made while earlier
statements waited. Use this lock order. The caller first serializes on its application decision
row and protects its policy inputs in a documented consistent order. Check existing receipts as
described in M3. For a fresh attempt acquire the generation lifecycle lock, then the exact
result step lock. Factor the lifecycle key out of `prepareJournalAppendWithMetadata` and share
its definition. Use `lockWorkflowStepTx` and `workflowStepLockKey` in
`keiro/src/Keiro/Workflow/Schema.hs`. These locks last to transaction end. Do not enter this
operation holding a workflow instance row lock from the separate read guard.

An advisory lock orders cooperating writers by a shared key until commit or rollback. A row
lock excludes conflicting updates to that particular record. Lock the exact promise with a
nonblocking row read such as `FOR UPDATE SKIP LOCKED`. If a visible row was skipped, return
retryable contention, never success. Distinguish actual absence with a separate observation.
This avoids waiting on an ordinary signal that updates the promise before requesting the step
lock. Cancellation takes the step lock first. Reread the M1 predicates after locking. Use
`workflowLifecycleMarkersTx` for all four markers, since the ordinary step refusal checks only
cancellation and failure. Check both the allocation and absence of the result with
`lookupStepResultTx` (id before name). Never follow rotation or use the maximum indexed
generation as proof of existence.

Run the caller's transactional check with the exact candidate and precomputed event id. The
test consumer must lock any mutable authority rows before evaluating current permission and use
a fresh database `clock_timestamp()` after lock waits for its deadline. Reserve the unique
receipt only on acceptance. Use an owner-qualified pending-to-completed update in
`keiro/src/Keiro/Workflow/Awakeable/Schema.hs`, requiring exactly one match. Reuse the prepared
append. Only a fresh `JournalAppended` can win. A pre-existing step, even with equal JSON, a
refusal, an append conflict or a lost conditional write rolls everything back with
`Tx.condemn`. Return a typed failure. Let database errors abort normally. Never catch an error
and report delivery.

Keep the instance write after the store append. An ordinary append holds the shared store
append lock until commit and then updates the instance. Taking the instance first here could
deadlock against that order. In the guarded variant use a single conditional
`UPDATE ... RETURNING` in `keiro/src/Keiro/Workflow/Instance/Schema.hs` in place of the normal
instance upsert. Match the exact coordinates, incarnation, generation, suspended status,
pending wait identity and safe owner conditions again. Transition to running, clearing the
current wait, preserving the trace hint and matching normal running bookkeeping. Never recreate
an absent row. On zero rows condemn the transaction, including the tentative journal append.
Keep work under the store lock short. If time can expire during append, let the application
supply a final short veto on its already locked facts before commit, measured at that final
check. No network work belongs in either callback.

Use `withFreshResourceStoresSameDatabaseWithConnection` from
`keiro-test-support/src/Keiro/Test/Postgres.hs` and the blocking checks in
`keiro/test/GuardedCatalogSpec.hs`. Pause a transaction with a test advisory lock and verify
the blocker through `pg_blocking_pids`. Use `runTransactionNoRetry` in controlled races so
retries cannot conceal a deadlock. Exercise the normal retrying runner separately. Use separate
connections, explicit barriers and bounded timeouts to force both orders against
`cancelAwakeable`, `cancelWorkflow`, failure, completion and `rotateGeneration` through
`continueAsNew` in `keiro/src/Keiro/Workflow.hs`. Also exercise a linked child, an ordinary
signal and a concurrent suspension. A lifecycle transition that commits first excludes the
guarded write. A later transition may follow a committed wake without erasing its receipt. Do
not require a workflow to finish just because delivery won. Pass the M2 checks below with the
rejection and rollback cases in Validation and Acceptance.


### M3. Recover the winner and acknowledge the timer

In `keiro/test/GuardedAwakeableSpec.hs` build a consumer in a separate test schema on the same
database. A receipt is a durable record of the winning request. Use a stable operation key
unique across requests and a second unique constraint on (incarnation, generation, awakeable
id). Store the actor, immutable inputs, decision, bound target and wake event id. Protect the
application decision row even before a receipt exists. Use an insert that cannot replace the
winner. Resolve same-key contention across targets without committing a second wake. The
winning insert and the wake must share one commit.

After acquiring the application lock, read by operation key and by target before requiring a
pending wait. An identical retry returns the committed receipt, including after completion or
rotation. Changed input, actor or coordinates under the same key are a conflict. A different
key for a resolved target loses and can observe the original winner as policy allows. If
ordinary completion has no receipt, report an unattributed settlement. Never manufacture a
receipt during repair. Recheck read authority before disclosing a receipt. Preserve it through
the application's retry and timer recovery window.

Drive a real decision timer through `runTimerWorkerWith` in `keiro/src/Keiro/Timer.hs`, using a
stable timeout operation key and matching application binding. Keep the expected timer id,
deadline and private wake id in the application's bound request. Compare the claimed timer's
owner, id and payload with that binding before any resolution or acknowledgement. Validate
human eligibility before the deadline and timeout eligibility at or after it. Race a local and
a remote approval with identical payloads, rejection and the timer. Force each possible winner
in controlled runs. A valid timeout attempt that wins, replays or finds another winner returns
`Just` the receipt's event id for that same wait. The worker records it as `firedEventId` via
`keiro/src/Keiro/Timer/Schema.hs`. No second append or generation lookup is needed. Without a
proven wake, never invent an id. Return `Nothing` for a retryable early fire and use existing
timer cancellation for a definitively abandoned binding. Verify recovery after committing the
wake but before marking the timer fired by requeuing the stale firing and running the callback
again.

Document this integration, operator-visible outcomes and mixed-version restrictions in
`docs/user/durable-workflows.md` and `docs/user/api-reference.md`. Update their timestamps and
`docs/user/log.md`, the unreleased sections of `keiro/CHANGELOG.md` and
`keiro-migrations/CHANGELOG.md`, and the migration count in `keiro-migrations/README.md`.
Follow `agents/skills/exec-plan/ADR.md` and check the profile in `docs/adr/profile.dhall`
before editing records. Extend ADR-6 with the explicit guarded exception and ADR-23 with
authoritative suspension evidence. Update their timestamps and `docs/adr/log.md`. Run the final
checks below, record evidence here and reconcile IR-78, `docs/improvement-requests/log.md` and
the Plan 371 status in `mori/agent-plans.dhall` with actual delivery.


## Concrete Steps

Run all commands at the repository root in the Nix development shell. The tests use disposable
PostgreSQL databases. First reproduce the existing contract.

```bash
nix develop -c cabal test keiro:keiro-test --test-show-details=direct --test-options='--match "completes an awakeable owned by a failed workflow but journals nothing" --match "Keiro.Workflow awakeable signal race" --match "Keiro.Workflow.Awakeable"'
```

The expected baseline includes the following result.

```text
completes an awakeable owned by a failed workflow but journals nothing
13 examples, 0 failures
```

For M1 inspect the manifest, then follow `keiro-migrations/README.md` once for the new
migration. If the manifest still ends at 0035, the expected file is
`keiro-migrations/migrations/0036.sql`. If the next number is taken, use the actual new
filename throughout.

```bash
tail -3 keiro-migrations/migrations/manifest
nix develop -c cabal run keiro-migrate -- new --manifest keiro-migrations/migrations/manifest --description "record exact workflow awakeable suspension"
```

Edit that file, using the bounded lock acquisition pattern in
`keiro-migrations/migrations/0035.sql`. From the checksum command below copy only the new line
into `keiro-migrations/migrations.native.lock` in manifest order. Update the ordered filenames,
plan ids, counts and upgrade fixtures in `keiro-migrations/test/Main.hs`. Keep historical
starting points fixed. Test upgrading populated rows and applying again. Regenerate the native
snapshot and inspect only the intended column changes.

```bash
(cd keiro-migrations/migrations && shasum -a 256 "$(tail -1 manifest)")
nix develop -c cabal run keiro-migrate -- check keiro-migrations/migrations/manifest
nix develop -c env KEIRO_REGENERATE_EXPECTED_SCHEMA=1 cabal test keiro-migrations:keiro-migrations-test --test-options='--match "checked-in snapshot"'
git diff -- keiro-migrations/expected-schema/native/keiro-v18.txt
nix develop -c cabal test keiro-migrations:keiro-migrations-test --test-show-details=direct
```

After each milestone run the growing focused group. Require the named cases for that milestone
to appear with zero failures. A filter matching zero examples proves nothing.

```bash
nix develop -c cabal test keiro:keiro-test --test-show-details=direct --test-options='--match "guarded awakeable"'
```

At M3 run the whole runtime suite, including ordinary signal, cancellation, trace, snapshot,
timer and rotation regressions. Check the project gates with Z3 available before the symbolic
tests.

```bash
nix develop -c cabal test keiro:keiro-test --test-show-details=direct
nix develop -c just adr-validate user-documentation-validate changelog-exports
nix develop -c okf validate docs/improvement-requests --strict --profile mori/improvement-requests-profile.dhall --profile-enforce --log-enforce
nix develop -c z3 --version
nix develop -c just verify
git diff --check
```

Expect passing suites, clean documentation checks, a Z3 version and zero exits. Record observed
results and any independent failures separately.


## Validation and Acceptance

**AC-1, eligibility.** Change one fact at a time after review. Cover the wrong owner, label,
id, incarnation, generation, removed owner with retained steps, shared stream, parked identity,
different active wait, cancelled promise, terminal marker and a rotated owner with the same
label. Reject a revoked permission and a deadline crossed while waiting for a lock. Compare
durable state before and after each refusal on a fresh connection. Only the competing
transaction's own writes may appear. A cancelled promise stays cancelled, an untouched one
stays pending, and the guarded caller gains no receipt, result or running transition.

**AC-2, attribution.** Give operations A and B identical approval JSON, C a rejection and T a
timeout. Start them independently against one reviewed id. Use controlled lock release and test
deadlines to cover a human winner and a timeout winner without relying on short sleeps. Assert
one receipt with the actual key and actor, one completed payload, one matching
generation-specific step and one event with the exact deterministic id. Read the stream through
the store API and decode it. Check discovery before resuming, then resume and compare the
consumed value. Check the timer's stored id even when T loses. Verify a second key cannot
report a fresh win and changing a winning key's input or coordinates cannot replay it.

**AC-3, atomic failure and recovery.** Force a receipt constraint failure and a late veto after
the tentative append. Exercise an actual append failure by reserving the candidate event id on
a disposable unrelated stream through the public store API. A duplicate may surface as a store
error. Also drive the explicit `JournalAppendConflict` branch using a test-only injected append
outcome if the real error bypasses it. Check from another connection that no tentative receipt,
completed promise, new journal event, step or owner change survived. Use fresh fixtures for
intentional conflicts. Finally commit a winner, discard the reply, reopen the store and retry
from persisted inputs with no in-memory winner. Require the original receipt and event id,
including after moving to a new generation. In a separate case explicitly condemn a tentative
win in the outer transaction and confirm a fresh attempt can then win. Replaying the timer must
leave one effective wake. This guarantee covers durable delivery, not exactly-once execution of
arbitrary application effects.


## Idempotence and Recovery

Reuse an already allocated migration when resuming work. Never edit released migrations,
rewrite history or recycle an operation key. If adding the random default, budget an exclusive
table rewrite and space for rebuilt indexes. A lock timeout limits acquisition only. Verify the
ledger before retrying a failed deployment. Deploy the additive schema before new writers.
Enable guarded review only once all writers maintain the new field and all resolvers for newly
bound waits use the guarded path. Keep a durable application version distinction for legacy
waits. A missing field on a new wait is a refusal.

On rollback disable new guarded admissions and drain writers first. Retain schema and receipts.
Older binaries can leave stale suspension evidence, so invalidate that evidence with writers
stopped before re-enabling and require fresh authoritative suspension and review. Never
downgrade a bound wait to legacy handling. After an uncertain commit, query the receipt under
the same operation key. Retry only when no winner exists and the target still qualifies. A
transaction may be retried by the store. Keep its callbacks database-only, with all external
notifications after commit.


## Interfaces and Dependencies

Add public types and functions to `Keiro.Workflow.Awakeable`. The following signatures show the
intended division of responsibility. `ReviewedAwakeable` holds name, id, incarnation,
generation, label and awakeable id. `WakeCandidate` carries that target, encoded result and
prospective event id. The application closes over its operation key and authenticated input.
The first callback checks eligibility and writes the provisional receipt. The second checks any
time-sensitive condition just before return. A callback returns `Left` to veto. Do not allow a
callback to silently condemn and return success.

```haskell
reviewAwakeable ::
  Store :> es =>
  WorkflowName -> WorkflowId -> Int -> StepName -> AwakeableId ->
  Eff es (Either GuardRefusal ReviewedAwakeable)

prepareGuardedAwakeableSignal ::
  (IOE :> es, ToJSON a) =>
  Maybe Tracer -> ReviewedAwakeable -> a ->
  (WakeCandidate -> Tx.Transaction (Either refusal ())) ->
  Tx.Transaction (Either refusal ()) ->
  Eff es (Tx.Transaction (Either (GuardFailure refusal) EventId))
```

Use typed reasons for missing, busy, unsafe owner, stale identity or generation, wrong wait,
terminal owner, cancelled or completed promise and inconsistent index. Distinguish caller veto
and journal conflict from those reasons. A transaction result is provisional until the
surrounding `runTransaction` succeeds. Return the event id only for a fresh delivery. The test
application wraps the prepared action with its receipt lookup and reports won, replayed, lost,
conflicting key or refused. Read the winner again outside a rolled-back transaction if needed.

Use the existing `Hasql.Transaction` library interface and the `Kiroku.Store.Transaction` API
from `mori://shinzui/kiroku/packages/kiroku-store`. Keep private helpers in the existing
workflow modules and preserve ordinary APIs. No new package, external service,
application-specific table in Keiro or separate publication worker is required.
