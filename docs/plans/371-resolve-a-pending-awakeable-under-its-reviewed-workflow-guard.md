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
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T22:56:14Z
      verdict: "changes-requested"
      note: "Require durable receipt confirmation after possible rollback, fence collection against revival, check step insertion, cover timer retirement before acknowledgement, and fix the manifest check."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T23:29:13Z
      mode: "update"
      note: "Require collection protection, checked step insertion and committed receipt verification, cover timer retirement races and correct the migration check."
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:02:44Z
      mode: "implement"
      note: "Implement and verify reviewed awakeable delivery, receipt recovery and timer races."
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
approvals, rejection and a timer, then compares the committed receipt with the result consumed
on replay. A fired timer must record that same event id. If the resumed workflow cancels the
timer first, the receipt still identifies the wake. Ordinary signals retain their current behavior.


## Progress

- [x] M1 (2026-12-28 UTC). Migration 0037 and the exact review passed all 49 migration examples and five PostgreSQL examples covering both trace modes, stale generations, legacy delivery, revival, reservation and replacement.
- [x] M2 (2026-12-28 UTC). All 43 focused examples passed, including both orders against eight concurrent writers, late index and owner conflicts, receipt and store errors, three silent rollbacks and same-key attempt confirmation.
- [x] M3 (2026-12-28 UTC). All 54 focused and 986 runtime examples passed, including four winners, both timer retirement orders and recovery after restart. Published adoption guidance, updated ADR-6 and ADR-23 and closed IR-78. The complete Nix verification gate passed.


## Surprises & Discoveries

Plan 369 landed first. Migration 0036, the exclusive collection claim and
the shared lifecycle lock already protect reviewed cancellation. Plan 371
reuses them and its serializable `WorkflowExpectation`. Migration 0037
adds only the nullable wait UUID.

The existing regression in `keiro/test/Main.hs` called “completes an awakeable owned by a
failed workflow but journals nothing” expects a successful Boolean, a completed row and an
absent step. That is deliberate behavior. All 13 focused examples in Concrete Steps passed
during request verification on 2026-12-27.

The PostgreSQL example “rolls back the append when inline SQL condemns the transaction” in
`keiro/test/Main.hs` passed during review. The caller receives the callback's value even
though `Tx.condemn` caused a rollback and the stream is empty. The public transaction API
does not expose a flag that the prepared action can inspect to detect that rollback.

In `keiro/src/Keiro/Timer.hs`, `runTimerWorkerWith` returns the claimed row and discards
the Boolean from `markTimerFired`. In `keiro/src/Keiro/Timer/Schema.hs`, `cancelTimer` can
retire an ordinary timer while it is firing. A successful callback alone cannot establish
the timer's final state.

A soft-deleted stream makes the real store return a typed append conflict.
This exercises the conflict branch alongside a duplicate event ID error
without a test-only append implementation.

Suspension keys are exact text. A different spelling of a UUID can
identify the same promise but a different result key and advisory lock.
Only the canonical spelling can install evidence. The suspension path
also rejects generations outside the PostgreSQL integer range before
conversion to prevent a wrapped generation from overwriting a live wait.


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

On 2026-12-27 we made the collection reservation from Plan 372 a prerequisite for M1.
Garbage collection removes retained workflow data in several transactions. A collector
that selected a failed workflow before resurrection could otherwise delete a later wake
from that same incarnation.

On 2026-12-27 we chose to confirm the receipt in a fresh transaction before reporting a
winner or acknowledging a timer. This detects silent rollback while preserving the
composable transaction API. Timer retirement and acknowledgement keep their existing
first-writer behavior. The receipt remains authoritative in either order.


## Outcomes & Retrospective

The public operation and a test application now compose one transaction.
All 54 guarded awakeable examples passed on the final implementation.
The two approvals wrote identical JSON but distinct actor and operation
identities. Either approval, rejection or timeout could win. The tests
decoded one matching event and replayed the same answer. Confirmation
withheld success on silent rollback, recovered the committing attempt
and let a restarted worker acknowledge an earlier generation after
rotation. Workflow cleanup could also leave the timer cancelled without
erasing attribution. Ordinary signaling remains available for legacy waits.

The application owns authorization, receipt retention, primary confirmation
and rollout. No downstream application or published package changed.

The manifest check and native schema snapshot passed with one added
nullable column. All 49 migration examples passed. Strict validation
covered the ADR, user documentation and improvement request bundles.
The changelog export check, plan registry type check and `git diff --check`
passed. With Z3 4.16.0 available, `nix develop -c just verify` exited zero,
including all 13 DSL mutation scripts.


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

Share the incarnation and collection reservation with
[IR-76](../improvement-requests/guard-application-transactions-against-workflow-generation-changes.md)
and [Plan 372](372-guard-application-transactions-against-workflow-generation-changes.md).
Reuse each part already in the working tree. If this plan lands first, implement the following
shared storage and collection changes in M1. Coordinate lifecycle lock ordering with
[Plan 369](369-cancel-only-the-reviewed-workflow-generation.md) when its guarded cancellation
lands. No multi-owner guard or cancellation implementation is required here. Use
`incarnation uuid NOT NULL DEFAULT gen_random_uuid()`, a database-generated identifier unique
to each insertion, stable across updates and rotation, with distinct values for existing rows.
Add `gc_started boolean NOT NULL DEFAULT false` for the durable reservation. Keep both
columns out of ordinary conflict updates. Never derive identity from timestamps or a generation.

In `keiro/src/Keiro/Workflow/Gc.hs` carry the selected incarnation privately through
collection. Before deleting any snapshot, stream or row, lock the instance for update,
recheck that incarnation and the full eligibility query including retention cutoff, parent
and shared-stream rules, and commit `gc_started = true`. Skip vanished, replaced or
ineligible candidates without deleting anything. Preserve the existing deletion order and
shared-stream exclusions. At final cleanup lock and verify the same reserved incarnation
again before deleting related rows and qualify the instance delete by that identity.
Retain the reservation on partial failure so another pass can finish cleanup. In
`keiro/src/Keiro/Workflow/Instance.hs` require `NOT gc_started` in `reviveFailedInstanceStmt`.
If resurrection wins, collection must skip the now-active instance. If reservation wins,
leave the failure marker intact and refuse resurrection.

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
(`NOT gc_started`), matching generation and awaited id, the pending row with exact name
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
Prove both collection orders in AC-1 through review before adding delivery in M2.
Pass the migration and focused M1 checks below.


### M2. Commit one guarded delivery

In `keiro/src/Keiro/Workflow/Awakeable.hs` expose the prepared transaction described in
Interfaces and Dependencies. First prove the public path with an untraced workflow, a test
application row and a unique receipt. In one call record operation A, approve, confirm its
receipt as described below, verify the running owner and resume to the approved value.
Repeat with a denied callback and require an untouched pending wait. This proves the
application can compose with the actual store transaction before adding the other contenders.

Use `journalTraceMetadata`, the reviewed generation and the ordinary `StepRecorded` encoding.
Prepare the event outside the transaction once. Compute its id with
`deterministicJournalId name wid gen key`, where `key` is the result step. Keep receipt data
out of the payload and id. Factor the existing preparation in
`keiro/src/Keiro/Workflow/Journal.hs` so both paths share encoding, event metadata, store
append and construction of the step row. Give the guarded path checked writes for the index
and owner. Preserve the existing public append outcomes and ordinary callers.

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

In `keiro/src/Keiro/Workflow/Schema.hs`, `recordStepTx` uses `ON CONFLICT DO NOTHING` and
discards the affected row count. Keep that public behavior for ordinary callers. For guarded
delivery use a private insert in `keiro/src/Keiro/Workflow/Journal.hs` with the same columns,
values and conflict target, decoding the count with `D.rowsAffected`. After the store append
and before the owner update require exactly one inserted result row. On zero rows condemn
and return an index conflict even when the stored payload is identical. A pre-read cannot
detect an uncommitted competing insert.

Keep the instance write after the store append. An ordinary append holds the shared store
append lock until commit and then updates the instance. Taking the instance first here could
deadlock against that order. In the guarded variant use a single conditional
`UPDATE ... RETURNING` in `keiro/src/Keiro/Workflow/Instance/Schema.hs` in place of the normal
instance upsert. Match the exact coordinates, incarnation, generation, suspended status,
pending wait identity, `NOT gc_started` and safe owner conditions again. Transition to running,
clearing the wait and preserving the trace hint and usual running bookkeeping. Never recreate
an absent row. On zero rows condemn the transaction, including the tentative journal append.
Keep work under the store lock short. If time can expire during append, let the application
supply a final short veto on its already locked facts before commit, measured at that final
check. No network work belongs in either callback.

Give each application call a fresh attempt id outside the store retry loop. Keep it stable
through automatic retries and store it with the receipt. The operation key stays the same
across separate calls retrying the same request. After the outer transaction ends, confirm
any tentative win in a new Read Committed transaction on the same primary database. Read the
receipt by operation key and by target, verify they identify the same row, and compare actor,
immutable inputs, decision, exact target and event id. Only a matching attempt id proves this
call won. A matching operation from another attempt is a replay. Classify other committed
rows under M3. If confirmation fails or no receipt exists, withhold success and timer
acknowledgement. Recover using the same operation key. Exercise this check with both a
successful transaction and a silently condemned one before expanding the race tests.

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
id). Store the attempt id from M2, actor, immutable inputs, decision, bound target and wake
event id. Keep receipts independent of collectible workflow rows. Protect the
application decision row even before a receipt exists. Use an insert that cannot replace the
winner. Resolve same-key contention across targets without committing a second wake. The
winning insert and the wake must share one commit.

After acquiring the application lock, read by operation key and by target before requiring a
pending wait. An identical retry returns the committed receipt, including after completion or
rotation. Changed input, actor or coordinates under the same key are a conflict. A different
key for a resolved target loses and can observe the original winner as policy allows. If
ordinary completion has no receipt, report an unattributed settlement. Never manufacture a
receipt during repair. Perform the M2 confirmation for every externally reported winner,
including a replay or a competing winner. For a competing winner verify its own stored
operation and decision against the bound request. Recheck read authority before disclosure.
Preserve the receipt through the application's retry and timer recovery window.

Drive a real decision timer through `runTimerWorkerWith` in `keiro/src/Keiro/Timer.hs`, using a
stable timeout operation key and matching application binding. Keep the expected timer id,
deadline and private wake id in the application's bound request. Compare the claimed timer's
owner, id, `fireAt` and payload with that binding before any resolution or acknowledgement. Validate
human eligibility before the deadline and timeout eligibility at or after it. Race a local and
a remote approval with identical payloads, rejection and the timer. Force each possible winner
in controlled runs. A valid timeout attempt that wins, replays or finds another winner
returns `Just` the confirmed receipt's event id for that same wait. No second append or
generation lookup is needed. Return `Nothing` for a retryable early fire or unconfirmed
delivery. Use existing timer cancellation for a definitively abandoned binding.

Model the consumer's deadline cleanup by calling `cancelTimer` after the resumed workflow
consumes the decision. Pause the fire callback after receipt confirmation and before it
returns the id to the worker. In one run release the callback and let the worker finish
before resumption. In another resume and cancel the firing timer before releasing the
callback. Read `lookupTimer` on a fresh connection after both finish. Require the exact
outcomes in AC-2. In a separate crash case leave the timer firing after wake commit,
requeue the stale firing before cleanup and rerun the worker. The callback must recover
the same receipt even after the workflow has moved on.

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

Check the existing rollback, collection and timer behavior separately. Expect three
examples and zero failures.

```bash
nix develop -c cabal test keiro:keiro-test --test-show-details=direct --test-options='--match "rolls back the append when inline SQL condemns the transaction" --match "isolates a failing deletion" --match "finds a firing timer with findStuckTimers"'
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
starting points fixed. Test upgrading populated rows and applying again. Expect distinct
incarnations for existing owners when introduced here, false initial reservations and
unknown waits. Preserve any existing tokens and reservations from earlier migrations.
Regenerate the native snapshot and inspect only the intended column changes.

```bash
(cd keiro-migrations/migrations && shasum -a 256 "$(tail -1 manifest)")
nix develop -c cabal run keiro-migrate -- check --manifest keiro-migrations/migrations/manifest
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

Start with a reviewed wait, fail its owner and pause collection after candidate selection.
Resurrect the owner and suspend again on the pending promise. In M1 resume the stale
collector and verify that the stream, allocation, promise and instance survive review.
In M2 repeat, commit guarded delivery before releasing the collector, then verify the
receipt and replay the result. Reverse the order by committing the reservation first and
interrupting cleanup. Require failed resurrection, a retained failure marker, refused review
and refusal of the old target. Retry cleanup and check that a stale collector cannot delete
a replacement at the same coordinates.

**AC-2, attribution.** Give operations A and B identical approval JSON, C a rejection and T a
timeout. Start them independently against one reviewed id. Use controlled lock release and test
deadlines to cover a human winner and a timeout winner without relying on short sleeps. Assert
one receipt with the actual key and actor, one completed payload, one matching
generation-specific step and one event with the exact deterministic id. Read the stream through
the store API and decode it. Check discovery before resuming, then resume and compare the
consumed value. Verify a second key cannot report a fresh win and changing a winning key's
input or coordinates cannot replay it.

For both human and timeout winners, let acknowledgement win first. Require `Fired` with
the receipt's event id and a subsequent `cancelTimer` result of `False`. When workflow
cleanup wins first, require `cancelTimer` to return `True` and the row to remain
`Cancelled` with no `firedEventId` after the worker finishes. Never requeue a cancelled
timer or invent an acknowledgement. In both orders verify the callback returned the
confirmed id and the original receipt and single wake are unchanged.

**AC-3, atomic failure and recovery.** Force a receipt constraint failure and a late veto after
the tentative append. Exercise an actual append failure by reserving the candidate event id on
a disposable unrelated stream through the public store API. A duplicate may surface as a store
error. Also drive the explicit `JournalAppendConflict` branch using a test-only injected append
outcome if the real error bypasses it. Check from another connection that no tentative receipt,
completed promise, new journal event, step or owner change survived. Use fresh fixtures for
intentional conflicts.

Force a late index conflict on a disposable fixture. On a second connection insert the
result key with `recordStepTx` without acquiring the advisory lock and leave it uncommitted.
Start the guarded call, observe it blocked on that insert via `pg_blocking_pids`, then
commit the competing row. Require a typed index conflict and the same rollback checks,
allowing only the competing row to survive. Repeat with equal and unequal JSON.

Run three rollback cases. Call `Tx.condemn` in the first callback after receipt insertion,
in the final callback, or in the outer transaction after a tentative win. Return success
from the condemning code in each case. Require no committed receipt or wake, no
reported win and no timer acknowledgement. A fresh attempt can then win. Also let another
attempt with the same operation key commit before the first caller confirms. Only the
committing attempt may report a fresh win.

Finally commit a winner, discard the reply, reopen the store and retry from persisted inputs
with no in-memory winner. Require the original receipt and event id, including after moving
to a new generation. Recover the interrupted firing without retirement and require `Fired`
with that id and one effective wake. Arbitrary application effects may execute more than once.


## Idempotence and Recovery

Reuse an already allocated migration when resuming work. Never edit released migrations,
rewrite history or recycle an operation key. If adding the random default, budget an exclusive
table rewrite and space for rebuilt indexes. A lock timeout limits acquisition only. Verify the
ledger before retrying a failed deployment. Deploy the additive schema before new writers.
Drain old collectors before enabling review. Require every collector and resurrection path
to honor the reservation, all writers to maintain the wait field and all resolvers for newly
bound waits to use the guarded path. Keep a durable application version distinction for legacy
waits. A missing field on a new wait is a refusal.

On rollback disable new guarded admissions and drain writers first. Retain schema and receipts.
Older binaries can leave stale suspension evidence, so invalidate that evidence with writers
stopped before re-enabling and require fresh authoritative suspension and review. Never
downgrade a bound wait to legacy handling. Complete reserved cleanups with a compatible
collector before reverting collection or resurrection code. After an uncertain commit or
failed confirmation, query the receipt by operation key and target on the primary. Retry
delivery only when a successful read finds no winner and the target still qualifies. The
store may retry the transaction. Keep callbacks database-only and defer success notifications
until receipt confirmation.


## Interfaces and Dependencies

Add public types and functions to `Keiro.Workflow.Awakeable`. The following signatures show the
intended division of responsibility. `ReviewedAwakeable` holds name, id, incarnation,
generation, label and awakeable id. `WakeCandidate` carries that target, encoded result and
prospective event id. The application closes over its operation key and authenticated input.
The first callback checks eligibility and writes the provisional receipt. The second checks any
time-sensitive condition just before return. Callbacks should veto with `Left`. Keiro
condemns on veto. The caller must handle silent rollback even if both return `Right`.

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
and journal conflict from those reasons. The prepared action returns a provisional event id
only after all fresh writes and the final check succeed. Even a successful `runTransaction`
return requires M2's separate receipt confirmation. The test application owns that read
and reports won, replayed, lost, conflicting key, refused or unconfirmed. An unconfirmed
outcome cannot authorize a success response or supply the timer's event id.

Use the existing `Hasql.Transaction` library interface and the `Kiroku.Store.Transaction` API
from `mori://shinzui/kiroku/packages/kiroku-store`. Keep private helpers in the existing
workflow modules and preserve ordinary APIs. No new package, external service,
application-specific table in Keiro or separate publication worker is required.

Revision 2026-12-27. Applied review findings to prevent stale collection, silent rollback
and skipped index writes from producing a false win. Specified both timer retirement orders
and corrected the migration check to use `--manifest`.
