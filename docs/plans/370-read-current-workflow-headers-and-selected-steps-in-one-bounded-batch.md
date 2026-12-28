---
id: 370
slug: read-current-workflow-headers-and-selected-steps-in-one-bounded-batch
title: "Read current workflow headers and selected steps in one bounded batch"
kind: exec-plan
created_at: 2026-12-27T20:19:56Z
intention: "intention_01mawjgexge6c9pj3wzfztnjtw"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-27T20:19:56Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T22:56:30Z
      verdict: "changes-requested"
      note: "M1 needs to distinguish malformed headers from misses before Compose collapses nulls. M3 must separate prepared BEGIN and COMMIT from point-read counts."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T23:29:03Z
      mode: "update"
      note: "Require malformed headers to fail decoding and distinguish transaction control from point reads while counting every batch statement."
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T03:27:00Z
      mode: "implement"
      note: "Implement the bounded current workflow session, PostgreSQL acceptance tests and library guidance."
---

# Read current workflow headers and selected steps in one bounded batch

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

An embedded application that already knows which workflows to inspect should
be able to ask for their current headers and just the step results it needs.
A completed header alone cannot tell the application whether a run succeeded
or was refused. For [IR-75](../improvement-requests/read-current-workflow-headers-and-selected-steps-in-one-bounded-batch.md),
give callers one PostgreSQL statement for up to 100 arbitrary name/id pairs
and eight shared step labels. A test using Keiro's public API will show that
100 scattered keys cost one read and that a concurrent restart never pairs a
header with steps from a different generation.


## Progress

- [x] M1 (2026-12-28 UTC). The public session returns ordered headers and selected steps. Five focused PostgreSQL examples passed, including point parity, count and UTF-8 limits, a malformed header and the 4 MiB header boundary.
- [x] M2 (2026-12-28 UTC). All 11 examples passed on migrated clones, including the two-pool rotation, real continue-as-new, exact escaped JSON sizing, read-only state comparison and missing storage. The session issues only the SELECT against the two workflow tables.
- [x] M3 (2026-12-28 UTC). All 12 batch examples and all 932 library examples passed. One execution matched 10, 200 and 1,000 point reads. The guide example compiled, strict document and changelog checks passed, and IR-75 records the unreleased implementation.


## Surprises & Discoveries

On 2026-12-27 a temporary Haskell probe reproduced the Keiro calls made
when all consumer checks succeed. In a fresh migrated test database it
seeded 1,000 headers, selected every tenth id and stored JSON null at each of
eight labels for those ids. On one connection it read headers, ran the eight
step lookups per key in a read-only repeatable-read transaction, then reread
the headers. The headers matched and all selected values were present.
PostgreSQL's prepared statement execution counters gave these deltas, excluding
setup, transaction control and the counter queries.

```text
keys   header reads   step reads   total
   1              2            8      10
  20             40          160     200
 100            200          800    1000
```

This establishes the current cost for matching instances. Missing or rejected
instances can short-circuit the consumer. This probe did not exercise the new
API, large journals or application policy.

On 2026-12-27 a review probe found that the existing `Compose` decoder
returns `Nothing` both when all required columns are SQL null and when
only one is null. The same probe measured two header reads, eight step
reads and one execution each of `BEGIN` and `COMMIT` for one key. Counting
all twelve as reads would inflate the baseline.

On 2026-12-28 UTC, the first implementation used a hash join over all
1,000 headers and scanned the 800 selected step rows 100 times to build
arrays. With both tables analyzed, `EXPLAIN (ANALYZE, BUFFERS) EXECUTE`
on the revised, driver-prepared statement showed 100 primary-key searches
by id and name and 800 step primary-key searches by id, name, generation
and label. The array aggregate consumed the selected rows in one pass
after the byte check. Selecting the oversized ninth label instead returned
one row and PostgreSQL reported the array aggregate as `never executed`.
Neither plan visited a journal or queue.


## Decision Log

On 2026-12-27, choose one parameterized, read-only statement exposed as a
Hasql session. A session is a program run on one PostgreSQL connection.
One statement gives the whole batch one snapshot, meaning a single view of
committed rows. It fits the consumer's existing pool and needs no new
transaction management, locks, indexes or writes.

On 2026-12-27, preserve duplicates and input order for both keys and labels.
Charge every occurrence to the limits. This keeps positional callers correct and prevents
duplicate inputs from bypassing the budget. Propose 256 KiB of input text and
4 MiB of returned variable data per call. IR-75 leaves the byte limits open. These
limits allow about 2.5 KiB per key and 5 KiB per result at full occupancy,
shared across the batch. They are read limits, never writer constraints.

On 2026-12-28 UTC, keep both exact lookups correlated with `LATERAL`
and `OFFSET 0`. Group selected results by key position once, ordering each
array by label position. A one-time condition on the materialized byte
decision gates the aggregate. This avoids repeated scans of selected
payloads and preserves the single all-null refusal row.


## Outcomes & Retrospective

The PostgreSQL counter test measured the following deltas after appending
1,024 unrelated 8 KiB steps and one oversized unselected result. Point reads
include both header passes. Each point run also executed one BEGIN and one
COMMIT. The batch executed no transaction control.

```text
keys   labels   point reads   batch executions   compared result slots
   1        8            10                  1                       8
  20        8           200                  1                     160
 100        8          1000                  1                     800
 100        1           300                  1                     100
 100        0           200                  1                       0
```

All headers and slots matched. The 100-key, eight-label case also took
one statement before adding the unrelated history. Selecting the oversized
result took one execution. Empty keys and each input refusal took zero.
The session contains no script or additional unprepared commands.

The single statement keeps the observation consistent without a writer lock.
The byte decision limits what crosses the connection while PostgreSQL must
still size selected JSON. ADR-28 and the durable workflow guide retain this
boundary. This is an unreleased library change. Downstream adoption and
release remain separate work.

Mori resolved this plan as complete and IR-75 as completed with its gate
cleared. The request validator repeated exactly the two pre-change errors,
IR-5 missing `supersededBy` and the unresolved origin of IR-41.


## Context and Orientation

The consumer in `mori://shinzui/shikigami/plans/168-discover-agents-and-follow-authorized-runs-across-the-deployment`
selects original admissions, which record which runs were first accepted.
Its `gatherAdmittedBatch` checks headers around the step reads and uses
`ingest-job` plus seven lifecycle labels for matching runs. It combines
facts with admissions by position. See
`mori://shinzui/shikigami/okf/friction-log/concepts/FRIC-165`.
Keiro should return facts only. Ownership checks, authorization, interpreting
values and limiting what a user sees remain application responsibilities.
This observation cannot protect a later write or make separate calls share a
snapshot. Leave downstream adoption, HTTP, CLI, feeds and releases out of scope.

At Keiro revision `d004ceb4`, `keiro/src/Keiro/Workflow/Instance.hs` defines
the 14-field `WorkflowInstanceRow` header. `lookupInstanceSession` selects
one `keiro.keiro_workflows` row by both id and name. A generation is the
number of the current run of that pair. Continuing as new rotates to another
generation while retaining the logical identity. The header supplies that
number even if its generation has no stored steps.
`keiro/src/Keiro/Workflow/Schema.hs` defines `lookupStepResultTx` with raw
arguments in **id, name, generation, label** order. Its table
`keiro.keiro_workflow_steps` indexes recorded results under exactly those four
columns, as defined in
`keiro-migrations/sql-migrations/2026-06-04-02-12-28-keiro-workflow-generation.sql`.
Its `result` is non-null PostgreSQL binary JSON (`jsonb`). JSON null is a
legitimate recorded value. Never infer the current generation from a maximum
step generation, default a missing instance to generation zero, or reconstruct
a journal stream name.

[Plan 275](275-add-cursor-paged-workflow-inspection-reads-for-the-http-surface.md)
introduced `keiro/src/Keiro/Workflow/Inspection.hs`. Its listing follows a
range, its counts lose individual identities, and its step page enumerates
one owner's labels. Neither those reads nor the conditional single-header
session answers this request. [Plan 317](317-bound-the-workflow-listing-cost-without-the-withdrawn-inspection-indexes.md)
preserved wide keys and the existing primary key. Keep those contracts intact.

[ADR-5](../adr/0005-workflow-awaits-fall-back-to-the-step-index-on-replay-misses.md)
establishes that the step index is updated with the journal append and
authoritative for generation-specific lookups.
[ADR-23](../adr/0023-workflow-discovery-is-exact-and-the-instance-row-is-the-complete-wake-ledger.md)
distinguishes runnable work from retained rows. Include parked, suspended and
terminal rows just as the point lookup does.
[ADR-27](../adr/0027-workflow-lifecycle-markers-are-append-only-and-first-writer-wins.md)
puts rotation and terminal arbitration in the writer. Observe their committed
results without acquiring the writer's locks.
[ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md)
keeps workflow SQL inside Keiro and the public inspection contract in its
owning library. [ADR-40](../adr/0040-inspection-surfaces-are-a-bounded-exception-to-the-no-ui-stance.md)
requires bounded inspection and isolation from ordinary runtime work. Keep
connection budgets and query deadlines with the host. Byte and row limits
alone cannot bound database execution time or memory.


## Plan of Work

### M1. Read a bounded selection through the public library

Start in `keiro/test/WorkflowInspectionSpec.hs` with a group named
`current workflow batch`. Use `withFreshStore` and `Pool.use store.pool`
as in the existing header examples. Write two steps through
`appendJournalEntry` for one workflow, including a JSON null. Pass a
second absent key, repeat the first key and request one present, one absent
and one null label. Compare each slot with the point APIs on stable data.
Run the focused command below. First the export should be missing. By the
end of M1 the public example, input boundaries, malformed header check
and one oversized-result example must pass on PostgreSQL.

Add the types and checked session in `keiro/src/Keiro/Workflow/Instance.hs`
beside `lookupInstanceSession`. Follow `instanceFields` for column order,
types and required fields, preserving each column's nullability until validation.
Re-export the checked interface from `keiro/src/Keiro/Workflow/Inspection.hs`.
Keep SQL and internal row shapes private. Follow the signatures below. Validate
counts by looking for a first excess element in each list. Check key count,
label count, then text in input order. Reject embedded zero characters, which
PostgreSQL text cannot carry. Count UTF-8 bytes of every name, id and label,
including duplicates. Stop at the first excess. Inspect at most the remaining
budget plus one character before encoding each field so an enormous rejected
value cannot force an equally large temporary encoding. Validate before the
empty-key shortcut. Invalid input and a valid empty key list issue no SQL.

Use `preparable` and `Session.statement` once, with a stable leading SQL
comment `/* keiro-workflow-batch-v1 */` for measurement. Encode parallel
name and id arrays derived from the same list of pairs and one label array
with `E.foldableArray (E.nonNullable E.text)`. Bind the response limit as
a 64-bit integer. Use the following stages in a single SELECT. A named
subquery in a WITH clause can be marked MATERIALIZED to evaluate its rows
once within that statement.

1. Expand paired arrays together with `unnest($1::text[], $2::text[]) WITH ORDINALITY`.
   Ordinality gives each occurrence its one-based input position. Left join
   on **both** key columns so an unmatched pair retains its position. Project
   the same explicit header columns as `lookupInstanceStmt`, once per key.
   Keep the position even for missing headers.
2. Expand labels separately with their own positions. For present headers
   only, pair each key position with each label position. Left join the step
   table by both identity fields, the **header's generation** and exact label.
   Keep key position, label position and nullable result. Empty labels
   yield no step rows. Never load a complete journal, consult discovery,
   or compare names and ids as two independent membership sets.
3. Sum header and result costs separately so labels cannot multiply header
   cost. Charge `octet_length` of id, name, status, last error and lease
   owner, and `octet_length(result::text)` for each present result, using
   PostgreSQL's UTF-8 JSON rendering. Convert lengths to bigint before
   addition. Charge SQL null and empty sums as zero. JSON null costs four
   bytes. Compare the combined sum to 4,194,304 before building any response
   array or sending payloads to the driver. Materialize the decision and
   gate the payload branch on success. On excess return one explicit refusal
   row with all payload columns SQL null. Avoid aggregating the entire
   batch into a JSON document. Sizing a selected JSON value still takes
   server work proportional to its representation.
4. On success return rows ordered by key position, one header with a
   `jsonb[]` of results ordered by label position per key. Construct the
   array from the gated step rows, preserving null slots. Use an empty
   typed array for zero labels or a missing header. Decode the array with
   `D.listArray (D.nullable D.jsonb)` inside a nullable column. SQL null in
   a slot means absent and JSON null decodes to `Just Null`.

Decode all 14 header columns individually with `D.column (D.nullable …)`
into a private row. Use `Hasql.Statement.refineResult` to validate the
whole result before constructing the public response. Accept a refusal
only as a single flagged row with all header columns and the array SQL
null. Otherwise require one unflagged row per key in consecutive position
order. Only an entirely null header with an empty array represents a miss.
For a hit, require the requested name and id, every required field from
`instanceFields` and exactly one array slot per label. Preserve optional
nulls and use `statusFromText` as in the point decoder. Reject every other
shape through Hasql's outer error channel. Never silently shorten a response
with `zip` or merge duplicate labels into a map.

Test the distinction in a dedicated disposable clone. Read a present and
an absent key together with zero labels, then drop the `NOT NULL` constraint
on `keiro.keiro_workflows.attempts` in that clone and set the present row's
`attempts` to SQL null. Repeat the same call. Assert that `Pool.use` reports
the header decoding failure for the entire batch. Zero labels ensure that
an array length mismatch cannot mask a decoder that silently returns a miss.

### M2. Prove snapshot, failure and boundary behavior

Extend the same group and rerun it after each fixture. Prove absence with
a missing header that still has a step row, a newer header with only older
steps, and two names sharing one id. Include a crossed name/id combination
that does not exist. Compare full headers including lease fields, timestamps,
retry information and `streamShare`. Exercise a suspended and a terminal
workflow, non-ASCII names, literal punctuation, duplicate keys and labels,
and empty labels. Include a real `runWorkflow` with `continueAsNew` as in
the rotated cursor example to check the actual writer's generation change.

For a controlled race, use `withFreshResourceStoresSameDatabase` from
`keiro-test-support/src/Keiro/Test/Postgres.hs` for two independent pools.
Prepare two owners at generation zero with a distinctive old value. On
the writer connection, in one test transaction advance both headers and
insert generation-one values, retaining the old rows. Use a signal between
threads to hold the commit until a reader returns the old pair. Release
the writer while repeating reads, then read once more after commit. Each
batch must equal the entire old or entire new pair, including the label
values and both generations. Require both endpoints. Use a bounded wait
and guaranteed cleanup for the writer. This atomic fixture isolates the
snapshot guarantee from real rotation followed by a separately committed
step, where a temporarily absent new step would be correct.

Check 100/101 keys and 8/9 labels, including repeated identical inputs.
Exercise embedded zero characters, empty keys with valid labels, and
empty keys with nine labels. Only the valid empty case returns `Right []`.
Test exactly 262,144 input bytes and one more with multibyte text, and the
same boundaries for the response at 4,194,304 bytes. Derive padding from
the actual PostgreSQL byte expressions. Cover one large header, one large
escaped JSON result, and many small values crossing the total only in
combination. Put an oversized value at another label and in a prior
generation. Neither may cause refusal. Assert the entire call fails on
a selected overflow, with no payload attached.

Run success and overflow inside a test-only read-only transaction on a
single connection. Compare headers, step rows and the owner's journal
before and after using the existing point and journal APIs. Verify the
statement text touches only the two workflow relations and has no lock,
claim, queue operation, mutation or writer function. Induce a real storage
error by renaming the step table in a separate disposable clone before a
nonempty read. Assert the outer `Pool.use` failure, never a successful empty
list, missing row or size refusal. M2 passes when all these fixtures succeed.

### M3. Measure the contract and document adoption

Add a `statement counts` example under the same group. Seed 1,000 headers,
select every tenth id and reverse the selection. Populate eight distinguishable
results per selected owner. Include real unrelated history via
`appendJournalEntry` with a fixed fixture, for example 1,024 distinct 8 KiB
steps on an unselected owner and a ninth step larger than the response
budget on a selected owner. Keep setup outside the measurements. On stable
data, measure the point baseline and the batch call separately. For the
baseline read all headers, run eight step lookups per present key in one
read-only repeatable-read transaction, then reread all headers. Compare
every header and optional result with the batch. Include a one-label
control and a header-only request.

Follow `scripts/workflow-counts-query-evidence.hs` and
`keiro/bench/ProducerIdentityBench.hs` for the PostgreSQL counters. In a
single `Pool.use` session snapshot `pg_prepared_statements` immediately
before and after each call. Take the difference of `generic_plans +
custom_plans` for each statement, treating a new entry as starting at zero.
Exclude the counter query from both measurements. For the point baseline
only, report the transaction's `BEGIN` and `COMMIT` separately from the
two header reads and eight step reads per key. Fail on any unexplained
execution. Measure the batch directly without a transaction wrapper.
Require exactly one execution of the marked statement and no other
executions, including transaction control, for valid nonempty input
even on a database-side size refusal. Require zero executions for empty
keys or rejected input. Inspect the session code for unprepared scripts
that the counters cannot see.

Use `EXPLAIN (ANALYZE, BUFFERS) EXECUTE` with the actual prepared name and
fixture parameters outside the counters. Check the plan for access by
paired key and all four step coordinates, no journal scan and no unbounded
payload aggregation. If unrelated history is being read, inspect estimates
after `ANALYZE` and reshape the joins before considering any schema change.
Record the observed counts and a short plan summary here.

Update the inspection section of `docs/user/durable-workflows.md` with a
small example, exact limits, absence cases, both error layers, host deadlines
and how to split larger inputs. Describe the public addition under Unreleased
in `keiro/CHANGELOG.md`. Extend ADR-28 with the owning library's single
snapshot and size contract. Refresh document timestamps and logs once per
material change. Keep the plan status in `mori/agent-plans.dhall` in sync.
Only after verifying all three criteria, record the implementation evidence,
completion timestamp and unreleased status in the linked IR-75 and its log.
M3 passes when the measurements below hold, the full library suite passes
and documentation checks have no new errors.


## Concrete Steps

Run from the repository root containing `cabal.project`. The test executable
in `keiro/test/Main.hs` already runs `WorkflowInspectionSpec.spec` against
a temporary migrated PostgreSQL suite. No running application or external
database is required. First establish the existing inspection baseline.

```bash
nix develop -c cabal test keiro:keiro-test --test-show-details=direct --test-options='--match Keiro.Workflow.Inspection'
```

For M1 through M3, run the new group after each change. Check that the named
examples actually ran. A filter selecting zero examples proves nothing.

```bash
nix develop -c cabal test keiro:keiro-test --test-show-details=direct --test-options='--match "current workflow batch"'
```

Expect a nonzero example count, zero failures and `Test suite keiro-test: PASS`.
After the documentation edits in M3, add each applicable log entry once.
Use the actual completion date when closing the request.

```bash
nix develop -c okf log add docs/user durable-workflows -m "Document bounded reads of current workflow headers and selected steps."
nix develop -c okf log add docs/adr --kind Update -m "Clarify the embedded workflow batch contract in ADR-28."
nix develop -c okf log add docs/improvement-requests --kind Completion -m "IR-75 completed under Plan 370 with one bounded workflow read per batch."
```

Run the following checks at the final boundary. For the request validator
compare with a pre-change run. At planning time IR-5 lacked `supersededBy`
and IR-41 had an unresolved origin. Track unrelated findings separately.
After changing the plan status refresh the local registry before checking
the target link.

```bash
nix develop -c cabal build keiro:lib:keiro keiro:test:keiro-test
nix develop -c cabal test keiro:keiro-test --test-show-details=direct
nix develop -c just user-documentation-validate adr-validate changelog-exports
nix develop -c okf validate docs/improvement-requests --strict --profile mori/improvement-requests-profile.dhall --profile-enforce --log-enforce
nix develop -c mori validate
nix develop -c mori register --local
nix develop -c mori path mori://shinzui/keiro/plans/370-read-current-workflow-headers-and-selected-steps-in-one-bounded-batch
nix develop -c mori improvement-requests show --project shinzui/keiro --id IR-75
nix develop -c mori improvement-requests validate --path .
nix develop -c git diff --check
```

Expect successful compilation, passing tests, valid document bundles,
the path to this file, no IR-75 findings and no whitespace errors.


## Validation and Acceptance

**AC-1.** With 1, 20 and 100 nonadjacent keys and eight labels, reproduce
10, 200 and 1,000 point reads respectively, accounting separately for one
`BEGIN` and one `COMMIT` per baseline run. Each batch must execute only the
marked statement once and return equal results on stable data.
Changing label count or unrelated history must leave the statement count
unchanged. The 100-key case must compare all 800 slots.

**AC-2.** For keys A, missing, A and labels absent, recorded-null,
recorded-null, the outer list contains two identical hits around one miss.
Each hit has the observed header and `[Nothing, Just Null, Just Null]`.
With zero labels the hit still contains its header. A partially populated
header missing a required field fails the entire call with an outer decoding
error. Two owners sharing an id remain distinct. The race must never
produce mixed generations across owners, stale values on a newer header,
or cross-owner values.

**AC-3.** At each limit the complete answer succeeds, subject to the other
limits. One over returns the corresponding typed refusal. Verify zero
statements for valid empty keys and invalid inputs, one refusal row without
values on output overflow, and an outer error on unavailable storage.
The read-only examples must leave journal, step and instance state unchanged
and the query must have no queue or lease side effects.


## Idempotence and Recovery

All writes in the tests belong to disposable database clones. Recreate
fixtures for retries, release any blocked writer in cleanup and let the
suite close its own pools. Use separate fresh clones for the malformed
header and the intentional storage failure. Never relax constraints or
rename tables in a shared database. If a race fails, retain
the observed header and label positions and check the writer's commit
boundary before changing expectations. If counts differ, verify the counters
and measured call used the same connection. Retry a refused large batch in
smaller chunks only at the caller's discretion. Each chunk observes its own
snapshot and even a single value may be too large. There is no migration
or data rollback. Existing consumers can keep using the point APIs.


## Interfaces and Dependencies

Expose the following additive interface through `Keiro.Workflow.Inspection`.
Use the abstract identity types and `mkWorkflowIdentity` from
`keiro/src/Keiro/Workflow/Types.hs`. Keep `InspectionError` unchanged for
existing page callers. Give the new types equality and display instances
for tests. Never put payloads or input text in refusal constructors.

```haskell
data WorkflowBatchError
  = TooManyWorkflowKeys
  | TooManyWorkflowLabels
  | InvalidWorkflowBatchText
  | WorkflowBatchInputTooLarge
  | WorkflowBatchResultTooLarge
  deriving stock (Eq, Show)

data CurrentWorkflow = CurrentWorkflow
  { header :: !WorkflowInstanceRow
  , selectedResults :: ![Maybe Value]
  }
  deriving stock (Eq, Show)

validateWorkflowBatch
  :: [(WorkflowName, WorkflowId)] -> [Text]
  -> Either WorkflowBatchError ()

lookupCurrentWorkflowsSession
  :: [(WorkflowName, WorkflowId)] -> [Text]
  -> Session.Session (Either WorkflowBatchError [Maybe CurrentWorkflow])
```

The checked read calls the pure validator internally. Export named constants
for 100 keys, eight labels, 262,144 input bytes and 4,194,304 response
bytes. A valid empty key list returns `Right []`. An absent workflow is
`Nothing` and has no result list. A present workflow has exactly one slot
per label, with no echoed labels. The variable-byte cap excludes protocol
framing, array metadata and fixed-width fields, whose counts are bounded
by 100 headers and 800 slots. It is neither an application JSON size limit
nor a heap estimate. Preserve database, connection and decoding errors in
the existing Hasql error channel outside the inner `Either`. Use the
existing dependencies and exposed modules in `keiro/keiro.cabal`.
No new package, version bound, schema object or parent plan is required.

Revision on 2026-12-27. Preserve header nulls until validation so malformed
rows cannot appear absent. Separate transaction control from baseline
reads so the comparison keeps the one-statement batch guarantee explicit.
