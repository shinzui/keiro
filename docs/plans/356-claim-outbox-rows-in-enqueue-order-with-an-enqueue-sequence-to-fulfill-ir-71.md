---
id: 356
slug: claim-outbox-rows-in-enqueue-order-with-an-enqueue-sequence-to-fulfill-ir-71
title: "Claim outbox rows in enqueue order with an enqueue sequence to fulfill IR-71"
kind: exec-plan
created_at: 2026-12-06T21:21:39Z
intention: "intention_01m96kq9zmerqa2996ptzf4rky"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-06T21:21:39Z
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-06T21:27:42Z
      mode: "update"
      note: "Expose enqueueSeq on OutboxRow and keiro-ops; retarget release to 0.28.0.0"
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-12-07T22:34:05Z
      mode: "update"
      note: "Specify publisher cutover, producer and blocked-retry proofs, migrated-store publication, and current migration and release gates."
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-12-08T23:44:21Z
      mode: "implement"
      note: "Implement and verify the outbox enqueue sequence and publisher cutover."
  reviews:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-12-07T22:32:40Z
      verdict: "changes-requested"
      note: "Mixed-version publishers disagree on order, AC-3 lacks a blocked claim, and migration and release checks need updating."
---

# Claim outbox rows in enqueue order with an enqueue sequence to fulfill IR-71

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Keiro's outbox is the table `keiro.keiro_outbox`: an application writes integration
events into it inside a database transaction, and a publisher worker later claims rows
and sends them to Kafka. Today the publisher decides "which row is earlier" by
`(created_at, outbox_id)`. `created_at` defaults to PostgreSQL `now()`, which is the
transaction's start time, so every row written in one transaction has the same value.
The tie falls to `outbox_id`, and for the standard producer path that id is the first
128 bits of a SHA-256 hash. Rows enqueued together are therefore published in an order
that is effectively random.

Improvement request IR-71
(`docs/improvement-requests/claim-outbox-rows-in-enqueue-order-when-created-at-ties.md`),
raised by `mori://shinzui/meibo`, observed exactly this: a 42-event backlog enqueued in
one transaction reached a single-partition Kafka topic in hash order, and a handle
rename and its revert arrived reversed, so a consumer applying records in topic order
would end with the wrong handle.

After this plan, every outbox row carries an enqueue sequence number that the database
assigns in insertion order, and every ordering decision in the publisher uses it. Within one ordered group, rows
enqueued in one transaction reach a serial publisher in enqueue order.
A reader can see it working by running the new tests in `keiro-test`, which enqueue
eight same-key rows in one transaction with outbox ids that sort in the opposite order,
drain them three at a time, and observe the published sequence equal to the enqueue
sequence. The same tests fail on the tree before this plan.

The sequence is also exposed to Haskell callers and operators: `OutboxRow` gains an
`enqueueSeq` field and the `keiro-ops` outbox listing shows it, so the order the
publisher will use is visible instead of implied. That is a breaking change to an
exported record, so the fix ships on `master` in the next breaking release, 0.28.0.0.
The 0.26.x patch that IR-71 asked for was declined by the maintainer on 2026-12-06
(see Decision Log).


## Progress

- [x] Milestone 1 (2026-12-08). Migration 0034 passed the native CLI apply, ledger verification and schema verification. All 33 migration examples passed with the regenerated snapshot, including backfill, next insert and explicit-value rejection.
- [x] Milestone 2 (2026-12-08). All 73 focused outbox examples passed, including the six red regressions, chronological publication after 0034, replay stability, terminal release and Kafka record conversion. Operator list and show expose the stored sequence in table and JSON output.
- [x] Milestone 3 (2026-12-08). ADR-68, the upgrade edge, Haddock, release notes and IR-71 record the contract and cutover. The full Nix-shell `just verify` passed with Z3 4.16.0. The separate benchmark reported `GUARD(outbox)=0` and `BENCH_REGRESSION=PASSED`.


## Surprises & Discoveries

On 2026-12-07 the proposed SQL ran in a single transaction on a disposable
PostgreSQL 18.6 database in the Nix shell. Three timestamp-tied rows with source
positions NULL, 2 and 1 received sequence values in reverse fixture order, and
the next insert received 4. An empty-table run initialized the sequence at 1.
The native migration runner and snapshot still need the Milestone 1 checks.


On 2026-12-08 all six publisher regressions failed on the migrated schema
with the old claim SQL. Under both policies the inline fixture delivered
8,7,6,5,4,3,2,1, the producer fixture delivered in hash order, and the first
failure pass reported three successes instead of two.

## Decision Log

- Decision: Fulfil IR-71. The request is valid.
  Rationale: Verified against the working tree on 2026-12-06.
  `keiro-migrations/migrations/0002-keiro-outbox.sql` declares
  `created_at TIMESTAMPTZ NOT NULL DEFAULT now()` and the insert in
  `keiro/src/Keiro/Outbox/Schema.hs` (`enqueueOutboxSql`) never supplies `created_at`, so
  rows in one transaction tie. `deriveIdentity` in `keiro/src/Keiro/Outbox/Identity.hs`
  builds the outbox id from a SHA-256 digest. `claimSql`, `perKeyPredicates`,
  `perSourcePredicates` and `listOutboxStmt` all compare `(created_at, outbox_id)`. The
  reporting producer (`enqueueOutboxBatch` in Meibo) enqueues its rows in event-log
  order inside one transaction, which is the usage `docs/user/outbox.md` recommends
  ("Compose enqueue and checkpoint writes in one transaction"), so the caller is not at
  fault and cannot work around the defect. The existing "claims contiguous per-key runs in one pass" test writes eight rows
  in one transaction with ascending ordinal IDs. Either ordering key satisfies it.
  Date: 2026-12-06

- Decision: Use a database-assigned sequence column, `enqueue_seq bigint GENERATED
  ALWAYS AS IDENTITY`, as the only ordering key.
  Rationale: `source_global_position` would fix event-sourced producers but is null for
  rows enqueued through `enqueueIntegrationEventTx` by sagas and process managers. A
  sequence is assigned per inserted row in statement order inside a transaction, covers
  every enqueue path, and needs no change to any insert statement or caller.
  Date: 2026-12-06

- Decision: Ship on `master` only. No 0.26.x backport.
  Rationale: The maintainer chose this on 2026-12-06 when asked. `master` is already
  0.27.0.0 with breaking API retirements; Meibo receives the fix when its runtime
  cohort moves to the release that contains it. This leaves the last bullet of IR-71's
  requested outcome unmet, and the IR must say so when it is closed.
  Date: 2026-12-06

- Decision: Expose the sequence as `enqueueSeq :: EnqueueSeq` on
  `Keiro.Outbox.Types.OutboxRow`, and release the fix as 0.28.0.0. This supersedes the
  first draft of this plan, which hid the column to fit a 0.27.0.1 patch.
  Rationale: The maintainer said on 2026-12-06 that a breaking change is acceptable when
  it gives a better design. Hiding the column would leave the publication order
  invisible everywhere outside SQL: an operator looking at `keiro-ops` output, a test,
  or a worker inspecting a claimed batch could see `created_at` and `outbox_id`, the two
  values that are now explicitly not the order, and not the one that is. `OutboxRow`
  is exported with its constructor, so the new field is breaking under the Haskell
  Package Versioning Policy and moves the release from a patch to 0.28.0.0. A newtype
  rather than a bare `Int64` keeps the value from being confused with
  `source_global_position` or an attempt count.
  Date: 2026-12-06

- Decision: Migration `0034` drops the three `created_at`-ordered ordering indexes and
  creates `enqueue_seq` equivalents in the same migration.
  Rationale: Keeping both sets would double index maintenance on the outbox's hottest
  write path for no lasting benefit. Old publishers still compare timestamps and IDs after migration. Two workers using
  different comparisons can each consider a different row the head of the same group.
  Quiesce old publishers and finish in-flight publishes before migrating, then resume
  with upgraded publishers only. Keeping old indexes would improve query cost but
  would leave the two ordering rules in place.
  Date: 2026-12-06

- Decision: Publication of 0.28.0.0 is not part of this plan's authorized work.
  Rationale: Publishing packages is outward-facing and goes through the repository's
  release workflow (`just release-prepare`, `just release-gate`). This plan leaves the
  tree release-ready with `[Unreleased]` changelog entries; the maintainer starts the
  release.
  Date: 2026-12-06


## Outcomes & Retrospective

All five IR-71 acceptance criteria passed on master for the unreleased 0.28.0.0.
The database assigns the order at insertion, and the claim limit, head-of-line
checks, returned batch and operator listing now agree. Duplicate producer replay
preserves the retained position. Existing rejection, contiguous-run, Kafka
record and header tests passed in the 831-example library suite. The three row
projections and decoder each append one value. Integration headers are unchanged.

The native upgrade test applies the prior plan and upgrades with retained rows.
The library test reconstructs the pre-0034 outbox column layout in an isolated
suite clone, applies the embedded migration to due rows and observes a serial
publish. The two operator suites passed all 145 examples with topology fixtures
enabled. The separate outbox benchmark's candidate/reference mean ratios were
0.819 for hot-key, 0.846 for hot-key without latency, and 1.228 for multi-key
against a ceiling of 1.25.

The publisher cutover is documented in [the 0.28 upgrade edge](../../blueprints/keiro-upgrade/migrations/0.27.0.0-to-0.28.0.0.md)
and the ordering decision in [ADR-68](../adr/0068-outbox-publication-follows-enqueue-sequence.md).
The extra Mori improvement-request bundle check reported missing `generated`
metadata in 63 other requests. It reported no issue for IR-71.


## Context and Orientation

Keiro is a Haskell event-sourcing framework built as a multi-package Cabal project.
The core implementation and migration fixtures live in two packages. `keiro` (directory `keiro/`) holds the library, including
the outbox. `keiro-migrations` (directory `keiro-migrations/`) owns the SQL migrations
that create and evolve the `keiro` PostgreSQL schema. `keiro-test` is the main test
suite of the `keiro` package, with its outbox cases in `keiro/test/Main.hs`.
The operator rendering lives in `keiro-ops/src/Keiro/Ops/Outbox.hs`.

All builds and tests must run inside the Nix development shell, entered from the
repository root, for example `nix develop -c cabal test keiro-test`. Do not enter the
shell from a package directory: doing so creates a stray PostgreSQL cluster there.

### The outbox and its ordering policy

An outbox row moves through statuses: `pending` when written, `publishing` while a
worker holds it, then `sent`, `rejected` or `dead` (all three terminal), or `failed`
(retryable after `next_attempt_at`). A row that is not terminal is called non-terminal.

The publisher claims rows with `claimOutboxBatch` in
`keiro/src/Keiro/Outbox/Schema.hs`. The SQL is assembled by `claimSql` from an
`OrderingPolicy` (defined in `keiro/src/Keiro/Outbox/Types.hs`). The policies that
order are `PerKeyHeadOfLine` (the default; a non-terminal row blocks every later row
with the same source and non-null message key), `PerSourceStream` (a non-terminal row blocks
every later row with the same `source`), and `StopTheLine` (claims like
`PerKeyHeadOfLine`; the worker halts on failure). `BestEffort` has no blocking.
"Head-of-line" means the oldest unfinished row of a group must go first.

The claim statement has three parts. The `candidate` common table expression selects
claimable rows that pass the policy's `preFilter`, ordered and limited, with
`FOR UPDATE SKIP LOCKED`. The `ready` expression applies the policy's `postFilter`,
which drops a candidate when an earlier non-terminal row of its group is not itself in
the candidate set. The final `UPDATE … RETURNING` marks the rows `publishing` and
returns them in order. "Earlier" is written today in six places, all in
`keiro/src/Keiro/Outbox/Schema.hs`:

```text
perKeyPredicates    preFilter   (earlier.created_at, earlier.outbox_id) < (r.created_at, r.outbox_id)
perKeyPredicates    postFilter  (earlier.created_at, earlier.outbox_id) < (c.created_at, c.outbox_id)
perSourcePredicates preFilter   same comparison against r
perSourcePredicates postFilter  same comparison against c
claimSql            candidate   ORDER BY r.created_at, r.outbox_id
claimSql            final       ORDER BY claim_created_at, outbox_id
```

`listOutboxStmt` in the same file also orders by `created_at, outbox_id`. No Haskell
code re-sorts claimed rows; `Keiro.Outbox.publishClaimedOutbox` relies on the list
order the SQL returns, when passing a batch to the publisher. Under the per-key and per-source policies,
the callback receives the whole batch before the worker records outcomes. A skipped
database mark does not undo a send the callback has already made.

### Why the order is wrong

`created_at` is `DEFAULT now()` and `now()` is constant within a transaction. The
standard producer path, `enqueueProducerEventTx` in `keiro/src/Keiro/Outbox.hs`, derives
the outbox id with `deriveIdentity` in `keiro/src/Keiro/Outbox/Identity.hs`: a SHA-256
over the producer's source, name, source event id and emission index, truncated to a
UUID. So for rows enqueued in one transaction the comparison above degenerates to
comparing hashes.

### The schema today

`keiro.keiro_outbox` was created by `keiro-migrations/migrations/0002-keiro-outbox.sql`
and extended by `0010`, `0015` and `0031.sql`. The indexes that serve ordering are:

```text
keiro_outbox_claim_order_idx   (created_at, outbox_id)             WHERE status IN ('pending','failed')
keiro_outbox_head_of_line_idx  (source, message_key, created_at)   WHERE status NOT IN ('sent','dead','rejected') AND message_key IS NOT NULL
keiro_outbox_source_order_idx  (source, created_at, outbox_id)     WHERE status NOT IN ('sent','dead','rejected')
```

`keiro_outbox_pending_idx (status, next_attempt_at, created_at)` and
`keiro_outbox_sent_gc_idx` do not encode publication order and stay as they are.

### How migrations are authored

Migrations are plain SQL files in `keiro-migrations/migrations/`, listed in order in
`keiro-migrations/migrations/manifest`. The latest is `0033.sql`; this plan adds
`0034.sql`. A shipped migration is never edited. Three things must move together with a
new file, and `keiro-migrations-test` (in `keiro-migrations/test/Main.hs`) checks each:
the manifest line; a line in `keiro-migrations/migrations.native.lock` of the form
`<sha256-hex>  <filename>` (two spaces), in manifest order; and the expected-schema
snapshot `keiro-migrations/expected-schema/native/keiro-v18.txt`, which the test
rewrites when the environment variable `KEIRO_REGENERATE_EXPECTED_SCHEMA` is set. The
test file also contains literal counts ("thirty-three native files", "thirty-three
migrations", "all 33 embedded native bodies") that must become thirty-four, and a
migration body lint that rejects unqualified DDL targets and any mention of
`search_path`, so every object in `0034.sql` must be written as `keiro.<name>`.
`docs/user/migration-ownership.md` describes this review contract in more detail.
`keiro-migrations/README.md` says the component owns "thirty" migrations; correct it to
thirty-four while there.

### Relevant ADRs

[ADR-42](../adr/0042-producer-outbox-identity-is-a-versioned-source-event-contract.md)
freezes the hash-derived producer identity and states that replaying an identical event
"never updates timestamps, ordering, status, attempts, or rejection". This plan keeps
that: a replayed insert hits `ON CONFLICT DO NOTHING`, the retained row keeps its
`enqueue_seq`, and the only side effect is a skipped sequence value. Gaps in the
sequence are harmless because only relative order is used.

[ADR-37](../adr/0037-outbox-publication-rejection-is-terminal-audit-truth.md) makes
`rejected` a terminal status that releases ordered successors. The predicates' status
lists already reflect that and must not change.

[ADR-9](../adr/0009-keiro-owns-live-schema-verification-under-pg-migrate.md) defines
the lockfile, lint and expected-schema gates described above.

[ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md)
keeps operational commands on the owning library's API. Extend the rendering of
`OutboxRow` so both list and show expose the value returned by that API.

No existing ADR records what the outbox's ordering key is. Milestone 3 adds one.


## Plan of Work

### Milestone 1: the schema carries an enqueue sequence

At the end of this milestone a migrated database has a non-null, unique-by-construction
`enqueue_seq` on every outbox row, existing rows preserve order across distinct timestamps
and use source position, then ID, to resolve ties, new rows continue above the highest backfilled value, and the three
ordering indexes are keyed by the sequence. The library still orders by `created_at`,
so nothing observable changes yet apart from the schema.

Create `keiro-migrations/migrations/0034.sql`. A plain
`ADD COLUMN … GENERATED ALWAYS AS IDENTITY` is not enough, because PostgreSQL would
number existing rows in physical order. The migration therefore adds a nullable
`bigint` column, backfills it, and only then makes it an identity column. The intended
body is:

```sql
-- order outbox publication by an enqueue sequence instead of created_at

ALTER TABLE keiro.keiro_outbox ADD COLUMN enqueue_seq bigint;

-- Preserve the previous publication order wherever created_at differs, and
-- repair same-transaction ties for producer rows by source position.
UPDATE keiro.keiro_outbox AS o
SET enqueue_seq = numbered.seq
FROM (
  SELECT outbox_id,
         row_number() OVER (
           ORDER BY created_at, source_global_position NULLS LAST, outbox_id
         ) AS seq
  FROM keiro.keiro_outbox
) AS numbered
WHERE o.outbox_id = numbered.outbox_id;

ALTER TABLE keiro.keiro_outbox
  ALTER COLUMN enqueue_seq SET NOT NULL,
  ALTER COLUMN enqueue_seq ADD GENERATED ALWAYS AS IDENTITY;

SELECT setval(
  pg_catalog.pg_get_serial_sequence('keiro.keiro_outbox', 'enqueue_seq'),
  COALESCE((SELECT max(enqueue_seq) FROM keiro.keiro_outbox), 0) + 1,
  false
);

DROP INDEX IF EXISTS keiro.keiro_outbox_claim_order_idx;
CREATE INDEX keiro_outbox_claim_order_idx
  ON keiro.keiro_outbox (enqueue_seq)
  WHERE status IN ('pending', 'failed');

DROP INDEX IF EXISTS keiro.keiro_outbox_head_of_line_idx;
CREATE INDEX keiro_outbox_head_of_line_idx
  ON keiro.keiro_outbox (source, message_key, enqueue_seq)
  WHERE status NOT IN ('sent', 'dead', 'rejected') AND message_key IS NOT NULL;

DROP INDEX IF EXISTS keiro.keiro_outbox_source_order_idx;
CREATE INDEX keiro_outbox_source_order_idx
  ON keiro.keiro_outbox (source, enqueue_seq)
  WHERE status NOT IN ('sent', 'dead', 'rejected');
```

The first `ALTER TABLE` takes an exclusive lock that the migration's transaction holds
to the end, so no row can be inserted between the backfill and the identity
conversion. The `UPDATE` rewrites every retained row, including `sent` rows not yet
garbage-collected; the upgrade note in Milestone 3 must say so. The lint in `keiro-migrations/test/Lint.hs` checks the
qualified target table after `CREATE INDEX … ON`. Exercise the whole file through
the native runner, including the result-returning `SELECT setval(...)`. If the runner
rejects that statement, use `DO` with `PERFORM setval(...)` and rerun the upgrade test.

Apply migration 0034 through the native `keiro-migrate` executable, which uses
`pg-migrate`. Append `0034.sql` to `keiro-migrations/migrations/manifest` and its
SHA-256 line to `keiro-migrations/migrations.native.lock`. In
`keiro-migrations/test/Main.hs`, extend `nativeMigrationFiles` and update the
expectations that enumerate the complete native plan or assert its size. The
new total is 51 migrations (17 Kiroku and 34 Keiro). Preserve the prefix counts
used to construct earlier schemas. Update the README and native snapshot.

Add an upgrade test to the "fresh native databases" group in
`keiro-migrations/test/Main.hs`, modelled on the existing test
"0031 adds bounded terminal rejection audit constraints to existing outbox rows" (it
builds a prior plan with `take 30` of `embeddedMigrationEntries`; use `take 33`,
inserts fixture rows through `Session.script`, runs the full plan and inspects the
result). The fixture must make the three candidate orders disagree: insert rows whose
insertion order, `outbox_id` order and `created_at` order are all different, with
explicit `created_at` values, in a mix of `pending`, `failed` and `sent` statuses; and
add a group of rows that share one `created_at` and carry distinct
`source_global_position` values assigned against their `outbox_id` order, plus one tied
row with a null position. After migrating, assert that `message_id` listed by
`enqueue_seq` equals the list by `(created_at, source_global_position NULLS LAST,
outbox_id)`, that a row inserted afterwards without naming `enqueue_seq` receives a
value greater than every backfilled one, and that an insert naming `enqueue_seq`
explicitly is refused (that is what `GENERATED ALWAYS` means). This is IR-71 AC-4: the
test proves the numbering, and Milestone 2 proves that publication follows the
numbering.

### Milestone 2: the publisher orders by the sequence

At the end of this milestone serial sends for rows enqueued in one transaction follow enqueue order
under the tested head-of-line policies for one ordered group. Each claim returns its
eligible rows in sequence order. BestEffort allows independent workers to overtake
each other, and the callback controls broker send order within a batch.

Write the failing tests first, in the outbox section of `keiro/test/Main.hs` near the
existing test "enforces per-key head-of-line blocking and unblocks once the predecessor
reaches a terminal state", which shows the helpers to reuse:
`enqueueIntegrationEventTx`, `Store.runStoreIO`, `Store.runTransaction`,
`publishClaimedOutbox (perRow publish) options Nothing`, `sampleIntegrationEnvelope`
and `defaultPublishOptions`. Each new test enqueues all of its rows inside one
`Store.runTransaction` using `traverse_`, and records the `messageId` of every row the
publish callback receives.

The first test covers AC-1. Enqueue eight rows with the same key under
`PerKeyHeadOfLine`, with `batchSize` 3, and drain with repeated publish passes until a
pass claims nothing; the recorded sequence must equal the enqueue sequence. Run it over
several id assignments so the outcome cannot depend on luck: outbox ids in descending
order (the deterministic worst case for the old tie-break), and actual producer inserts through
`enqueueProducerEventTx` for eight distinct source event IDs, using the
`sampleProducer`, `recordedFromEventId` and `sampleDraft` fixtures from the
producer-identity group. Assert each result is `ProducerInserted` and collect its
derived message ID as the independent expectation. Vary source event IDs for
distinct hash orderings. Payload alone does not determine the ID.

The second test covers AC-2 with the same shape and eight
distinct keys under `PerSourceStream`. The third covers AC-3: the publish callback
fails the third enqueued row; under `PerKeyHeadOfLine` with one key, and under
`PerSourceStream` with distinct keys, exactly the first two rows are published and
rows four to eight stay unpublished until the third row succeeds on a later pass, after
which the remainder publish in enqueue order. Keep the claim limit at three so the
failure is last in the first callback.
Set a long retry backoff on that pass. Assert two successes, a failed third row,
and zero rows claimed on the next pass while later rows are due. Make only the
third row due with a fixture update to its `next_attempt_at`, then retry successfully
and drain. Assert the attempted IDs are 1,2,3,3,4,5,6,7,8, with eight successes in
enqueue order. Use a bounded number of drain calls so a stuck row fails the test.
Also assert that
`listOutbox` returns the eight rows in enqueue order. Check the red cases on the
Milestone 1 schema before changing the library. Use existing message IDs in the
red tests so they compile before the new record field exists.

Then change `keiro/src/Keiro/Outbox/Schema.hs`. In `perKeyPredicates` and
`perSourcePredicates`, replace each row-value comparison with
`earlier.enqueue_seq < r.enqueue_seq` (or `c.enqueue_seq` in the post-filters). In
`claimSql`, have `candidate` select `r.enqueue_seq` in place of `r.created_at` and order
by it. Have `ready` return only the ID, remove the extra
`ready.claim_created_at` projection, and order the final result by the updated row's
`enqueue_seq` carried in `rowColumns`. Land the projection and decoder changes
below together with this query so the statement always returns the expected shape. Change `listOutboxStmt` to
`ORDER BY enqueue_seq`. Leave the insert statement and every status list untouched: the
identity default fills the column on insert. `listStuckOutboxStmt` and
`listSentOutboxGcCandidatesStmt` order operator previews by time and only break ties
with `outbox_id`; they are not publication order and stay as they are.

Then expose the value. In `keiro/src/Keiro/Outbox/Types.hs` add and export

```haskell
-- | Position of a row in its outbox's publication order. Assigned by the
-- database when the row is inserted; only relative order is meaningful.
newtype EnqueueSeq = EnqueueSeq {unEnqueueSeq :: Int64}
  deriving stock (Generic, Eq, Ord, Show)
```

and add `enqueueSeq :: !EnqueueSeq` to `OutboxRow`, placed directly after `outboxId`.
Re-export `EnqueueSeq (..)` wherever `OutboxId (..)` is re-exported (`Keiro.Outbox`
at least; `just keiro-reexports` checks the umbrella module's export policy). In
`keiro/src/Keiro/Outbox/Schema.hs` append `enqueue_seq` to `rowColumns`
(as `kt.enqueue_seq`), `unqualifiedRowColumns` and `selectAllSql`, decode it in
`outboxRowDecoder` and its `RawRow`, and set the field in `assembleRow`. Keep the
column last in all three lists so the existing column positions the decoder relies on
do not shift. Every statement that returns `OutboxRow` shares those lists, so
`claimOutboxBatch`, `lookupOutbox`, the three list functions and the producer conflict
read all return the value. Fix the two hand-built rows in `keiro/test/Main.hs`
(`telemetryOutboxRow` and `sampleOutboxRow`) and any other constructor use the
compiler reports. Strengthen the new ordering tests to assert that the `enqueueSeq`
values of each claimed batch are strictly increasing.

In `keiro-ops/src/Keiro/Ops/Outbox.hs`, add `"enqueue_seq"` to `outboxJson` and a `seq`
column to `outboxListResult` and `outboxRow`, placed after `id`, and update the
`keiro-ops-test` and `keiro-ops-http-test` expectations that pin the header list or
JSON shape. On the list and show paths assert that the numeric JSON value and
the displayed decimal agree with the stored row. If the operational JSON for outbox rows is covered by a frozen schema or
snapshot under `docs/user/schemas/`, regenerate it and treat the addition as an
additive field.

### Milestone 3: documentation, decision record and release readiness

At the end of this milestone the documented contract matches the behaviour and the
tree is ready for a 0.28.0.0 release.

Rewrite the `OrderingPolicy` haddock in `keiro/src/Keiro/Outbox/Types.hs` so it states
the ordering key: rows are ordered by an enqueue sequence that the database assigns
when a row is inserted, so rows enqueued in one transaction publish in the order they
were enqueued. Remove the two `created_at` sentences. Keep one accurate caveat in their
place, because a sequence does not remove it: sequence values are assigned at insert
time, not commit time, so two concurrent transactions that enqueue the same key can
commit in the opposite order to their sequence values, and a publisher may then claim
the later-numbered row first. Callers who need strict order across concurrent
transactions must still serialize them; the canonical producer subscription already
does. Update the module header and `enqueueIntegrationEventTx` haddock in
`keiro/src/Keiro/Outbox.hs`. Make the same correction to the `enqueueOutboxTx` haddock and the
`claimOutboxBatch` haddock ("preserves `(created_at, outbox_id)` order") and the
`listOutbox` haddock in `keiro/src/Keiro/Outbox/Schema.hs`. This is IR-71 AC-5.

In `docs/user/outbox.md`, add the column to the table sketch, update the three index
descriptions, and replace the sentence "Publisher ordering continues to use the
original storage timestamp, not the hashed UUID" with the enqueue-sequence statement.
Search `docs/user/` and `docs/guides/integration-events-with-kafka.md` for other claims
that ordering uses `created_at` and correct them.

Add entries under `## [Unreleased]` in `keiro/CHANGELOG.md` (Breaking Changes:
`OutboxRow` gains `enqueueSeq`, so code that builds the record positionally or with
record syntax must supply it; Bug Fixes: outbox rows enqueued in one transaction now
publish in enqueue order; cite IR-71), in `keiro-ops/CHANGELOG.md` (the listing's new
column and JSON field) and in `keiro-migrations/CHANGELOG.md` (migration `0034`). Include the record change and migration in the root
`CHANGELOG.md`. The checkout already declares 0.28.0.0 and has an upgrade edge at
`blueprints/keiro-upgrade/migrations/0.27.0.0-to-0.28.0.0.md`. Update that edge
and `docs/user/migrations.md` to describe the new migration. It rewrites every
retained row under an exclusive table lock. For a large table, run the normal
retention GC beforehand. Stop old publishers, finish in-flight publishes, apply
0034, then start the new binaries. New readers select the column on every outbox
read. Include the cutover in the release notes alongside the existing 0.28 changes.

Create a new ADR in `docs/adr/` following `agents/skills/exec-plan/ADR.md` for
numbering and validation (`just adr-validate`). Its decision: outbox publication order
is the database-assigned enqueue sequence; `created_at` is a timestamp for operators
and never an ordering key; `outbox_id` is an identity and never an ordering key;
insertion order within a transaction is the contract, and commit-order across
concurrent transactions is not. Record the rejected alternatives
(`source_global_position`, `clock_timestamp()` as the `created_at` default, one event
per transaction) with the reasons given in IR-71 and this plan.

Finally update the improvement request. Set `status` in the frontmatter and the Status
section of
`docs/improvement-requests/claim-outbox-rows-in-enqueue-order-when-created-at-ties.md`
to match the repository's convention for delivered-but-unreleased work (look at a
recent `completed` request for the wording), state that the fix is on `master` for
0.28.0.0 and that the 0.26.x patch was declined, and append the matching line to
`docs/improvement-requests/log.md`.


## Concrete Steps

Run everything from the repository root, `/Users/shinzui/Keikaku/bokuno/keiro`, inside
the Nix development shell.

Compute the lockfile line for the new migration and append it after the `0033.sql` line:

```bash
shasum -a 256 keiro-migrations/migrations/0034.sql
```

```text
<64 hex characters>  keiro-migrations/migrations/0034.sql
```

The lockfile line uses the bare filename: `<64 hex characters>  0034.sql`.

Regenerate the expected-schema snapshot, then run the migration suite normally:

```bash
KEIRO_REGENERATE_EXPECTED_SCHEMA=1 nix develop -c cabal test keiro-migrations-test --test-show-details=direct
nix develop -c cabal test keiro-migrations-test --test-show-details=direct
git diff --stat keiro-migrations/expected-schema/native/keiro-v18.txt
```

The native PostgreSQL 18 snapshot should show the new column, its NOT NULL
constraint and the three changed indexes. Verify identity assignment through the
upgrade test, including the explicit-value rejection in a separate transaction. Any other line is a mistake to investigate, not to commit.

Run the outbox tests while working on Milestone 2. The match string narrows hspec to
the existing `Keiro.Outbox` groups. Check that the new examples ran:

```bash
nix develop -c cabal test keiro-test --test-show-details=direct --test-options='--match Keiro.Outbox'
```

Before the library change the new cases fail with a mismatch between the published and
enqueued sequences, for example:

```text
expected: ["m1","m2","m3","m4","m5","m6","m7","m8"]
 but got: ["m8","m7","m6","m5","m4","m3","m2","m1"]
```

After it they pass. Then run the whole gate:

```bash
nix develop -c z3 --version
nix develop -c just verify
```

Run the benchmark guard for the claim path on a quiet machine with nothing else
building:

```bash
nix develop -c just bench-regression outbox
```

```text
GUARD(outbox)=0
BENCH_REGRESSION=PASSED
```

Commit at each milestone boundary with a Conventional Commits subject and both
trailers:

```text
fix(outbox): claim rows in enqueue order

Order the claim query, the head-of-line predicates and listOutbox by
enqueue_seq instead of (created_at, outbox_id), so rows enqueued in one
transaction publish in the order they were enqueued.

ExecPlan: docs/plans/356-claim-outbox-rows-in-enqueue-order-with-an-enqueue-sequence-to-fulfill-ir-71.md
Intention: intention_01m96kq9zmerqa2996ptzf4rky
```


## Validation and Acceptance

The work is accepted when each IR-71 criterion is observed as follows.

AC-1 and AC-2: the new `keiro-test` cases publish eight rows enqueued in one
transaction, claimed three at a time, in enqueue order, for descending outbox ids and
for `deriveIdentity`-derived ids, under `PerKeyHeadOfLine` (one key) and
`PerSourceStream` (distinct keys). Observe these cases failing before the library
change and record that output in Surprises & Discoveries or the milestone's
Progress entry.

AC-3: the failure cases show rows one and two published, row three failed, and rows
four to eight unpublished during an explicit zero-claim pass in backoff, then delivered in order
once row three succeeds, under both policies.

AC-4: the `keiro-migrations-test` upgrade case shows existing rows numbered in
`(created_at, source_global_position NULLS LAST, outbox_id)` order and new rows
numbered above them. In Milestone 2, also exercise the IR's publication check
against a disposable upgraded store. Seed due pending rows with distinct explicit
timestamps before applying 0034, then open the same store with the updated library
and drain with `publishClaimedOutbox`. Assert the observed message IDs equal the
fixture's chronological order. Keep this integration check on the library side
so the migration package can still build independently.

AC-5: the `OrderingPolicy` haddock names the enqueue sequence and no longer mentions
`created_at`.

Beyond the request's criteria, the change must not weaken any existing guarantee, and
the evidence for each must be stated when the plan is closed:

Head-of-line gating and terminal release (ADR-37) are measured by the existing
`keiro-test` outbox cases, which must pass
unchanged, including the multi-row contiguous-run cases. Producer identity and replay (ADR-42) are
measured by the existing producer-identity cases in `keiro-test`; in addition confirm
that a `ProducerDuplicateIdentical` replay leaves the retained row's position in
`listOutbox` unchanged. Wire bytes are unaffected because no envelope column or Kafka
header changes: the diff to `rowColumns`, `unqualifiedRowColumns` and
`outboxRowDecoder` must be exactly one appended column, and
`Keiro.Integration.Event.integrationHeaders` must be untouched, which the existing
header and Kafka-record cases in `keiro-test` confirm. Schema verification (ADR-9) is measured by
`keiro-migrations-test`, including the lockfile and snapshot cases. Claim-path
performance is measured by the `outbox` guard of `just bench-regression`, whose `hotKey`,
`hotKeyNoLatency` and `multiKey` scenarios in `keiro/bench/Main.hs` drive
`publishClaimedOutbox` and therefore the changed claim query; `just verify` does not
run benchmarks, so a passing `verify` says nothing about performance. Those scenarios
enqueue through the ordinary insert path, so they also cover the cost of the identity
default on insert.


## Idempotence and Recovery

Every step except applying the migration to a real database can be repeated freely.
The test suites create throwaway PostgreSQL instances, so a failed run leaves nothing
behind. Regenerating the snapshot is deterministic.

`0034.sql` runs in the migration runner's transaction: if any statement fails the
whole migration rolls back and the table is unchanged. Until this plan's commits are
released, `0034.sql` may still be edited; recompute its lockfile line each time. Once a
release containing it is published it is immutable and any correction is a new
migration.

There is no down migration. Reverting source changes does not reverse an applied migration.
Old outbox SQL can still read and insert rows after 0034, but resuming an old
publisher restores timestamp/ID ordering. Keep publishers stopped if that would
violate delivery requirements. Use the upgraded operator tools with the migrated
schema: an old `keiro-ops` verifies its embedded schema and refuses mutations
on drift by default. Before rolling back other 0.28 components, consult the existing
0.27-to-0.28 upgrade edge for their separate compatibility requirements.


## Interfaces and Dependencies

No new library dependency. PostgreSQL identity columns (`GENERATED ALWAYS AS IDENTITY`)
are available in every PostgreSQL version Keiro supports; the expected-schema snapshot
targets version 18.

Schema after Milestone 1, in `keiro.keiro_outbox`:

```sql
enqueue_seq bigint NOT NULL GENERATED ALWAYS AS IDENTITY
```

with `keiro_outbox_claim_order_idx (enqueue_seq)`,
`keiro_outbox_head_of_line_idx (source, message_key, enqueue_seq)` and
`keiro_outbox_source_order_idx (source, enqueue_seq)` under their existing partial
predicates.

One exported type changes. `Keiro.Outbox.Types` gains

```haskell
newtype EnqueueSeq = EnqueueSeq {unEnqueueSeq :: Int64}
```

and `Keiro.Outbox.Types.OutboxRow` gains the field `enqueueSeq :: !EnqueueSeq` after
`outboxId`. Code that only reads `OutboxRow` fields keeps compiling; code that
constructs one must supply the new field. `Keiro.Outbox.Schema.claimOutboxBatch`,
`Keiro.Outbox.Schema.listOutbox`, `Keiro.Outbox.enqueueProducerEventTx` and
`Keiro.Outbox.enqueueIntegrationEventTx` keep their signatures; the lists the first two
return are now in `enqueueSeq` order. `OutboxMessage`, the enqueue input, does not gain
the field: callers never choose a sequence value. The `keiro-ops` outbox listing gains
a `seq` table column and an `enqueue_seq` JSON field. Applications that write to `keiro.keiro_outbox` with their own SQL keep working
as long as they do not name `enqueue_seq`, which `GENERATED ALWAYS` forbids.

The external reader contract is unaffected: this plan adds no view and changes no
versioned read schema.


## Revision Notes

2026-12-06: Exposed the sequence as `OutboxRow.enqueueSeq` and in the `keiro-ops`
listing, and moved the target release from 0.27.0.1 to 0.28.0.0. The first draft hid
the column only to stay within a patch release; the maintainer then said a breaking
change is acceptable for a better design. Purpose, Progress, Decision Log, Milestones 2
and 3, Validation, Idempotence and Interfaces were updated to match.

2026-12-07: Review added a publisher cutover, an observable blocked retry and
real producer inserts, and aligned migration checks and the upgrade edge with
the current 0.28.0.0 tree.
