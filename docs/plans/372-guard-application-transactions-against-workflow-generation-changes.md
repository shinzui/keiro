---
id: 372
slug: guard-application-transactions-against-workflow-generation-changes
title: "Guard application transactions against workflow generation changes"
kind: exec-plan
created_at: 2026-12-27T20:20:54Z
intention: "intention_01mawjgehreq0v2cst86empwq2"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-27T20:20:54Z
---

# Guard application transactions against workflow generation changes

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

An application can show an operator the runs affected by stopping new admissions to a
resource. Between review and confirmation, one run might start its next generation or be
collected and replaced under the same name and id. Today the application can commit the
stop and its receipt against an obsolete review. Give the owner one transaction in which
to check every reviewed run, inspect selected recorded steps and publish both writes.
If any check fails, the publication code never runs. If all pass, the checked identities
remain valid until commit or rollback.

This addresses [IR-76](../improvement-requests/guard-application-transactions-against-workflow-generation-changes.md)
for `mori://shinzui/shikigami/plans/171-control-agent-work-through-attributed-commands-and-durable-receipts`.
Its owner reviews up to 100 runs, checks first admission against creation time and reads
an ingest step at generation zero. The proof here is a small application in Keiro's
PostgreSQL tests. No consumer checkout is required.


## Progress

- [ ] Milestone 1. PostgreSQL assigns a stable identity to each instance lifetime, including upgraded rows, and distinguishes identical replacements.
- [ ] Milestone 2. The public transaction API protects an application receipt and effect for a complete bounded set, including during collection.
- [ ] Milestone 3. Real rotation, collection, rollback and overlapping-set races demonstrate the documented contract, and existing workflow checks pass.


## Surprises & Discoveries

2026-12-27. Verified the request at `d004ceb4`. In a disposable PostgreSQL 18.6
cluster with the repository's workflow table migrations, session A locked an application
row and ran the header and generation queries. Session B inserted a generation-one
step and updated the instance in one transaction. A still committed both application
writes. Removing the instance left the maximum step generation unchanged. Inserting,
deleting and reinserting a row within one transaction yielded identical public header
values because the timestamp defaults share the transaction clock.

```text
reviewed generation | committed instance generation | application effects
0                   | 1                             | 1
missing instance with retained steps -> 1
missing instance without steps       -> 0
```

A second SQL probe held `FOR SHARE` on the instance. Another shared reader succeeded,
an update and a delete each hit the probe's 150 ms lock timeout, and a competing
writer made `FOR SHARE SKIP LOCKED` return zero rows. A database-generated UUID
changed on reinsertion. These are SQL observations. The real Keiro operations and
their transaction boundaries still need the tests below.


## Decision Log

2026-12-27. Bind review to a database-assigned incarnation, meaning one continuous
lifetime of the instance row. Keep it through rotation and compare generation separately.
Creation time is useful to the admission policy but can repeat. Derived journal names,
deterministic event ids and the existing header cache key can also repeat.

2026-12-27. Use shared row locks in a single ordered pass and refuse a busy member.
The row is common to generation updates and deletion. This avoids taking a generation
lifecycle lock after an application lock and then waiting for a second workflow's
lifecycle writer. Start collection with a durable change on that same row because the
collector removes journal data in several transactions before the final delete.

2026-12-27. Support read-write Read Committed transactions and 1–100 distinct keys.
The consumer needs 100. Reject duplicates and larger or empty requests so a truncated
review can never silently authorize publication. Keep membership, authorization,
audit and command retries with the owner.


## Outcomes & Retrospective


## Context and Orientation

A workflow key is the exact pair `(WorkflowName, WorkflowId)`. A generation is the
integer for the current part of the workflow's history, starting at zero. The journal
records events for replay. Its step index stores the recorded result for each key,
generation and step name. The separate `keiro.keiro_workflows` row tracks the current
instance, including runnable state and leases. A terminal row still exists until
garbage collection (GC) removes it. An instance with no steps can be legitimate.

In `keiro/src/Keiro/Workflow/Instance.hs`, `lookupInstanceSession` runs an unlocked
query. `claimInstance` may initially insert a zero generation. In
`keiro/src/Keiro/Workflow/Schema.hs`, `currentGenerationTx` returns the maximum
retained step generation or zero. `lookupStepResultTx` takes id **before** name and
returns `Nothing` for an absent result and `Just Null` for recorded JSON null.
Neither observation reserves the instance. Keep all three operations compatible.

In `keiro/src/Keiro/Workflow.hs`, `rotateGeneration` commits the old generation's
`WorkflowContinuedAsNew` marker and the next generation's seed together.
`prepareJournalAppendWithMetadata` in `keiro/src/Keiro/Workflow/Journal.hs` takes
the generation lifecycle lock for markers, then the step lock, writes the journal
and index, and calls `upsertInstanceTx`. The insert-or-update in
`keiro/src/Keiro/Workflow/Instance/Schema.hs` keeps the greater generation. A row
lock that conflicts with that write prevents rotation from committing even if the
marker is already prepared. The guard must never acquire step or lifecycle locks
after obtaining instance locks.

In `keiro/src/Keiro/Workflow/Gc.hs`, `gcWorkflowsOnce` selects old terminal rows.
`deleteWorkflow` deletes snapshots and calls the store's `hardDeleteStream` per
generation before one final transaction removes steps, awakeables, child links,
sleep timers and the instance. A lock at that last delete alone leaves a window
for partial collection. The collector isolates failures and retries survivors.
`resurrectFailedWorkflow` in `keiro/src/Keiro/Workflow/Instance.hs` can also return
a failed row to running. Order both paths against the start of collection.

The following local architecture decisions constrain the work.
[ADR-27](../adr/0027-workflow-lifecycle-markers-are-append-only-and-first-writer-wins.md)
gives competing lifecycle markers a single winner. Preserve the existing lock sequence
and immutable history. [ADR-23](../adr/0023-workflow-discovery-is-exact-and-the-instance-row-is-the-complete-wake-ledger.md)
makes the instance row authoritative for discovery. Taking the guard must leave
status, timestamps, lease and wake hints alone.
[ADR-7](../adr/0007-workflow-sleep-timers-are-generation-owned-lifecycle-state.md)
keeps sleep cleanup with GC and allows missing-row recovery on the fire path.
[ADR-8](../adr/0008-workflow-failure-history-is-immutable-and-derived-terminal-state-is-revivable.md)
preserves failed history and permits revival of intact failed instances.
[ADR-9](../adr/0009-keiro-owns-live-schema-verification-under-pg-migrate.md) requires
both migration history and live PostgreSQL 18 schema checks.
[ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md)
leaves workflow SQL in Keiro, stream operations in the owning store library and
application tables with their owner.

[Plan 365](365-prevent-two-workflow-identities-from-sharing-one-journal-stream.md)
introduced `stream_share` in `keiro-migrations/migrations/0035.sql`. Values 1 and 2
mark both sides of an old journal-name collision. Refuse both, even if terminal.
Use `keiro/src/Keiro/Workflow/Identity.hs` for coordinate validation. Never split a
stream name to recover the pair. Batch inspection (IR-75) is separate.
Coordinate the shared columns with
[reviewed cancellation](369-cancel-only-the-reviewed-workflow-generation.md)
and [reviewed awakeable resolution](371-resolve-a-pending-awakeable-under-its-reviewed-workflow-guard.md).
Whichever lands first supplies the common incarnation. Those operations need their
own mutation protocols. They can hold lifecycle and store locks before updating a
row, so an owner holding this guard must never append to the store.


## Plan of Work

### Milestone 1. Give each instance a durable identity

Create `keiro-migrations/migrations/0036.sql` if 0035 is still the last entry. If
another migration landed, use the next free number consistently in the commands,
fixtures and inventories. Reuse an existing token with the same lifetime if one
has landed. A UUID is a 128-bit identifier. Generate a fresh random one in PostgreSQL
for every inserted row, including each existing row during upgrade. Use this migration
when neither column exists.

```sql
SELECT set_config('lock_timeout', '5s', true);
ALTER TABLE keiro.keiro_workflows
  ADD COLUMN incarnation uuid NOT NULL DEFAULT gen_random_uuid(),
  ADD COLUMN gc_started boolean NOT NULL DEFAULT false;
```

Keep both columns out of conflict-update assignments and ordinary header projections.
No new index is needed because the primary key finds the row first. Inspect
`ensureInstanceStmt`, both upserts, child creation and journal writes. Never pass an
old token on reinsertion. Keep deterministic event ids and stream names unchanged.
Account for the per-insert default on conflict, but add no SQL round trip to an
ordinary append. The volatile default rewrites the table under an exclusive lock.
The five seconds limit lock acquisition only. Budget space and downtime for the
rewrite and index rebuilds.

Append the filename to `keiro-migrations/migrations/manifest` and its checksum to
`keiro-migrations/migrations.native.lock`. Leave `keiro-migrations/migrations.lock`
and old SQL frozen. In `keiro-migrations/test/Main.hs` update `nativeMigrationFiles`,
the ordered plan ids, handshake, lint, concurrent-run and upgrade outcome counts.
Keep each historical starting prefix fixed, including the 0035 upgrade from 34.
Use the adjacent `withKeiroPg` and `migrationComponentFromEmbeddedSql` examples to
upgrade a populated 0035 database with two equal timestamps. Assert distinct tokens,
false collection flags and unchanged prior data. Repeat migration and an ordinary
conflict update, then delete and recreate a key with its old timestamps and generation.
Only the replacement changes token. Regenerate
`keiro-migrations/expected-schema/native/keiro-v18.txt` and inspect the diff.
The migration suite in Concrete Steps must pass on fresh and upgraded databases.

### Milestone 2. Hold the whole review through application publication

Expose `Keiro.Workflow.Guard` from `keiro/keiro.cabal` and implement it in
`keiro/src/Keiro/Workflow/Guard.hs`. Register `keiro/test/WorkflowGuardSpec.hs`
in that Cabal file and call `WorkflowGuardSpec.spec fixture` in `keiro/test/Main.hs`
beside `WorkflowStreamCollisionSpec.spec`. Start with a two-member application
test using `withFreshStore` as in `keiro/test/WorkflowStreamCollisionSpec.hs`.
Use the public interfaces below for all owner actions. Only fixture setup and
independent assertions may use private Keiro SQL.

Model an application with a root row, a membership table, a receipt keyed by command
id and an effect row recording that admissions stopped. In one transaction lock
the root, enumerate the two keys, obtain locked observations, inspect the selected
ingest step and save the reviewed expectations outside the transaction. In a new
transaction lock the same root, re-enumerate and compare exact membership, confirm
those saved expectations and read the step again before writing both rows. Check
creation against admission separately. Persist the UUID in the review alongside the
key and generation. A consumer currently comparing only creation time and generation
must extend its saved review. Exercise a changed second member immediately and require
zero writes. This is the first integration check before expanding the test matrix.

Share one internal acquisition function between preview and confirmation. Bound
the input spine by inspecting at most 101 entries, then validate each coordinate,
including its UTF-8 byte length, before encoding SQL parameters. Use the existing
`mkWorkflowIdentity` and `storedIdentityProblem` checks, refuse embedded zero bytes,
and cap each component at 512 bytes. This is a guard input bound, independent of
the store's limit on the complete stream name. Count bytes on a bounded prefix
after rejecting more than 512 characters. Refuse every repeated pair, even identical
expectations. Reject negative generations. Preserve key boundaries and spelling.
Sort the pairs by Haskell `Ord` on name then id. Never sort by a concatenated name,
a database locale or a token.

After structural checks, query `current_setting('transaction_isolation')` and
`current_setting('transaction_read_only')`. Require `read committed` and `off`.
Read Committed gives each statement a fresh committed view. Reject other modes
before attempting row locks, including Repeatable Read and Serializable, where
an earlier statement may already have established an older view. Never alter the
owner's settings. In sorted order issue a parameterized point statement per key.

```sql
SELECT workflow_name, workflow_id, generation, incarnation,
       created_at, stream_share, gc_started
FROM keiro.keiro_workflows
WHERE workflow_name = $1 AND workflow_id = $2
FOR SHARE SKIP LOCKED
```

A shared lock permits overlapping guards but conflicts with even a non-key update
and with deletion. `SKIP LOCKED` returns no row for an incompatible row lock. Treat
an absent result as `Unavailable`, covering missing and busy alike. Never continue
with a subset. Check the returned pair exactly, reject marked or collecting rows,
and compare the actual UUID and generation with the supplied expectations. Use a
separate statement after locking for the step index. Require `currentGenerationTx`
to agree with the locked generation, and reject a current generation that already
has `continuedAsNewStepName` or a positive generation missing `continueSeedStepName`.
Use the indexed SQL pattern of `stepExistsStmt` in
`keiro/src/Keiro/Workflow/Schema.hs` inside the guard transaction without
loading seed payloads. The public `stepExists` opens a different transaction.
A real zero-step row at generation zero is valid. A missing
row with any amount of retained history is unavailable. Valid terminal rows can be
reviewed until collection starts. No workflow status transition is part of the check.

Return a refusal for the first failing key in sorted order. On success return
the full keyed map and, for confirmation, run the owner continuation once per
transaction attempt. Supply selected step access through a helper using the locked
coordinates and `lookupStepResultTx`. Locks survive the return from the helper and
the continuation. A typed refusal skips the continuation and leaves the transaction
under owner control. Earlier locks persist until transaction end. Do no provisional
publication outside the continuation. The owner can record a refusal or use
`Tx.condemn` to roll back all earlier work. SQL errors must propagate. Do not swallow
a timeout, retry a subset or run an inner transaction.

Close the GC window in `keiro/src/Keiro/Workflow/Gc.hs`. Keep the public candidate
and preview shape. Use a private projection including the incarnation for actual
collection. Before touching any snapshot, stream or step, in a short transaction
lock the exact candidate row for update, recheck incarnation and the existing
eligibility predicate including cutoff, parent and stream-sharing exclusions,
and set `gc_started` true. Commit this reservation before starting the existing
cleanup. A prior shared guard delays this first write. Once reserved, the instance
is unavailable even to a fresh preview. Absent, replaced or newly ineligible rows
must cause no deletion. Preserve the representative-last and duplicate-without-stream
rules. At final cleanup lock and verify the same reserved incarnation again before
deleting any related rows, and qualify the final delete by that identity. Keep
`deleted` truthful when a candidate disappears.

Keep the marker on partial failure. Retry already marked terminal survivors in
subsequent GC passes using the existing idempotent cleanup. In
`keiro/src/Keiro/Workflow/Instance.hs` require `NOT gc_started` in
`reviveFailedInstanceStmt` so a partially erased failed workflow cannot re-enter
execution. If revival wins first the eligibility recheck skips it. If collection
wins, use the existing unsuccessful conditional revival path without deleting its
failure marker. Verify both orders and a failed cleanup followed by retry. Keep
all ordinary claim, journal, suspension and wake paths free of guard queries.

Complete this milestone when the focused suite demonstrates the owner transaction,
the refusal matrix below, stable tokens through normal writes and rotation,
and refusal throughout partial GC. Check that a bare successful guard with no owner
writes leaves the full header, journal version, step rows, wake hints and leases
unchanged.


### Milestone 3. Prove the transaction boundary under contention

Use `withFreshResourceStoresSameDatabaseWithConnection` and the helpers in
`keiro/test/GuardedCatalogSpec.hs`. Use separate connections for the owner, the
contender and an observer. Have the observer hold an unrelated test advisory lock.
After confirmation returns, but inside the owner transaction, set a local application
name and request that test lock with `Tx.sql`. This deliberately pauses after the
successful check and both staged writes. Wait for the named session to block via
`pg_stat_activity`. Verify from the observer that neither application row is visible.

On another connection run a real `runWorkflow` that calls `continueAsNew` on an
existing generation-zero instance. Use the rotation example in `keiro/test/Main.hs`
and arrange the continuation without an unrelated initial step write. In a separate
case run `gcWorkflowsOnce` against an eligible completed instance. Poll
`pg_blocking_pids` to prove the owner blocks the contender. While blocked verify the
old generation, selected fact and existing stream are intact and GC has not reserved
the row. Release the test lock and let the owner commit, then repeat each case with
`Tx.condemn`. Wait for both workers and inspect committed state independently.
Use bracketed cleanup, bounded waits and the non-retrying transaction runner for
race assertions. A delay or an unfinished thread alone does not prove blocking.

Also commit each competing operation before confirmation, recreate a collected
instance, and hold an incompatible update open on the last member. The first cases
refuse the old review. The busy row must refuse without waiting for its release.
Run two shared guards from different roots over `[a,b,c]` and `[c,b]` simultaneously.
Pause the first and show the second can finish. An unrelated workflow must still
advance. Check that commit and rollback both release every lock on pooled connections.

Document the call sequence, limits, isolation, timeouts, refusal handling and a
working two-member example in `docs/user/durable-workflows.md`. Document the
upgrade and GC recovery in `docs/user/migrations.md`. Update their timestamps
and `docs/user/log.md`, plus `keiro/CHANGELOG.md` and `keiro-migrations/CHANGELOG.md`.
Record the durable lock order, incarnation lifetime and collection boundary in
`docs/adr/` following `agents/skills/exec-plan/ADR.md`. Read and type-check
`docs/adr/profile.dhall` first. Preserve existing handles or allocate a new one
with the commands below. Update `docs/adr/log.md` for each revised timestamp.
Before closing the plan, distill lasting decisions from its living sections,
record the acceptance results and reconcile IR-76 and the Plan 372 status in
`mori/agent-plans.dhall` with the delivered work.


## Concrete Steps

Run these commands from the repository root. The Nix shell supplies the compiler,
PostgreSQL 18 and Z3. Use disposable test databases. Start with the baseline and
confirm the latest migration number before adding files.

```bash
nix develop -c z3 --version
tail -3 keiro-migrations/migrations/manifest
nix develop -c cabal test keiro:keiro-test --test-show-details=direct --test-options='--match "bumps the instance generation" --match "isolates a failing deletion" --match "workflow stream collision"'
```

At `d004ceb4` on 2026-12-27 the shell reported Z3 4.16.0, the manifest ended
at `0035.sql` and the rotation, GC and stream collision baseline passed.

```text
12 examples, 0 failures
Test suite keiro-test: PASS
```

For Milestone 1, copy the printed checksum line once into the native lock in
manifest order. Review the generated schema before rerunning without regeneration.

```bash
nix develop -c bash -c 'cd keiro-migrations/migrations && shasum -a 256 0036.sql'
nix develop -c env KEIRO_REGENERATE_EXPECTED_SCHEMA=1 cabal test keiro-migrations:keiro-migrations-test --test-options='--match "checked-in snapshot"'
git diff -- keiro-migrations/expected-schema/native/keiro-v18.txt
nix develop -c cabal test keiro-migrations:keiro-migrations-test --test-show-details=direct
```

Expect only the planned columns, defaults and associated non-null constraints in
the snapshot diff. For Milestones 2 and 3 use the exact Hspec group name
`workflow generation guard`. Run the focused group first, then the whole suite.

```bash
nix develop -c cabal test keiro:keiro-test --test-show-details=direct --test-options='--match "workflow generation guard"'
nix develop -c cabal test keiro:keiro-test --test-show-details=direct
```

Expect the named examples to run with zero failures and no new pending cases.
For documentation work use the next-id command only for a new decision. Supply
the actual decision and change summary when adding log entries.

```bash
nix develop -c dhall type --file docs/adr/profile.dhall
nix develop -c okf id list docs/adr --profile docs/adr/profile.dhall
nix develop -c okf id next docs/adr --profile docs/adr/profile.dhall ADR
nix develop -c okf log add docs/adr -m "Record workflow incarnation and application transaction lock ordering"
nix develop -c okf log add docs/user -m "Document guarded workflow publication, upgrade and collection recovery"
nix develop -c just adr-validate user-documentation-validate keiro-reexports changelog-exports
nix develop -c just verify
nix develop -c git diff --check
```

The validation recipes must exit zero and the whitespace check should be silent.
Do not repeat a log addition for an unchanged revision. Record any independently
reproduced baseline failures separately from guard evidence.

## Validation and Acceptance

**AC-1 — Exact review.** Use a fresh command id per case. Confirm two unchanged
members and observe one receipt and one effect. Vary only the second member by
changing its name, substituting a different id, rotating, removing it, or collecting
and restarting the same key at generation zero. Also force equal timestamps in a
replacement fixture and try a different token at an unchanged positive generation.
Compare a fresh preview with the saved expectation. A rotation keeps the UUID and
changes the generation. Recreation changes the UUID. For every mismatch assert the
specific refusal, no execution of the publication continuation and zero rows in
both application tables. For guard refusals repeat with a continuation that would
raise a database error if called. Key-set changes are rejected by the application
before the guard. Check that a genuinely missing step differs from JSON null and that a
policy refusing a missing ingest step writes nothing.

**AC-2 — Transaction lifetime.** For both contenders in Milestone 3 require evidence
of the lock wait before release, a successful contender after release, and the
following independently observed results. The committed receipt records the original
review even if the workflow changes immediately after commit.

```text
owner commits    -> receipts 1, effects 1, then rotation or removal finishes
owner rolls back -> receipts 0, effects 0, then rotation or removal finishes
contender first  -> old expectation refused, receipts 0, effects 0
```

Fail the second application insert after the first succeeds and verify rollback
of both. Fail a collection after reservation but before final deletion and require
both preview and confirmation to refuse it until cleanup finishes. Repeat with
a stale GC candidate after replacement and check the new instance survives.
Check Read Committed success and typed refusal of read-only, Repeatable Read and
Serializable transactions. Verify settings are unchanged on the next pool use.

**AC-3 — Bounds and ordinary behavior.** Accept 1 and 100 distinct members,
including the same id under different names and valid hyphenated definition names.
Reject 0, 101, duplicate and conflicting repeated keys before any workflow lock.
Use a list with an unevaluated tail after item 101 to catch an unbounded length
check. Exercise multibyte input at and beyond the byte cap, an id ending in
`#1`, a colon, a zero byte, both shared-stream flags, generation disagreement,
a missing row with and without retained steps and an unmarked step-free zero.
Prove structural errors take no row locks by holding the transaction open while
another connection updates an otherwise valid first key. Prove refusal on a busy
last member, reverse-order overlap and subsequent reuse. Existing continuation,
replay, discovery, cancellation, revival, sleep, GC failure isolation and shared
stream tests must still pass. The guard never cancels, wakes, claims, appends to
or repairs any workflow.


## Idempotence and Recovery

Use the test harness's fresh stores for each run. Never apply scratch data or
schema regeneration to an application database. Back up before a deployed upgrade,
stop workflow writers and collectors, finish or investigate any earlier partial
collection, then apply the forward migration with the normal migration runner.
Verify the ledger and the live schema before enabling the guard. Old collectors
do not reserve rows. Do not mix them with enabled guards. If lock acquisition
times out, release the competing work through its owner and rerun the migration.
Do not rewrite an applied migration, reseed tokens, manually clear a collection
flag or repair the ledger by hand. Keep the feature disabled on an incompatible
schema and roll forward with a corrective migration if needed.

A busy member can be retried in a new transaction with the original review.
Changed identity or generation requires a fresh review. Never silently replace
an expectation. After a connection loss, resolve the application command id and
its receipt before retrying. Keep external actions out of retryable transactions.
A failed collection leaves a terminal row for the next pass. Repair its underlying
failure before retrying cleanup. If a review is rejected because of inconsistent
history, investigate the data separately. Guard code never repairs it.


## Interfaces and Dependencies

Implement this additive surface in `Keiro.Workflow.Guard`. Keep raw SQL and
lock details private. The key is always name first. Use `Int32` for the database
generation and the existing UUID and UTC time types. The expectation is a value
an owner can persist and reconstruct, independent of any connection. It grants
no authority. The locked observation adds creation time for admission checks.

```haskell
type WorkflowKey = (WorkflowName, WorkflowId)

data WorkflowExpectation = WorkflowExpectation
  { key :: WorkflowKey
  , generation :: Int32
  , incarnation :: UUID
  }

data WorkflowObservation = WorkflowObservation
  { expectation :: WorkflowExpectation
  , createdAt :: UTCTime
  }

data WorkflowGuardFailure
  = EmptyReview | TooManyMembers | InvalidCoordinate | InvalidGeneration
  | DuplicateMember WorkflowKey | UnsupportedTransaction
  | Unavailable WorkflowKey | AmbiguousIdentity WorkflowKey
  | CollectionStarted WorkflowKey | InconsistentHistory WorkflowKey
  | InstanceReplaced WorkflowKey | GenerationChanged WorkflowKey

type WorkflowReview = Map WorkflowKey WorkflowObservation

lockWorkflowInstancesTx
  :: [WorkflowKey]
  -> Tx.Transaction (Either WorkflowGuardFailure WorkflowReview)

withExpectedWorkflowsTx
  :: [WorkflowExpectation]
  -> (WorkflowReview -> Tx.Transaction a)
  -> Tx.Transaction (Either WorkflowGuardFailure a)

lookupReviewedStepTx
  :: WorkflowObservation -> StepName -> Tx.Transaction (Maybe Value)
```

Expose observation accessors and keep its constructor private. The step helper
uses the supplied generation, never follows rotation and acquires no new locks.
Use it on the observations returned in the current transaction. A saved value
outside that transaction has no locking power. The guard guarantees instance and
generation stability. A step read reports the indexed value at that statement.
It makes no promise that an absent future step stays absent, or that a history
snapshot, permission or membership remains valid after transaction end.

Acquire application roots in one stable order, fence new admissions using the
same root protocol in every membership writer, and finish acquiring contended
application locks before invoking one guard over the whole set. Compare exact
membership before confirmation. Inside the guard use plain selected step reads
and application-owned writes following the same order. Never call a workflow
mutation, take a later root lock, or chain guards to exceed the bound. Keep the
transaction short. Shared locks can delay ordinary instance updates. Skipping
locked rows bounds row contention only. The owner sets appropriate statement
and transaction deadlines for schema locks and other work.

Use `Hasql.Transaction` and `Hasql.Transaction.Sessions` from
`mori://hasql/hasql/packages/hasql-transaction`. The owner runs the whole transaction
with `ReadCommitted` and `Write`, for example through `Kiroku.Store.Transaction.runTransaction`
from `mori://shinzui/kiroku/packages/kiroku-store`. Use `transactionNoRetry` for
the controlled multi-connection tests. A normal runner may retry an entire
transaction. Returning `Left` alone does not roll back prior writes. `Tx.condemn`
marks the transaction for rollback at exit. Use the existing package dependencies.
No new service, CLI, HTTP endpoint or public advisory-lock key is required.
