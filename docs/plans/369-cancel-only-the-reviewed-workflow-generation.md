---
id: 369
slug: cancel-only-the-reviewed-workflow-generation
title: "Cancel only the reviewed workflow generation"
kind: exec-plan
created_at: 2026-12-27T20:19:55Z
intention: "intention_01mawjg8h0e7yb4r2220rn4zxh"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-27T20:19:55Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T22:55:30Z
      verdict: "changes-requested"
      note: "Require collection fencing, handle registration after a root cancellation, validate the parent result step and report only winning resume failures."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T23:28:50Z
      mode: "update"
      note: "Require collection reservations, guard late registration, check the canonical result step and tie resume failure reporting to committed markers."
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T23:38:10Z
      mode: "implement"
      note: "Implement reviewed cancellation, exclusive collection claims, durable receipts and PostgreSQL race coverage."
---

# Cancel only the reviewed workflow generation

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

An application can show someone a workflow, save exactly what they reviewed, and cancel
only that execution. If the workflow or its linked parent rotates before confirmation,
the caller learns that the review is stale. If the database commits and the reply is
lost, the caller can prove which command won by submitting the same request again.

This implements [IR-77](../improvement-requests/cancel-only-the-reviewed-workflow-generation.md)
for `mori://shinzui/shikigami/plans/171-control-agent-work-through-attributed-commands-and-durable-receipts`.
Keep `cancelWorkflow` for callers who deliberately follow the current generation.
The application still decides who may cancel, which descendants to include, how to
control new admissions and how to coordinate multiple requests. This plan adds a
library operation for one target. It leaves CLI and HTTP behavior unchanged.


## Progress

- [x] 2026-12-27. Milestone 1. All 48 migration and three focused PostgreSQL examples passed, including populated lock-timeout retry and failed cleanup recovery. Preview distinguishes replacements at generation zero, excludes collection in progress and verifies the step the parent awaits.
- [x] 2026-12-27. Milestone 2. Eight focused examples passed, including both observed spawn orders, resumption and receipt replay after replacement. Top-level cancellation stops only the reviewed execution, handles concurrent child registration and recovers its receipt after restart.
- [x] 2026-12-27. Milestone 3. All 52 focused examples passed, including forced and simultaneous lifecycle winners, resume metrics, stopped parents, rotation, overlapping collection and injected rollback. Linked cancellation, parent delivery, receipts and resume failure reporting agree with the lifecycle winner under contention.
- [x] 2026-12-27. Milestone 4. Published the caller example, rollout and recovery instructions, and updated ADR-27. All 920 library examples and 48 migration examples passed. Strict ADR, user guide and improvement request validation passed. With Z3 4.16.0 available, `nix develop -c just verify` exited successfully.


## Surprises & Discoveries

2026-12-27. `deleteWorkflow` in `keiro/src/Keiro/Workflow/Gc.hs` deletes each
journal stream before its final transaction removes the index, links and instance.
A completed parent can still look intact after its journal has gone. Delivering an
ordinary result at that point could recreate the stream.

2026-12-27. `spawnChild` inserts a running link before its instance upsert, which
leaves a terminal instance unchanged. Serializing those writes behind cancellation
alone would still let a parent wait forever on a cancelled child.


## Decision Log

2026-12-27. Keep a Keiro-owned receipt in the cancellation transaction. A deterministic
journal event ID identifies a step. Every caller trying to cancel that generation
would derive the same ID. A separate operation key lets a caller prove ownership
without changing replay data or exposing an application transaction to the append path.

2026-12-27. Bind the link, parent incarnation, parent generation and awaited step at
preview. A child link outlives journal rotation. Resolving the parent again at delivery
could publish an unreviewed result even when the child itself has not changed.

2026-12-27. Require the collection reservation shared with Plan 372 before
enabling reviewed cancellation. The reservation protects both sides of a link
across the collector's separate commits. Keep receipt lookup first so a retry
can recover a historical decision throughout cleanup.

2026-12-27. When root cancellation wins, refuse a subsequent new running link
to that terminal instance. Preserve reattachment to an existing link because
its recorded result may still be needed on replay.


2026-12-27. Adopt Plan 372’s exclusive collector claim in migration 0036.
A reservation bit alone lets a concurrent pass repeat a live deletion by name
after another collector removes the row and somebody reuses the stream.
Release the owner after a definitive failure. Preserve an uncertain claim until
operators drain the fleet and verify the original deletion has stopped.

## Outcomes & Retrospective

The PostgreSQL group proves that the request which won can be recovered
without a second preview, including while a parent is partially collected.
An uncommitted wake or receipt leaves both journals untouched. The existing
follow-current API still advances to the successor when rotation wins.
The migration suite covers a fresh installation, populated upgrade, lock
timeout and retry. The 52 reviewed cancellation cases cover historical
evidence, busy rows, collection races and failure reporting. The CLI and
HTTP interfaces remain unchanged.

The receipt belongs to the operation and survives workflow collection.
It has no automatic expiry. Migration 0036 also gives each collector an
exclusive claim so a delayed pass cannot erase a replacement. An uncertain
claim requires operator recovery. The [migration guide](../user/migrations.md)
documents the exclusive table lock, the coordinated worker upgrade and how
to check that a deletion has stopped before releasing its claim.


## Context and Orientation

A name and ID identify a logical workflow. An **incarnation** is the lifetime of one
row in `keiro.keiro_workflows`, including all its rotations. Collection followed by
recreation can reuse the same name, ID and generation zero. A **generation** is one
numbered segment of that workflow's append-only history, called its journal.
`rotateGeneration` in `keiro/src/Keiro/Workflow.hs` commits the old generation's
`WorkflowContinuedAsNew` marker and the next generation's seed together.
`keiro/src/Keiro/Workflow/Schema.hs` indexes each recorded step by name, ID,
generation and step name. Its `currentGenerationTx` reads the largest retained step
generation and defaults to zero. A missing instance and a new child with no steps
can both give zero.

[Plan 205](205-add-workflow-listing-top-level-cancellation-and-lease-release-operator-apis.md)
introduced `cancelWorkflow` in `keiro/src/Keiro/Workflow/Instance.hs`. It can recognize
a workflow from retained steps, retries after a rotation and can recurse when a
child transition loses. At `d004ceb4` a disposable PostgreSQL check read generation
zero with `lookupInstance`, ran `continueAsNew`, then called `cancelWorkflow` twice.
Both a top-level target and a child spawned by a suspended parent gave these results.

```text
first call      WorkflowCancelRecorded
retry           WorkflowAlreadyTerminal WfCancelled
cancel marker   generation 0 absent, generation 1 present
linked only     ChildCancelled, parent result {"cancelled":true}
```

This is expected for that API. A preflight read cannot constrain its later append,
and the second answer could equally follow somebody else's cancellation. Keep this
case as a compatibility control alongside the new stale result.

`prepareJournalAppend` in `keiro/src/Keiro/Workflow/Journal.hs` prepares an event
before returning a database transaction. Lifecycle markers take a transaction-scoped
PostgreSQL advisory lock (a mutually agreed key held through commit or rollback)
and then the step lock. An ordinary result takes only its step lock. The append,
step index and instance summary maintained by
`keiro/src/Keiro/Workflow/Instance/Schema.hs` commit together.
[ADR-27](../adr/0027-workflow-lifecycle-markers-are-append-only-and-first-writer-wins.md)
gives completion, failure, cancellation and rotation one winner.
[ADR-8](../adr/0008-workflow-failure-history-is-immutable-and-derived-terminal-state-is-revivable.md)
allows a failed instance to be revived by removing the derived failure marker.
Use current state and the index for arbitration. Old failure events remain in history.
[ADR-24](../adr/0024-deterministic-ids-hash-utf-8-seed-bytes-and-are-frozen-replay-identity.md)
freezes the event ID derivation. Leave the codec and ID seeds unchanged.

`spawnChild` in `keiro/src/Keiro/Workflow/Child.hs` registers a link and upserts
the child's instance. The link in `keiro/src/Keiro/Workflow/Child/Schema.hs` stores
the parent coordinates, result step and child status. A **wake** records a result
that a waiting parent can consume and makes it discoverable again.
`awaitChild` derives its key from `childResultStepName childWid`, which yields
`child:<childId>:result`. The database stores `await_step` as unrestricted text.
Agreement between two reads of that column alone cannot prove delivery.
`ensureChildCancelled` in `keiro/src/Keiro/Workflow/Child/Cancel.hs` resolves both
generations before its transaction and supports repair of older cancellations.
[ADR-6](../adr/0006-workflow-wake-source-rows-govern-exposure-and-terminal-races.md)
makes the link authoritative even when a stopped parent refuses delivery.
[ADR-23](../adr/0023-workflow-discovery-is-exact-and-the-instance-row-is-the-complete-wake-ledger.md)
requires successful delivery to update the parent in the same transaction.
[ADR-59](../adr/0059-durable-trace-correlation-preserves-replay-and-exact-wake-identity.md)
preserves the exact wake step for tracing. Use the ordinary append path for delivery.

[ADR-70](../adr/0070-stored-data-in-a-retired-format-is-counted-parked-and-reported.md)
and [Plan 365](365-prevent-two-workflow-identities-from-sharing-one-journal-stream.md)
separate ambiguous stored coordinates and shared journals from safe replay.
Use `keiro/src/Keiro/Workflow/Identity.hs` and the instance's `stream_share` flag.
[ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md)
keeps workflow SQL inside Keiro and event storage behind the store API.
[ADR-9](../adr/0009-keiro-owns-live-schema-verification-under-pg-migrate.md)
requires both migration history and the live PostgreSQL 18 schema to match.


## Plan of Work

### Milestone 1. Capture a review that survives a round trip

Add `previewWorkflowCancellation` and the types below to the public surface of
`keiro/src/Keiro/Workflow/Instance.hs`, re-exporting them beside `cancelWorkflow`
in `keiro/src/Keiro/Workflow.hs`. Put private queries and receipt handling in a new
`keiro/src/Keiro/Workflow/ReviewedCancel.hs`. Keep its imports below the public
instance module to avoid a cycle. Register it in `keiro/keiro.cabal`. Use one
statement with left joins from the target to its optional child link and parent.
Read a consistent view without reserving the target. Include a link even if the
parent row is gone so an orphan cannot look like a top-level workflow.

Share instance identity with [IR-76](../improvement-requests/guard-application-transactions-against-workflow-generation-changes.md)
and [Plan 372](372-guard-application-transactions-against-workflow-generation-changes.md).
Check what has landed before allocating a migration. Reuse the same
`WorkflowExpectation` value (name and ID, generation as `Int32`, incarnation as
a UUID, a 128-bit identifier) if available. The read guard takes row locks that
cannot safely precede journal appends. Share the identity, keeping the write
protocol below independent. Reuse the shared columns and collection protocol
where present. Add any missing columns to `keiro.keiro_workflows` with
`incarnation uuid NOT NULL DEFAULT gen_random_uuid()` and
`gc_started boolean NOT NULL DEFAULT false`, with a nullable `gc_owner uuid`. Implement the reservation below
if it has not landed with Plan 372. Give every existing
and future row a fresh incarnation. Keep it unchanged on updates, claims,
rotation and resurrection. Ordinary upserts must never reset either column.

In `keiro/src/Keiro/Workflow/Gc.hs`, privately carry each candidate's incarnation.
Before deleting even a snapshot, lock the instance for update, recheck that
incarnation and the full eligibility query, set `gc_started`, claim a fresh `gc_owner` and commit. Exclude claimed rows before the batch limit. Skip
replaced or ineligible candidates. Keep the flag set on partial failure so a
later collection pass can resume. Before final cleanup lock and verify the same
reserved incarnation again and qualify its deletion by incarnation and owner. Preserve
the existing shared-stream exclusions. Require `NOT gc_started` in
`reviveFailedInstanceStmt` in `keiro/src/Keiro/Workflow/Instance.hs` so revival
cannot expose a partially collected journal.

Refuse preview with `CollectionStarted` if either side is reserved. For a
linked child require the stored step to equal `childResultStepName childWid`
or refuse with inconsistent evidence. Move that pure function to
`keiro/src/Keiro/Workflow/Types.hs` and re-export it from the child module
so preview, spawn and await share one definition without an import cycle.
Reject both nonzero `stream_share` values and ambiguous stored identities on
either side without parking or repairing anything. Exercise the defaults through
both the claim insert and the normal append upsert. Keep the existing
`WorkflowInstanceRow` and inspection format source compatible by selecting the
token separately. The general application transaction guard is outside IR-77.

Add a native migration after the current tip of `keiro-migrations/migrations/manifest`
(currently `0035.sql`, so use `keiro-migrations/migrations/0036.sql` if still free).
Follow the local lock timeout in `keiro-migrations/migrations/0035.sql`. Include
the receipt table specified below. Keep the table independent of workflow deletion.
Update `keiro-migrations/migrations.native.lock`, the ordered inventories, embedded
body count, handshake, rerun, concurrency and upgrade totals in
`keiro-migrations/test/Main.hs` (35 Keiro and 52 combined before this work).
Keep historical upgrade prefixes fixed. Regenerate
`keiro-migrations/expected-schema/native/keiro-v18.txt`. Verify a populated upgrade,
fresh installation and retry after lock timeout. Budget an exclusive table lock and
a possible rewrite to assign per-row values. Rehearse on a restored copy before
applying to a busy store.

Create `keiro/test/ReviewedCancellationSpec.hs`, register it under `keiro-test` in
`keiro/keiro.cabal` and call its `spec fixture` from `keiro/test/Main.hs` beside
`WorkflowContinuationSpec.spec`. Use the group name `reviewed cancellation`.
The first proof is a caller using only exports to preview a root and a freshly
spawned zero-step child, encode each review, decode it and compare all fields.
Show that rotation changes only the generation of the rotating identity, deletion
and recreation change its incarnation, and missing rows with retained steps,
reserved rows and malformed link steps yield no usable preview. Prove that
revival before reservation prevents collection and reservation first prevents
revival. Run the migration and focused tests in Concrete Steps.


### Milestone 2. Commit a top-level cancellation with its receipt

Implement `cancelReviewedWorkflow` for a top-level review. Until milestone 3,
refuse linked input explicitly. Prepare `WorkflowCancelled` with the supplied
generation and one timestamp outside the transaction. Execute the following
protocol inside one `runTransaction` at Read Committed, where each statement
sees commits made before that statement starts. The transaction can be retried.
Keep application callbacks, external effects and generation selection out of it.

First serialize identical operation keys with a transaction advisory lock in a
dedicated cancellation namespace. Look up the exact UUID in a separate statement
after taking the lock. An existing receipt with equal command fields returns
`Replayed` with that original receipt, even after collection. Any different field
returns `KeyConflict` without exposing the previous receipt. Compare typed fields
including every optional parent field and attribution. Never compare the newly
prepared timestamp. A different UUID starts a separate attempt.

Take the same generation lifecycle lock as `prepareJournalAppendWithMetadata`.
Factor the derivation into a common internal helper if necessary. Implement the
root lock order in milestone 3 now, including the registration lock on both
paths. Read the exact instance and link again after waiting. Use the actual
row as proof of existence.
Return `Missing` for an absent target and `Stale` for replacement, generation
change, collection reservation, a newly present link or a continued-as-new
marker, even when the successor has terminated.
Reject unsafe identities and inconsistent evidence. For the same execution,
map the current completion, failure or cancellation winner to `AlreadyTerminal`.
A runnable or suspended instance with no lifecycle marker is eligible.

In `keiro/src/Keiro/Workflow/Child/Schema.hs`, share the registration lock and
decision between `registerChildTx` and a result-returning helper for
`spawnChild`. After acquiring the lock in a separate statement, check for an
existing link first and retain its idempotent behavior. For a new link, read
the target instance again. A terminal or collecting instance must receive no
running link. Preserve registration for a new child with no instance. Keep the
existing unit-returning wrapper source compatible. In `spawnChild` skip the
upsert on refusal and raise `WorkflowJournalAppendError` with the reason inside
the spawn step's action, before recording success or returning a handle.

Factor the private prepared append in `keiro/src/Keiro/Workflow/Journal.hs`
so its instance write can be supplied by the checked path. Reuse the existing
encoding, locks, conflict handling and step indexing. For this cancellation
use a conditional update in `keiro/src/Keiro/Workflow/Instance/Schema.hs`
after the store append. Match name, ID, incarnation, generation, safe ownership,
`NOT gc_started` and running or suspended status. Apply the normal cancelled
summary, completion time and trace clearing. Require exactly one returned row.
If no row matches, roll back and classify the original target again. This
prevents the usual insert-or-update operation from recreating a missing row.
Share this private facility with [Plan 371](371-resolve-a-pending-awakeable-under-its-reviewed-workflow-guard.md)
if it already exists. Keep ordinary append callers unchanged.

Run the prepared append without any fallback to `cancelWorkflow`. Only a fresh
`JournalAppended` may lead to a new receipt. Map `JournalAlreadyPresent` to
existing cancellation and `JournalRefusedTerminal` by the actual marker.
Treat unexpected parked or unknown states as refusals. Propagate storage and
encoding errors through the existing error paths. For a conflict returned as a
value, use `Tx.condemn` to force rollback before surfacing the error. Insert the
receipt last, returning `Accepted` only after commit. Unexpected insert failure
must roll back the marker, summary and index. Never turn a rolled-back result
into an acceptance. Ordinary refusals do not reserve a key or write a receipt.

Run the focused group. Require a generation-zero success, exact retry through a
new store, a different key observing cancellation, and stale refusal after a real
rotation. Prove both registration orders in AC-1. Verify the workflow returns
`Cancelled` on resumption and any step already in flight retains its existing
right to finish. This proves the public request and recovery path before
adding parent delivery.


### Milestone 3. Keep the child transition and parent delivery together

Prepare both the child cancellation and a parent `StepRecorded` at the reviewed
generations. Use `childResultStepName childWid` and the existing JSON envelope
`{"cancelled":true}`. Share preparation with `keiro/src/Keiro/Workflow/Child/Cancel.hs`
where practical. Do not call `ensureChildCancelled` from the checked path. It owns
its own transaction and can repair prior effects. A new command cannot claim a repair.

Use the following ordering for both shapes of request. After the operation key,
take the target and, when present, parent lifecycle locks in one deterministic order
by exact name, ID and generation, deduplicated. Reject a self-link. Protect the
presence or absence of the child link with a transaction advisory lock by child
name and ID, also acquired in `registerChildTx` before insertion. A row lock alone
cannot protect an absent link. Take the target cancellation step lock, then the
parent result step lock when linked, using `workflowStepLockKey`. Acquire the
locks in separate statements before reading the protected state. The existing
append helper can reacquire its own locks in this transaction.

Re-read both instances, the child link and current markers. If a root gained a
link, a child lost or changed its link, either side entered collection or the
expected parent disappeared, changed incarnation or rotated, return `Stale`
before publishing anything. Never downgrade an orphan to a root. Require the
recorded parent coordinates. Compare the stored step with the reviewed step
and independently with the derived key. A changed step is stale. Matching
noncanonical steps are inconsistent evidence. Check the target winner before
requiring a running link. Completion can commit before its separate link update.
Use the terminal link as evidence too when the marker is absent. Conflicting
terminal evidence must fail closed and be reported as inconsistent.

Preserve the store's write order. A journal append takes the store-wide append
lock before updating the instance. Holding an exclusive instance lock and then
waiting to append can deadlock against an ordinary step. Under the lifecycle
locks make an initial comparison, then run the child append and require
`markChildCancelledTx` to transition exactly the matching running link. With
the link locked, check its coordinates again. Run the parent append only for
that winner. Use the same conditional instance writer for a fresh parent
wake, matching the reviewed parent and `NOT gc_started` and applying ordinary
running bookkeeping, including the trace hint. Preserve a completed parent's
terminal summary. For an unchanged parent (including refused delivery, an
existing result or a completed parent), take a fresh locking read after the
last append and verify the parent identity, generation and `NOT gc_started`
through commit. If collection won during the append, roll back both appends
and return stale. Avoid waiting on a collector that holds the parent row and
needs the child link for final cleanup. Use `FOR SHARE SKIP LOCKED` for this
last read. On an empty result roll back, then recheck the parent in a separate
transaction without holding the link. Return stale for a missing, changed or
reserved parent. For a busy parent wait for a shared lock there, release it
and retry the original request from receipt lookup. The conditional updates
already hold the rows they changed. Recheck the link or its absence before
inserting the receipt, even for a root.
Condemn the entire transaction on any mismatch, lost link transition or
append conflict, rolling back even a newly inserted instance. Classify a lost
transition from fresh evidence against the original review after rollback.
Never redirect the request to new coordinates.

A parent that has itself rotated is stale. A still-matching parent whose own
failure or cancellation marker refuses ordinary steps keeps its terminal state.
Commit the child's cancellation with a receipt recording withheld delivery as
required by ADR-6. Follow the ordinary step rules for a completed parent. A
previously indexed result is acceptable only if it is the exact cancellation
envelope for this link. Record that delivery was already present. A different
payload or an unexpected refusal rolls everything back. A fresh wake must make
a suspended parent runnable and replay through `awaitChild` as
`WorkflowChildCancelled`. No descendant is cancelled implicitly.

Exercise the other writers. In `keiro/src/Keiro/Workflow/Resume.hs`,
`appendFailedChildAndWakeParent` currently proceeds to the link update and
parent append even if the child append was refused. Gate those writes on the
child failure actually winning. Preserve legitimate repairs using stored evidence.
Distinguish refusal of the child marker from refusal of the parent's wake.

Return the child marker outcome to `handleAttempt` after commit. For a root,
replace the outcome-discarding `appendJournalEntryTraced` call at the retry
limit with `appendJournalTraced` at the resolved generation. Preserve tracing
and propagate append conflicts on both paths. Only a fresh committed failure
marker emits `ResumeWorkflowMarkedFailed`, calls `recordWorkflowFailed` and
increments `ResumeSummary.failed`, even when parent delivery was withheld.
On refusal or replay keep the crash log and count the re-invocation in
`resumed`. Count `advanced` once if this invocation committed a fresh append,
including an earlier step, and never for another writer's marker.

Check `childCompletionHookWithMetadata` in `keiro/src/Keiro/Workflow/Child.hs` and
the original child cancellation helper for the same losing-writer problem.
Keep their existing valid retry and repair paths. Prove the fix with the real
resume failure and child completion paths, including a failure that arrives
after cancellation while delivery to a stopped parent was withheld.

Run the focused group. Require one child lifecycle outcome and the matching
link and parent payload after each race. Rotate only the parent while the child
remains at generation zero and demonstrate that both journals stay unchanged
by the refused command.


### Milestone 4. Prove recovery and publish the contract

Complete the tests in Validation and Acceptance. In `docs/user/durable-workflows.md`
show how to preview, persist a request before sending, submit, retry unchanged
after a lost reply and obtain a fresh review after staleness. Explain when to
choose the existing follow-current API, what a withheld wake means and how to
retain receipts. Explain refusal of a late spawn and how an existing link
remains replayable. Document the migration lock, collector upgrade and rollout
in `docs/user/migrations.md`.
Update the guides' timestamps and `docs/user/log.md`, then
`keiro/CHANGELOG.md` and `keiro-migrations/CHANGELOG.md`. Extend ADR-27
with the two cancellation policies, the ordering and the receipt lifetime.
Follow `agents/skills/exec-plan/ADR.md`, maintain `docs/adr/log.md` and run the
checks below. Keep the request proposed until its acceptance evidence exists.
Record results here and review the decisions for any remaining durable lessons.


## Concrete Steps

Run commands at the repository root. Begin by checking the migration tip and
current shared identity work. Confirm the existing cancellation tests pass.

```bash
tail -3 keiro-migrations/migrations/manifest
rg -n 'incarnation|gc_started|__keiro_lifecycle__' keiro/src/Keiro/Workflow keiro-migrations/migrations
nix develop -c cabal test keiro:keiro-test --test-options='--match "cancels suspended and linked-child workflows"'
```

After adding the migration filename to the manifest, run the following. Copy
the checksum line into the native lock file once. Regenerate only the native
snapshot, then run the migration tests with regeneration disabled.

```bash
(cd keiro-migrations/migrations && shasum -a 256 "$(tail -1 manifest)")
KEIRO_REGENERATE_EXPECTED_SCHEMA=1 nix develop -c cabal test keiro-migrations:keiro-migrations-test --test-options='--match "checked-in snapshot"'
git diff -- keiro-migrations/expected-schema/native/keiro-v18.txt
nix develop -c cabal test keiro-migrations:keiro-migrations-test --test-show-details=direct
```

Run this group after each milestone. Require the named examples to execute.
A zero-example run is a selection error.

```bash
nix develop -c cabal test keiro:keiro-test --test-show-details=direct --test-options='--match "reviewed cancellation"'
```

At the final boundary, run the full library suite and repository checks. The
Nix shell supplies PostgreSQL for the disposable tests. Verify the Z3 solver
before the full check exercises symbolic tests.

```bash
nix develop -c cabal test keiro:keiro-test --test-show-details=direct
nix develop -c just adr-validate user-documentation-validate
nix develop -c okf validate docs/improvement-requests --strict --profile mori/improvement-requests-profile.dhall --profile-enforce --log-enforce
nix develop -c z3 --version
nix develop -c just verify
git diff --check
```

Expect a Z3 version, zero failures, no pending examples for this work, a clean
whitespace check and exit status zero. Typical Cabal summaries include these lines.

```text
Test suite keiro-migrations-test: PASS
Test suite keiro-test: PASS
```


## Validation and Acceptance

Use the PostgreSQL fixtures in `keiro-test-support/src/Keiro/Test/Postgres.hs`.
Use `withFreshResourceStoresSameDatabaseWithConnection` for competing writers
and an independent observer. `withFreshStores2` creates separate databases.
For a reproducible append race, install a test-only trigger in the clone on
insertion of the chosen lifecycle step. Have it wait on an advisory lock held
by the observer. Start rotation, observe the blocked insert, submit the reviewed
request, confirm the second writer is waiting, then release rotation. Reverse
the order to make cancellation win. Use bounded waits, inspect blockers with
`pg_blocking_pids`, release barriers on error and join both writers. Do not
infer ordering from sleeps. Read the committed generation streams through the
store API and compare them with `stepExists`, `lookupStepResult`, `lookupInstance`,
`lookupChild` and the returned receipts.

**AC-1.** For a root, a child and the parent alone, rotate after preview and
repeat with rotation paused at append. Each losing review returns `Stale`.
Verify no cancellation marker in either generation, no link mutation, no
parent result on either generation, no changed parent discovery state and no
receipt. Compare with the state produced by rotation alone. When target
cancellation wins first, rotation leaves no next seed. Also remove and recreate
each side with the same names, IDs and generation zero and change the link.
Change the await step after preview to an unrelated unused key and require
`Stale` with neither key written. Seed the bad key before preview too and
require inconsistent evidence. Check absence with and without retained steps,
shared journals and unsafe stored identities.
None may cause a replacement, parked cancellation or accidental wake.

Race a real `spawnChild` against reviewed root cancellation. Pause the link
insert first and prove registration commits, the review becomes stale and
the child stays runnable without a receipt. Reverse the order by pausing
the cancellation marker first. The waiting spawn must fail without a link,
spawn step or result. Verify one cancelled instance, marker and receipt.
Separately reattach to an already linked terminal child and recover the
stored outcome without inserting a new link.

Preview a root that then fails and a running child whose parent completes.
For each terminal instance force final cleanup to fail with a test trigger
after stream deletion. Verify the reservation survives, preview refuses,
the old request is stale and the command leaves the stream absent, the link
unchanged and the receipt table empty.
Remove the fault and retry collection. In a fresh fixture pause a linked
cancellation after the child append and let collection reserve the completed
parent before delivery. Pause cleanup just after reservation so the row is
still present. Require stale refusal and full rollback. Reverse the order by
pausing receipt insertion and show reservation waits for the locked parent
through receipt commit. An exact retry must still recover the receipt during
partial cleanup and after deletion.

**AC-2.** Race completion, exhausted retry failure and two different cancellation
keys on roots and children. Force each writer to win in separate cases as well
as releasing all four together. Inspect every return value. For an unchanged
target there is exactly one winning marker, one matching status and at most one
accepted key. A losing new key reports the actual terminal state. A completed
child delivers the stored success envelope, a failed one the original reason,
and a cancelled one the cancellation envelope. Check the parent result count,
discovery and replay, including an already stopped parent. A changed generation
returns stale and an absent target returns missing. Include a failed and then
resurrected workflow so immutable failure history cannot block a valid later
cancellation. Keep the ordinary follow-current and historical repair tests green.

For both a root and a child set `maxAttempts` to one and block the resume
worker's `logEvent` hook at `ResumeWorkflowCrashed`. This places cancellation
after the crash record and before the failure append. Commit cancellation,
release the hook and inspect the pass summary, captured logs and the
`keiro.workflow.failed` counter. Follow the in-memory exporter and flush
example in `keiro/test/Main.hs` for `keiro.workflow.resumed`. With no earlier
fresh step expect one resume, zero advances, zero failures, no marked-failed
log and no failure counter increase. Repeat with failure winning and require
one advance, failure, log and counter increment, including when a stopped
parent refuses delivery. A repeated marker or repair must not count twice.

**AC-3.** Use `withFreshDatabase` and two successive `Store.withStore` scopes
on its connection string. Persist the serialized review, key and attribution.
Commit, discard the response and close the first store. In the second scope
retry from the persisted bytes without previewing again. Compare the returned
receipt with the committed row, including the original time and attribution.
Repeat after collection and replacement. No second append, child transition
or wake is allowed. Race identical requests and expect one acceptance and one
replay. Change each bound field independently under the winning key and expect
`KeyConflict`. Race the same key on two different targets and prove that only
one target changed. A different key cannot recover or claim the original receipt.

Force a receipt insert error with a temporary failing trigger, then force a
parent append failure after the child append. Verify from a separate connection
that all writes rolled back. Remove the fault and retry the exact request to
produce one acceptance. Include a conflicting existing parent result and check
that it is preserved. An infrastructure error never counts as a business outcome.


## Idempotence and Recovery

Keep the receipt for as long as its operation key can be retried. This plan
provides no automatic expiry. `keiro/src/Keiro/Workflow/Gc.hs` must leave receipts
alone. Store only a non-secret attribution reference. A caller keeps the
original request across ambiguous failures and retries with that key. After a
definitive stale result obtain a new review and key. An uncommitted attempt
leaves no key binding. A receipt proves a historical commit even if the
workflow has since disappeared.

Use disposable databases for fault injection. Back up the database, drain
writers and collectors and resolve earlier partial collections before the
schema upgrade. A lock timeout rolls back the migration.
Retry the same bytes after contention clears. Never edit applied migrations,
purge receipts or reset workflow history to recover. Deploy the migration
before enabling checked callers. Upgrade every collector, revival path, link
writer and resume worker before accepting reviews. Older collectors can delete
streams without reserving their instances. Never clear a reservation by hand.
If a rollback is needed, disable checked calls and keep the schema and
receipts intact. Use a schema-compatible build to
recover outstanding requests. Check live-schema verification before starting
an older binary.


## Interfaces and Dependencies

Use the existing effect and store dependencies in `keiro/keiro.cabal`. The
store transaction and prepared append API belong to
`mori://shinzui/kiroku/packages/kiroku-store`. Keep SQL confined to the Keiro
schema. The following proposed signatures belong in `Keiro.Workflow.Instance`.
Prefix the outcome constructors in Haskell to avoid clashes with existing
exports. The shorter terms in this plan describe those constructors.

```haskell
previewWorkflowCancellation ::
  (Store :> es) => WorkflowName -> WorkflowId ->
  Eff es (Either ReviewRefusal CancellationReview)

cancelReviewedWorkflow ::
  (IOE :> es, Store :> es) => CancellationRequest ->
  Eff es ReviewedCancellationOutcome

data ReviewedCancellationOutcome
  = CancellationAccepted CancellationReceipt
  | CancellationReplayed CancellationReceipt
  | CancellationKeyConflict
  | CancellationAlreadyTerminal WorkflowStatus
  | CancellationMissing
  | CancellationStale
  | CancellationUnsupported ReviewRefusal
```

A `CancellationReview` carries the target name, ID, incarnation UUID and
nonnegative generation, plus either explicit top-level ownership or the same
four coordinates for the parent and the exact await step. Provide a versioned
JSON encoding and checked decoder that reject malformed or incomplete shapes.
A review grants no authority. `ReviewRefusal` distinguishes a missing target,
unavailable parent, collection started, unsafe identity and inconsistent evidence. A
`CancellationRequest` binds the review, a caller-generated UUID unique across
this store's cancellation operations and a nonempty opaque attribution reference.
A `CancellationReceipt` includes the original request, recorded time, target
marker event ID and delivery outcome (no parent, delivered, already present or
withheld with reason). Return it only for acceptance and exact replay.

Create `keiro.keiro_workflow_cancellation_receipts` with the operation UUID as
primary key, typed request columns, timestamp, marker UUID and delivery fields.
Require the parent columns and await step to be all present or all absent.
Constrain generations to nonnegative integers and allow only the documented
delivery shapes. Use a unique constraint on the target name, ID, incarnation
and generation to prevent competing winners. Do not use the deterministic
event ID as that constraint because a later incarnation can reuse the same
coordinates. Use no cascading foreign key to collectible rows. No new dependency,
journal format, application table access or external service is required.


## Revision Notes

2026-12-27. Added exclusive collection ownership to the shared reservation to
close the overlap race identified during the review of Plan 372.

2026-12-27. Revised the protocol and PostgreSQL acceptance criteria to prevent
writes during partial collection, late running links, misdirected parent results
and false failure reports.
