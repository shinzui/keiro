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
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T23:34:09Z
      verdict: "changes-requested"
      note: "A second collector can erase a replacement stream before the final identity check. Separate guard success from commit and make refusal and overlap tests decisive."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T23:34:35Z
      mode: "update"
      note: "Specify exclusive GC claims and recovery, reuse shared migration work, and distinguish policy, guard and commit outcomes in the race tests."
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T05:13:28Z
      mode: "implement"
      note: "Reuse migration 0036 and the exclusive collector protocol, implement and verify the application transaction guard."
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
If a guard check fails, the application callback never runs. Inside that callback the
owner checks its own policy before writing. A successful guard holds the checked
identities until the transaction commits or rolls back.

This addresses [IR-76](../improvement-requests/guard-application-transactions-against-workflow-generation-changes.md)
for `mori://shinzui/shikigami/plans/171-control-agent-work-through-attributed-commands-and-durable-receipts`.
Its owner reviews up to 100 runs, checks first admission against creation time and reads
an ingest step at generation zero. The proof here is a small application in Keiro's
PostgreSQL tests. No consumer checkout is required.


## Progress

- [x] 2026-12-28 UTC. Milestone 1. All 49 migration examples passed, including the populated 0035 upgrade, claim constraint, rerun, conflict update and equal-timestamp replacement.
- [x] 2026-12-28 UTC. Milestone 2. All 34 focused PostgreSQL examples passed. The owner stored and rechecked two members, refused stale, malformed and busy sets, distinguished policy failure and preserved ownership across partial cleanup.
- [x] 2026-12-28 UTC. Milestone 3. Rotation and GC waited through both owner outcomes, overlapping readers progressed, and stale claims could neither release nor finalize a new claim. All 1,020 runtime examples and the full Nix verification gate passed. Documented rollout and recovery, recorded ADR-73 and closed IR-76.


## Surprises & Discoveries

2026-12-28 UTC. At `6bebaa55` the manifest ends at 0037. Migration 0036,
reviewed cancellation and GC already implement the shared types, exclusive
ownership, conditional revival and shortfall logging. Reuse them unchanged.
Both ordinary and suspension upserts omit the three columns on update.
The baseline rotation, failure isolation and collision selection passed all
12 examples with Z3 4.16.0 in the development shell.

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

2026-12-27. A second collector can mistake a live collector for a failed one.
The store resolves the stream by name inside its own deletion transaction. In
a PostgreSQL 18.6 probe with a stand-in stream table, two successive reservations
of the same incarnation both returned true. After B finished and the key was
reused, A deleted the replacement stream before checking the old incarnation.
Requiring an unowned row for each claim closed that interleaving in the probe.

```text
flag alone      A and B both admitted, replacement streams left 0, old rows matched 0
exclusive claim A admitted, B refused, fresh claim after release, stale delete refused
```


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

2026-12-27. Separate the permanent collection decision (`gc_started`) from the
single collector currently authorized to delete by name (`gc_owner`). Keep the
claim across store calls. A timed takeover could let a paused worker resume
after key reuse. Retry confirmed failures automatically and require a drained
collector fleet before recovering an abandoned claim.


## Outcomes & Retrospective

2026-12-28 UTC. The two-member owner first passed both unchanged publication
and second-member rotation. The expanded group observed real PostgreSQL
blocking through commit and rollback, checked both application tables from
a separate session and counted store deletions by collector. The controller
and store use different schema search paths, so the fixture explicitly
qualifies all owner tables in `app`. The documentation example type-checked
with GHC 9.12.4. [ADR-73](../adr/0073-application-publication-holds-shared-workflow-instance-locks.md)
records the lock ordering and collection boundary.

On 2026-12-28 UTC, `nix develop -c just verify` exited zero, including the
DSL mutation proofs, runtime and downstream suites and all 49 migration
examples. The observer saw neither staged write while the owner blocked
rotation or GC. Commit preserved both writes with the original review.
Rollback preserved neither, even though the callback returned success.
The same guard refused publication between cleanup transactions and after
a known partial failure. No new migration, dependency or hot-path query was
needed. Deployment still requires the coordinated 0036 rollout and fresh
reviews for any application that previously saved only timestamps and
generations.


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
The cleanup path deletes snapshots and calls the store's `hardDeleteStream` per
generation before one final transaction removes steps, awakeables, child links,
sleep timers and the instance. A lock at that last delete alone leaves a window
for partial collection. The collector isolates failures and retries eligible survivors.
`resurrectFailedWorkflow` in `keiro/src/Keiro/Workflow/Instance.hs` can also return
a failed row to running. The in-progress cancellation changes add an exclusive
claim in `reserveStmt` and a revival check. Verify these paths in the implementation
checkout and fill only gaps in the protocol below.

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
[ADR-25](../adr/0025-worker-loops-isolate-failures-per-pass-and-per-item-and-report-partial-progress.md)
requires GC to isolate failed items, report actual deletions and propagate
asynchronous cancellation.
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
Whichever lands first supplies the common incarnation and collection marker.
Reuse the same `WorkflowExpectation` type if already public. Verify the exclusive
collector claim below even when the marker already exists. Those operations have
their own mutation protocols. They can hold lifecycle and store locks before
updating a row, so an owner holding this guard must never append to the store.


## Plan of Work

### Milestone 1. Give each instance a durable identity

Check the manifest and working tree first. At review time the cancellation work
in `keiro-migrations/migrations/0036.sql` included all three columns and the
constraint below. With that baseline reuse the migration and extend its tests.
No new migration is needed. If definitions are missing, add only those in the
next free migration under `keiro-migrations/migrations/` (0036 if starting from
0035 alone). Never overwrite a concurrent migration. A UUID is a 128-bit
identifier. PostgreSQL generates a fresh one for every inserted row, including
each existing row during the upgrade that introduces `incarnation`.

```sql
SELECT set_config('lock_timeout', '5s', true);
ALTER TABLE keiro.keiro_workflows
  ADD COLUMN incarnation uuid NOT NULL DEFAULT gen_random_uuid(),
  ADD COLUMN gc_started boolean NOT NULL DEFAULT false,
  ADD COLUMN gc_owner uuid,
  ADD CONSTRAINT keiro_workflows_gc_claim CHECK (gc_owner IS NULL OR gc_started);
```

Keep all three columns out of conflict-update assignments and ordinary header projections.
No new index is needed because the primary key finds the row first. Inspect
`ensureInstanceStmt`, both upserts, child creation and journal writes. Never pass an
old token on reinsertion. Keep deterministic event ids and stream names unchanged.
Account for the per-insert default on conflict, but add no SQL round trip to an
ordinary append. The volatile default rewrites the table under an exclusive lock.
The five-second timeout limits lock acquisition only. Budget space and downtime for the
rewrite and index rebuilds when adding the incarnation. Adding only the nullable
owner and check still requires a table lock and constraint validation.

Only for a new migration, append the filename to `keiro-migrations/migrations/manifest`
and its checksum to `keiro-migrations/migrations.native.lock`. Leave
`keiro-migrations/migrations.lock` and old SQL frozen. When the count changes,
in `keiro-migrations/test/Main.hs` update `nativeMigrationFiles`,
the ordered plan ids, handshake, lint, concurrent-run and upgrade outcome counts.
Keep each historical starting prefix fixed, including the 0035 upgrade from 34.
Use the adjacent `withKeiroPg` and `migrationComponentFromEmbeddedSql` examples to
upgrade a populated 0035 database with two equal timestamps. Assert distinct tokens,
false collection flags, null owners and unchanged prior data. If adding ownership
separately, also preserve existing UUIDs, a true marker and any receipts.
Reject a non-null owner on an unmarked row. Repeat migration and an ordinary
conflict update, then delete and recreate a key with its old timestamps and generation.
Only the replacement changes token. For new SQL regenerate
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
that generation is zero and creation is no later than first admission for this
example. Bind the selected ingest value to the review and compare it again.
These are application rules. The guard itself also supports later generations.
Persist the UUID alongside the key and generation.
A consumer currently comparing only creation time and generation
must extend its saved review. Exercise a changed second member immediately and require
zero writes. This is the first integration check before expanding the test matrix.

Share one internal acquisition function between preview and confirmation. Bound
the input spine by inspecting at most 101 entries, then validate each coordinate,
including its UTF-8 byte length, before encoding SQL parameters. Use the existing
`mkWorkflowIdentity` and `storedIdentityProblem` checks, refuse embedded zero bytes,
and cap each component at 512 bytes. This is a guard input bound, independent of
the store's limit on the complete stream name. Count bytes on a bounded prefix
after rejecting more than 512 characters. Perform these size checks before any
full text scan, comparison or sort. Refuse every repeated pair, even identical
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
with a subset. Reject an unexpected pair or nonzero `stream_share` as
`AmbiguousIdentity`, then `gc_started` as `GuardCollectionStarted`. Reject a
negative stored generation as `InconsistentHistory`. On confirmation compare
UUID first (`InstanceReplaced`), then generation (`GenerationChanged`).
Check history in separate statements after locking and return
`InconsistentHistory` on disagreement. Require `currentGenerationTx`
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
a timeout, retry a subset or run an inner transaction. Distinguish a guard
refusal from an owner policy refusal inside the callback. In the example return
`Right (Left policyError)` for the latter and write neither row. A successful
callback result can still come back from a condemned transaction. Acknowledge
publication only after commit, resolving uncertain outcomes by matching the
durable receipt to the command and saved review.

Close the GC window in `keiro/src/Keiro/Workflow/Gc.hs`. Keep the public candidate
and preview shape. Use a private projection including the incarnation for actual
collection. Before touching any snapshot, stream or step, in a short transaction
lock the exact candidate row for update, recheck incarnation and the existing
eligibility predicate including cutoff, parent and stream-sharing exclusions
in a fresh statement after the lock. Require `gc_owner IS NULL` both when
listing candidates before the limit and in the conditional update. Set
`gc_started = true, gc_owner = gen_random_uuid()` together and use
`RETURNING gc_owner`. Only the caller that received and committed this new
claim may enter cleanup. A prior shared guard delays the reservation. Once
reserved, the instance is unavailable even to a fresh guard preview. Absent,
replaced, owned or newly ineligible rows must cause no deletion.

Hold this claim across every snapshot and stream operation. Preserve the rule
that duplicates skip stream deletion and their representative is collected last.
In the final transaction lock and verify the same key, incarnation, marker
and owner before deleting related rows. Require exactly one matching instance
delete with those predicates or roll back the related deletes. Count only
committed deletions in `deleted`. Update the summary comments and worker log
to distinguish a shortfall from guaranteed retry of every scanned candidate.
Adjust the log assertion in `keiro/test/Main.hs` to match.

Keep `gc_started` true on partial failure. On a known finished failure such as
`StreamNameTooLong`, a retention refusal or a confirmed rollback, release only
`gc_owner` in a new transaction matching key, incarnation, marker and owner.
Then a later pass can claim the marked row and repeat already completed cleanup
safely. Handle errors inside `deleteWorkflowIsolated` so other candidates still
run. If a call might still execute, the process dies or release fails, leave
the claim for the recovery procedure below. Never steal it on a timeout. In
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

Use `withFreshResourceStoresSameDatabaseWithConnection` from
`keiro-test-support/src/Keiro/Test/Postgres.hs` and the helpers in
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
advance. Run that independent append while only the guards are active. A blocked
rotation may already hold the store's global `$all` stream row lock. Check that
commit and rollback both release every lock on pooled connections.

For competing collectors, adapt `countStoreReads` in
`keiro/test/ProjectionReplaySpec.hs` to pause a real store operation before
forwarding it. First pause A after forwarding the candidate query but before
returning its result. Let B collect, recreate the key with a journal and a
snapshot, then release A. Separately pause A at its first
`HardDeleteStream` after reservation. Let B finish a pass against the same
terminal row before A proceeds. Count calls by collector and bound both waits.
Use the same interception point to inject a known failure after one generation
has been deleted, then retry on the next pass.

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

For Milestone 1, skip the following block when reusing the migration. For new
SQL confirm the last manifest entry is the new file you just added. Copy its
printed checksum line once into the native lock in manifest order before
regenerating the schema.

```bash
nix develop -c bash -ec 'cd keiro-migrations/migrations && shasum -a 256 "$(tail -1 manifest)"'
nix develop -c env KEIRO_REGENERATE_EXPECTED_SCHEMA=1 cabal test keiro-migrations:keiro-migrations-test --test-options='--match "checked-in snapshot"'
git diff -- keiro-migrations/expected-schema/native/keiro-v18.txt
```

Expect only the new columns, defaults, non-null constraints and owner check
relative to the chosen baseline. Always run the migration suite without regeneration.
Expect zero failures, including the populated upgrade and checked-in snapshot.

```bash
nix develop -c cabal test keiro-migrations:keiro-migrations-test --test-show-details=direct
```

For Milestones 2 and 3 use the exact Hspec group name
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
before the guard. Round-trip the saved expectations through the owner's storage.
Check that a missing step differs from JSON null. With matching workflow
expectations, separately omit or change the ingest value and move first admission
before creation. In each case observe a policy refusal inside the callback and
zero writes. Test success at a positive generation independently of that policy.

**AC-2 — Transaction lifetime.** For both contenders in Milestone 3 require evidence
of the lock wait before release, a successful contender after release, and the
following independently observed results. The committed receipt records the original
review even if the workflow changes immediately after commit.

```text
owner commits    -> receipts 1, effects 1, then rotation or removal finishes
owner rolls back -> receipts 0, effects 0, then rotation or removal finishes
contender first  -> old expectation refused, receipts 0, effects 0
```

In the rollback arm return the successful callback value after `Tx.condemn`.
Verify the owner reports no committed stop. Also fail the second application
insert after the first succeeds and verify the SQL error and rollback of both.
Check Read Committed success and `UnsupportedTransaction` for read-only,
Repeatable Read and Serializable transactions. Call the guard directly before
any root lock in these negative tests so a read-only violation cannot mask the
result. Reuse the same connection and verify its original settings.

When revival wins before reservation, require zero deletions and intact
history. When reservation wins, require unsuccessful revival with the failure
marker intact and `GuardCollectionStarted` from preview and confirmation
between cleanup transactions. After a known partial failure require the
marker to remain set, the owner to be null and a later pass to finish cleanup.
With a claim held, B must issue no hard delete and report zero deletions for
that key. A alone completes. In the stale-candidate case A must issue no hard
delete, and the replacement's UUID, steps, snapshot and stream must survive.
Simulate an abandoned claim, exercise recovery below and prove a stale owner
cannot release or finalize the new claim.

**AC-3 — Bounds and ordinary behavior.** Accept 1 and 100 distinct members,
including the same id under different names and valid hyphenated definition names.
Reject 0, 101, duplicate and conflicting repeated keys and negative expectations
before any workflow lock.
Use a list with an unevaluated tail after item 101 to catch an unbounded length
check. Exercise multibyte input at and beyond the byte cap, an id ending in
`#1`, a colon, a zero byte, both shared-stream flags, generation disagreement,
a current continuation marker, a missing positive-generation seed, a missing row
with and without retained steps and an unmarked step-free zero. To test rejected
coordinates that public constructors cannot build, insert a legacy row and
use `lookupStoredWorkflow` in `keiro/src/Keiro/Workflow/Instance.hs`. For the
zero byte use `mkWorkflowId` in memory. Never send it to PostgreSQL.
Prove structural errors take no row locks by holding the transaction open while
another connection updates an otherwise valid first key. Prove refusal on a busy
last member, reverse-order overlap and subsequent reuse. Give two distinct
keys stale expectations in both input orders and require the same first failing
key by name then id. After refusal on a busy last member, show a third connection
cannot update the earlier locked row until owner exit. Existing continuation,
replay, discovery, cancellation, revival, sleep, GC failure isolation and shared
stream tests must still pass. The guard never cancels, wakes, claims, appends to
or repairs any workflow.


## Idempotence and Recovery

Use the test harness's fresh stores for each run. Never apply scratch data or
schema regeneration to an application database. Back up before a deployed upgrade,
stop workflow writers and collectors, finish or investigate any earlier partial
collection, then apply the forward migration with the normal migration runner.
Verify the ledger and the live schema before enabling the guard. Drain every
old collector, including versions that only set the boolean marker, and every
revival writer that ignores the marker. If lock acquisition
times out, release the competing work through its owner and rerun the migration.
Do not rewrite an applied migration, reseed tokens, manually clear a collection
flag or repair the ledger by hand. Keep the feature disabled on an incompatible
schema and roll forward with a corrective migration if needed.

A busy member can be retried in a new transaction with the original review.
Changed identity or generation requires a fresh review. Never silently replace
an expectation. After a connection loss, resolve the application command id and
its receipt before retrying. Keep external actions out of retryable transactions.
If a review is rejected because of inconsistent history, investigate the data
separately. Guard code never repairs it.

A non-null `gc_owner` blocks automatic retries. For an abandoned claim stop
all collectors, including one-shot operator jobs. Verify the original worker
cannot resume and drain its database sessions and in-flight deletions. If this
cannot be established, keep the claim. Otherwise use a controlled maintenance
transaction with the observed name, id, incarnation and owner UUID. Require
exactly one affected row and leave `gc_started` true. A zero count means the
state changed and requires investigation. Repair the failure before restarting
collection. Use this parameterized statement in the recovery test and runbook.

```sql
UPDATE keiro.keiro_workflows SET gc_owner = NULL
WHERE workflow_name = $1 AND workflow_id = $2
  AND incarnation = $3 AND gc_started AND gc_owner = $4;
```


## Interfaces and Dependencies

Implement this additive surface in `Keiro.Workflow.Guard`. Keep raw SQL and
lock details private. The key is always name first. Use `Int32` for the database
generation and the existing UUID and UTC time types. The expectation is a value
an owner can persist and reconstruct, independent of any connection. It grants
no authority. The locked observation adds creation time for admission checks.

The cancellation work in `keiro/src/Keiro/Workflow/ReviewedCancel.hs` defines
`WorkflowKey` and `WorkflowExpectation` with JSON instances for the latter.
Re-export these same types if present. The declarations below describe their
shape. Keep the guard refusal distinct from cancellation's `CollectionStarted`.

```haskell
type WorkflowKey = (WorkflowName, WorkflowId)

data WorkflowExpectation = WorkflowExpectation
  { key :: WorkflowKey
  , generation :: Int32
  , incarnation :: UUID
  }

data WorkflowObservation = WorkflowObservation WorkflowExpectation UTCTime

expectation :: WorkflowObservation -> WorkflowExpectation
createdAt :: WorkflowObservation -> UTCTime

data WorkflowGuardFailure
  = EmptyReview | TooManyMembers | InvalidCoordinate | InvalidGeneration
  | DuplicateMember WorkflowKey | UnsupportedTransaction
  | Unavailable WorkflowKey | AmbiguousIdentity WorkflowKey
  | GuardCollectionStarted WorkflowKey | InconsistentHistory WorkflowKey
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

Keep the observation constructor private. Expose the two read-only functions
`expectation` and `createdAt`. The step helper unwraps the id, name and step label and
converts the locked generation to `Int` for `lookupStepResultTx`. It never
follows rotation and takes no additional row or advisory locks.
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
mutation, take a later root lock, or chain guards to exceed the bound. Never
publish using a result after rolling back to a savepoint before acquisition.
Keep the transaction short. Shared locks can delay ordinary instance updates. Skipping
locked rows bounds row contention only. The owner sets appropriate statement
and transaction deadlines for schema locks and other work.

Use `Hasql.Transaction` and `Hasql.Transaction.Sessions` from
`mori://hasql/hasql/packages/hasql-transaction`. The owner runs the whole transaction
with `ReadCommitted` and `Write`, for example through `Kiroku.Store.Transaction.runTransaction`
from `mori://shinzui/kiroku/packages/kiroku-store`. Use `runTransactionNoRetry`
for the controlled owner through the store, or `transactionNoRetry` through a
Hasql session for explicit isolation and mode tests. Exercise real contenders
with their normal runners. A normal runner may retry an entire
transaction. Returning `Left` alone does not roll back prior writes. `Tx.condemn`
marks the transaction for rollback at exit. Use the existing package dependencies.
No new service, CLI, HTTP endpoint or public advisory-lock key is required.

Revision 2026-12-27. Require exclusive cleanup ownership across store calls to
protect reused keys. Reuse the cancellation migration and expectation where
available, and test guard refusal, policy refusal and rollback separately.
