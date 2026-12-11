---
id: 365
slug: prevent-two-workflow-identities-from-sharing-one-journal-stream
title: "Prevent two workflow identities from sharing one journal stream"
kind: exec-plan
created_at: 2026-12-10T03:08:27Z
intention: "intention_01m9enj4v5e5z8ek8vm51j02wy"
master_plan: "docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-10T03:08:27Z
  reviews:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T21:45:46Z
      verdict: "changes-requested"
      note: "Pre-implementation round: index design sound; unmapped violation retried for ever; performance acceptance could not fail"
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T21:45:46Z
      mode: "update"
      note: "Applied review corrections; named refusal mandatory; discriminating performance acceptance"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-11T05:28:03Z
      mode: "implement"
      note: "M1: reproduction spec and BUG-25 filed"
---

# Prevent two workflow identities from sharing one journal stream

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

A Keiro workflow instance is identified by a name and an id, and its journal lives in an
event stream named `wf:<name>-<id>`. Both parts may contain `-`, so the name
`order-fulfillment` with id `x` and the name `order` with id `fulfillment-x` are two
different, valid identities with one stream, `wf:order-fulfillment-x`. Today both run. Each
replays the other's recorded step results, and when one finishes and is collected its
collection deletes the other's journal.

After this change the database admits at most one live workflow identity per journal
stream. Starting the second identity fails at once with a named error and writes nothing.
A database that already holds such a pair is told so by `keiro-ops preflight stored-data`
before the upgrade; the upgrade migration marks every member of the pair, stops the active
ones with a reason an operator can read, and from then on collection of one member can
never delete a stream another member or a later workflow uses. No stream is renamed and no
identity that runs correctly today changes a byte of its journal, step keys or timer ids.

You can see it working by running the new test module: before Milestone 2 its first case
fails by showing one workflow returning the other's step result; after Milestone 2 the
second start raises `WorkflowStreamShared`; after Milestone 3 a seeded pair survives
collection of either member with the other's rows and the stream intact until the last one
goes.


## Progress

- [x] M1. The collision is reproduced by a test that fails for the stated reason, and a bug
  report with the transcript is filed and validates. Completed 2026-12-11: BUG-25, with
  both cases failing as stated (`Completed 1` where `Completed 2` was expected; the
  shared stream gone after collecting one member) and now pending with the handle.
- [x] M2. Migration `0035` and the named start refusal: a second identity for an occupied
  stream fails with `WorkflowStreamShared`, the first is untouched, and the migration marks
  and parks a seeded pre-existing pair. Completed 2026-12-11. The snapshot diff is the
  four expected lines and the `NOT NULL` line. `keiro-test` (855 examples, 1 pending: the
  M3 collection case), `keiro-migrations-test` (35), `keiro-ops-test` (78) and
  `keiro-ops-http-test` (72, its wide-key rows still insert) pass.
- [x] M3. Marked rows are never resumed or resurrected, and collection follows the
  representative rule (a duplicate never deletes the stream; the representative goes last). Completed 2026-12-11. The M1
  collection case passes, no longer pending; `keiro-test` 858 examples with none pending,
  `keiro-ops-test` 79, `keiro-ops-http-test` 72.
- [x] M4. `keiro-ops preflight stored-data` reports shared streams on a 0.27 schema and a
  0.28 schema, and `wf show` prints the reason. Completed 2026-12-11. Category 6 is two
  categories, `shared-workflow-journal-stream-active` (blocking) and
  `shared-workflow-journal-stream-terminal` (informational), following plan 361's
  active/terminal split for parked identities, because a finding's blocking flag is fixed
  per category. `keiro-test` 859, `keiro-ops-test` 80, `keiro-ops-http-test` 72 pass;
  `preflight --help` still lists one command.
- [x] M5. Performance evidence recorded in Outcomes: insert and update buffer counts, index
  size, six alternating pairs of the appending `workflow` cells, the statement inventory,
  and migration duration on a seeded table. Completed 2026-12-11. Paired medians 1.016, 1.003 and
  1.018 (ceiling 1.05); insert +3 and update +2 buffers; heap-only on both; `0035` 1.33 s on
  one million rows. The backlog eligibility plan loses parallelism; the owner accepted the
  cost (Decision Log). `GUARD(workflow)=0`, `BENCH_REGRESSION=PASSED` at `9eeb346b`.
- [x] M6. ADR, changelogs, upgrade edge, Haddock, bug report closed; `just verify` passes.
  Completed 2026-12-11. ADR-70 gains "One live identity per journal stream"; BUG-25 is
  `fixed`; `nix develop -c just verify` exits 0.


## Surprises & Discoveries

Found while implementing, 2026-12-11.

- The arbiter-index behaviour is now observed, not only documented. On PostgreSQL 18.6, in
  a scratch table with a primary key and a unique expression index over
  `name || '-' || id`, an insert with a new primary key whose expression collides raises
  `23505 duplicate key value violates unique constraint "w_key"` under both
  `ON CONFLICT (id, name) DO NOTHING` and `DO UPDATE`, and an insert whose primary key
  exists takes the `DO UPDATE` path with no error. The message carries the constraint name
  in double quotes, as the recognizer of M2 expects.
- The bug handle is BUG-25. The bug-report index still showed BUG-21 to BUG-23 as
  `confirmed` although their reports say `fixed` (plan 358); the M1 commit corrects those
  rows beside the BUG-25 row.
- The M1 test module's describe label is "workflow stream collision", so the plan's
  `--match "stream collision"` selects it.
- A crashed resume run is paced: the crash record sets `next_attempt_at`, and the next
  passes report `paced = 1` until it elapses. "Ends `failed` after exactly
  `maxAttempts` passes" holds only when the backoff has elapsed between passes, so the
  crash-budget test clears `next_attempt_at` after each pass. It then fails the parent on
  the fifth pass with `transientErrors = 0` in every pass, and the first pass's
  `last_error` is `WorkflowStreamShared "parent" "p-1" "wf:parent-p-1"`. Without the
  conversion the same pass reports a transient error and never consumes an attempt.
- `Exception WorkflowError` had no `displayException`, so the instance now defines one
  that renders `WorkflowStreamShared` and keeps `show` for the other constructors. To keep
  `Types.hs` to the constructor, its Haddock and that instance, the recognizer and the
  wrapper live in a new internal module, `Keiro.Workflow.StreamShare`; `Keiro.Workflow`
  re-exports `workflowStreamSharedFromStoreError`.
- After M2 the M1 collection case can no longer build its pair through `runWorkflow`,
  because the index refuses the second identity. M3 seeds the pair the way `0035` marks
  it (the first identity's run writes the stream; its row becomes the duplicate, 2, and
  `("order", "fulfillment-x")` is inserted as the representative, 1, because
  `order` < `order-fulfillment`). That is the state an upgraded database holds.
- `WorkflowGcCandidate` gained `streamShare`, because `deleteWorkflow` needs the value
  and the candidate is what the pass hands it; `ResurrectOutcome` gained
  `WorkflowSharesJournalStream`, decided from the `lookupInstance` row that
  `resurrectFailedWorkflow` already reads. The `keiro-ops wf resurrect` preview reports
  the same code before `--force`. Both are public types and go in the changelog.
- "A database migrated only to `0033`" is tested by dropping `stream_share` (and with it
  both indexes of `0035`) from a fresh database's `keiro_workflows`, because the test
  support creates databases at the current migration; `0034` touches only the outbox, so
  the table is then as `0033` left it.
- `Inspection.instanceToJson` gains `stream_share`, the one additive field on the
  instance view, so `wf show --json`, `wf list --json`, the header view and the HTTP
  workflow view all carry it.
- The `keiro-ops` header image (`lookupInstanceConditionalStmt`) gains `stream_share`,
  so a cached header image from before the upgrade differs from the new one once and is
  re-sent; nothing else in the image changes.
- Milestone 5 found that the collection condition as drafted,
  `NOT (w.stream_share = 1 AND EXISTS (…))`, is planned as a hashed SubPlan. A SubPlan is
  parallel-restricted, so on a backlog where every row is eligible the eligibility
  statement loses its parallel plan and takes 2.9× the baseline's wall time with the same
  buffers. The selective case is unchanged. A correlated `NOT EXISTS` form keeps the
  parallel plan at 1.24×. Recorded in Outcomes; stopped for the owner, as M5 requires, who
  kept the drafted form (Decision Log).
- The three-member case shows that a refusal is raised by each later identity's own run:
  `("a-b", "c-x")` and `("a-b-c", "x")` each raise `WorkflowStreamShared` naming
  themselves and `wf:a-b-c-x`, because each had no instance row yet.

Found in the pre-implementation review of 2026-12-10, by reading the tree at `7d410f36` and
the `kiroku-store` source in the local corpus (`mori://shinzui/kiroku`, version 0.13.0.2;
`keiro/keiro.cabal` pins `^>=0.13.0.1`). Nothing was built or run. These correct the
drafting notes that follow.

- An unmapped violation is retried for ever by the resume worker, so the named refusal is
  not optional. `advance` in `keiro/src/Keiro/Workflow/Resume.hs` (lines 500 to 507) wraps
  the run in `Error.catchError @StoreError … (\_ e -> pure (AdvTransient e))`, and
  `handleAttempt` (line 536) only logs and counts an `AdvTransient`; it does not consume
  the crash budget. Only an exception caught by `catchSync` becomes `AdvCrashed` and counts
  toward `maxAttempts`. A parent that spawns a colliding child through the resume worker
  would therefore loop on a raw `StoreError`. The conversion to the `WorkflowStreamShared`
  exception must happen inside `runWorkflowWith` and `runChildWorkflow`, which is inside
  that `catchError`.

- How the violation surfaces is established. `runTransaction` runs
  `runTxOnPool … TxSessions.transaction` (`kiroku-store/src/Kiroku/Store/Effect.hs`, line
  550) and maps the hasql error with `mapTransactionUsageError`; a `23505` whose constraint
  is not one of kiroku's own becomes `UnexpectedServerError "23505" message`, where
  `message` is PostgreSQL's primary message (`kiroku-store/src/Kiroku/Store/Error.hs`,
  `mapUniqueViolation`; `kiroku-store/test/Test/UniqueViolationMapping.hs`, "does not
  classify a transaction constraint lookalike as a duplicate"). The message is `duplicate
  key value violates unique constraint "keiro_workflows_stream_key"`. kiroku itself
  recognizes its constraints by the exact quoted name in that message, so doing the same
  here is the store's own convention, not free-text parsing. The quoted name is not
  translated by `lc_messages`; the words around it are, so match the quoted name only.
  `isTransientStoreError` in `keiro/src/Keiro/ProcessManager.hs` already classifies
  `UnexpectedServerError` as not transient.

- A helper "at the four insert sites" cannot be written without changing public
  signatures. `appendJournalWithMetadata` (`Journal.hs`, line 152), `claimInstance`
  (`Instance.hs`, line 405) and `cancelAwakeable` (`Awakeable.hs`) have only `Store :> es`
  (and `IOE`), not `Error StoreError :> es`, so they cannot catch a store error.
  `runWorkflow`, `runWorkflowWith` (`Workflow.hs`, lines 502 and 525) and
  `runChildWorkflow` (`Child.hs`, line 309) do have it, and every journal append and every
  `spawnChild` runs inside one of them.

- The fourth insert site is `cancelAwakeable` (`Awakeable.hs`, line 403), not an "owner
  wake"; awakeable signals reach the row through the journal append like any other step.
  `spawnChild`'s transaction (`Child.hs`, lines 208 to 219) is its own `runTransaction`
  inside the body of the parent's spawn step, not the transaction of the parent's journal
  append; a violation rolls back the child registration and the child row together and the
  parent's spawn step is not journaled.

- In the journal append the order inside the one transaction is stream append, step-index
  row, then the instance upsert (`Journal.hs`, lines 126 to 136), so a violation is
  detected after the events are written and the rollback removes them. No path commits an
  event before the instance row.

- Members of a shared group do not always replay wrongly. `loadJournal` ignores lifecycle
  markers and keys the map by step name, and the terminal check reads the step index, which
  is keyed by identity. Two definitions whose step names are disjoint therefore run
  correctly today on one stream until one of them is collected. The migration stops them
  as well, because nothing can tell the two cases apart from the rows. This is a deliberate
  stop of workflows that may be running correctly, and the changelog and edge must say so.

- A stopped row can still be run by a direct call. Discovery and resurrect are filtered in
  Milestone 3, but an application that calls `runWorkflow` itself for a marked identity is
  not refused: run entry reads the step index (`currentGeneration`, `terminalMarkers`), not
  the instance row. Wake sources (a signal, a timer fire, a child completion) also still
  append to a marked row's stream. Milestone 3 now gates the claim, which costs nothing;
  refusing a direct run needs a statement at run entry and is left to the owner (Decision
  Log).

- The upgrade edge does not tell operators to stop workflow workers. Its only such sentence
  (`blueprints/keiro-upgrade/migrations/0.27.0.0-to-0.28.0.0.md`, line 9) is about outbox
  publishers. Milestone 6 must add the instruction.

- `replay.steps-16` appends nothing (`keiro/bench/WorkflowBench.hs`, line 96 fails the
  benchmark if a row was appended), so it never runs the instance upsert and is not
  evidence about it. `fresh.steps-16`, `suspend.await-1` and `patch.steps-4` each use a new
  workflow id per iteration and do run the insert, the per-step upserts and a status
  transition. The committed baseline rows have two-standard-deviation spreads of 33% to 46%
  of their means (`keiro/bench/baseline-workflow.csv`), so "intervals of one standard
  deviation overlap" would accept a large slowdown. The guard measures with `-j1
  --time-mode wall --hide-progress --stdev 5 --timeout 10s --csv <file>`
  (`scripts/bench_guard.py`, line 185); `bench_guard.py` takes only a group name and has
  no option to compare two arbitrary revisions.

- `keiro-ops-http/test/Main.hs` (lines 398 and 404) inserts instance rows whose names are
  2,000 three-byte characters and 2,700 bytes long. A B-tree entry is limited to about a
  third of a page; the primary key accepts these because the values compress. The new
  expression index stores the concatenation and must accept them too; the `keiro-ops-http`
  suite is the check.

- The claim that `ON CONFLICT (workflow_id, workflow_name)` leaves other unique indexes
  free to raise, and that an existing row is updated without probing them, is PostgreSQL's
  documented arbiter-index behaviour and was not observed here. Milestone 2's first test is
  what observes it.

Found while drafting on 2026-12-09, by reading the tree at `7d410f36`. Nothing was built
or run.

- The collision corrupts replay, not only collection. `loadJournal`
  (`keiro/src/Keiro/Workflow.hs`, about line 873) reads the whole stream
  `workflowGenerationStreamName name wid gen` and folds every `StepRecorded key value`
  event into a map keyed by the step name alone. The event carries no workflow name. Two
  identities that share a stream therefore hydrate each other's step results, and a step
  with the same name in both is taken from whichever identity recorded it last. Snapshots
  are keyed by the stream as well (`lookupWorkflowSnapshot journalName`).

- The step index does not collide. `keiro.keiro_workflow_steps` has the primary key
  `(workflow_id, workflow_name, generation, step_name)` (migration `0008`), and the
  instance table `keiro.keiro_workflows` has `(workflow_id, workflow_name)` (migration
  `0011`). So the two identities keep separate index and instance rows while their events
  interleave in one stream, which is why nothing has ever refused the second one.

- There is no single "start". An instance row is first written by whichever of four
  statements runs first: `upsertInstanceTx` inside every journal append
  (`keiro/src/Keiro/Workflow/Journal.hs`, `prepareJournalAppendWithMetadata`, in the same
  transaction as the stream append and the step-index row); `ensureInstanceStmt` in
  `claimInstance` (`keiro/src/Keiro/Workflow/Instance.hs`); `upsertInstanceTx` in
  `spawnChild` (`keiro/src/Keiro/Workflow/Child.hs`, about line 214, inside the parent's
  spawn-step body); and `upsertInstanceTx` in `cancelAwakeable`
  (`keiro/src/Keiro/Workflow/Awakeable.hs`, about line 403). The journal append uses
  `AnyVersion`, so the stream itself cannot refuse a second writer. The one thing all four
  share is the insert into `keiro.keiro_workflows`, so that table is where uniqueness can
  be enforced across processes.

- Only the stream name is ambiguous. The other derived keys were checked:
  `deterministicJournalId` (`Journal.hs`) and `sleepTimerId`
  (`keiro/src/Keiro/Workflow/Sleep.hs`) join name and id with `:`, which neither a
  definition name nor an id may contain in 0.28.0.0, so they differ for the two
  identities. Awakeables are allocated UUIDs and their rows store the owner's name and id
  in separate columns; child links and timers do the same. Generation streams append
  `#<g>` to the same base, so they share exactly when the base does and need no separate
  rule. `workflowStepLockKey` (`keiro/src/Keiro/Workflow/Schema.hs`) joins with `/`, which
  both parts admit, so two unrelated identities can derive one advisory-lock key; that
  only orders two writers that did not need ordering and is left alone.

- More than two identities can share a stream: `wf:a-b-c-x` is `(a, b-c-x)`, `(a-b, c-x)`
  and `(a-b-c, x)`. The design below handles a group, not a pair.

- pg-migrate runs each migration file in one transaction unless the file starts with the
  comment `-- pg-migrate: no-transaction` (`keiro-migrations/test/Lint.hs`, header
  comment). No migration in `keiro-migrations/migrations/` uses it today.

- Every update of an instance row that changes `status` is already a non-HOT update,
  because `status` is a key of `keiro_workflows_active_idx` and `keiro_workflows_gc_idx`.
  PostgreSQL then writes a new entry in every index of the table, so a new index on this
  table costs one more index entry on each suspend, wake and terminal transition, not only
  on the first insert. The performance acceptance measures this.

- `docs/plans/361-make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade.md`
  parks a workflow by setting `status = 'suspended'`, `wake_after = NULL` and `last_error =
  'parked: <reason>'`, with no marker column, because its reasons are a pure function of
  the stored key. Sharing a stream is not a function of one key, so this plan needs a
  column.


## Decision Log

- Decision: enforce uniqueness with a partial unique index on the instance table over the
  expression `workflow_name || '-' || workflow_id`, added by migration `0035`.
  Rationale: it is the only write every start path shares, it is serialized by PostgreSQL
  across every process using the database, and a violation aborts the transaction that
  also holds the first journal append, so nothing reaches the stream. Rejected: a
  no-stream expected version on the first append (the append path cannot know which
  append is first without a query per step, and generation streams and child spawns start
  elsewhere); a separate key table (an extra statement on every upsert).
  Date: 2026-12-09

- Decision: do not refuse definition names that are hyphen-prefixes of one another, in the
  registry or in `keiro-dsl check`.
  Rationale: `order` and `order-fulfillment` are natural names and collide only if an id
  of the first begins with `fulfillment-`, which UUID ids never do. Refusing the pair
  would stop identities that run correctly today, the check sees one process and not the
  database, and `WorkflowRegistry` is a plain `Map` with no constructor to put it in. The
  owner may ask for a `keiro-dsl check` warning later; it would need a diagnostic code
  from the plans that own `DiagnosticCode`.
  Date: 2026-12-09

- Decision: do not change the stream-name encoding.
  Rationale: the stream name is stored data and the journal's replay identity; a new
  encoding for new instances would need every reader, the collector, inspection and
  `keiro-ops` to try two names. Nothing in the code offers a safe route.
  Date: 2026-12-09

- Decision: record membership of a pre-existing shared stream in a new column
  `stream_share smallint NOT NULL DEFAULT 0` (0 not shared; 1 the group's representative,
  which stays inside the unique index and so keeps the stream key reserved; 2 a duplicate,
  outside the index).
  Rationale: a unique index cannot be built over duplicates, and excluding every member
  would let a third, new identity take the key and replay the contaminated stream. Keeping
  one member in the index reserves the key until the whole group is gone.
  Date: 2026-12-09

- Decision: the migration stops active members of a shared group in the representation of
  plan 361 (`suspended`, no wake hint, `last_error` beginning `parked: `), and the runtime
  treats `stream_share > 0` as the fact, not `last_error`.
  Rationale: a later wake may overwrite `last_error` and `status` through the unchanged
  upsert; changing that statement would touch the per-step path. Discovery and resurrect
  filter on the column instead, which costs no statement. The count an operator sees is
  the migration's notice and the preflight category; the `keiro.workflow.parked` counter
  of plan 361 counts transitions made by a worker and is not incremented by SQL.
  Date: 2026-12-09

- Decision: collection never deletes the stream for a duplicate, and collects the
  representative only when no duplicate of its group remains.
  Rationale: this needs no lock between collectors and cannot delete a stream another row
  uses. Rejected: "delete the stream when no sibling is visible", which two concurrent
  collectors can both pass or both fail.
  Date: 2026-12-09

- Decision: one transactional migration with `lock_timeout` set to five seconds, not
  `CREATE INDEX CONCURRENTLY` in a no-transaction file.
  Rationale: the marking update and the index must see the same rows; a concurrent build
  racing a 0.27 worker that creates a new pair fails and leaves an invalid index. The
  cost is that workflow appends wait while the migration runs; M5 measures it and the
  edge states it. The owner may overturn this if the measured time is unacceptable.
  Date: 2026-12-09

- Decision: acceptance thresholds for the paired runs are 1.05 on the mean, or overlapping
  intervals, the form
  `docs/plans/362-close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock.md`
  uses.
  Rationale: the change adds index maintenance and no statement, so a small ceiling is
  the honest one. This is a proposal awaiting the owner, as the parent MasterPlan says of
  every such threshold.
  Date: 2026-12-09

- Decision: convert the violation to `WorkflowStreamShared` in one place, a wrapper inside
  `runWorkflowWith` and `runChildWorkflow`, not at the four insert sites, and treat the
  conversion as part of Milestone 2's acceptance, not as optional.
  Rationale: the insert sites lack `Error StoreError :> es`, and without the conversion the
  resume worker classifies the store error as transient and retries for ever (see
  Surprises & Discoveries). `claimInstance` and `cancelAwakeable` called outside a run
  surface the raw `UnexpectedServerError "23505"`; both can insert only when no row exists,
  which discovery and awakeable ownership make unreachable in practice, and a pure exported
  recognizer lets a caller name it. This replaces the earlier "prototype first, stop and
  ask" wording and the statement that the tree is safe with the index alone.
  Date: 2026-12-10

- Decision: the performance acceptance rests first on counted work (buffers, index
  entries, a statement inventory) and second on six alternating timing pairs judged by the
  median ratio. The "intervals overlap" clause is removed, and `replay.steps-16` is kept
  only as a control.
  Rationale: the cells' recorded spreads are a third to a half of their means, so an
  overlap rule cannot fail, and the replay cell does not execute the changed statement.
  The 1.05 ceiling stays a proposal for the owner; a median between 1.05 and 1.10 is
  inconclusive.
  Date: 2026-12-10

- Decision: the claim statement refuses marked rows (`AND stream_share = 0`), and a direct
  `runWorkflow` call for a marked identity is not refused in this plan.
  Rationale: the claim gate adds no statement and closes the resume worker completely. A
  direct-run refusal needs either one primary-key lookup at every run entry or a
  `RETURNING stream_share` on the per-step upsert; both touch paths the owner asked to keep
  free of regression, so the choice is the owner's. Until then the changelog states that a
  marked workflow must not be driven by hand.
  Date: 2026-12-10

- Decision: keep the draft's rule that the migration stops every active member of a shared
  group, including pairs whose step names are disjoint and which replay correctly today.
  Rationale: the rows do not show which case a group is in, and either member's collection
  was unsafe. The owner may instead choose to mark without stopping (the collection rule
  alone already protects the stream) and let the preflight report them; that is recorded
  as an open decision, and the stop is listed as a breaking change.
  Date: 2026-12-10

- Decision: the owner confirmed this plan's defaults on 2026-12-10, with the instruction to
  be careful with performance regressions. Confirmed: a direct `runWorkflow` call on a
  marked row is documented and not refused, so no statement is added at run entry or to the
  per-step upsert; every active member of a shared group is stopped; one transactional
  migration with a five-second `lock_timeout`; a rolling upgrade across `0035` is
  unsupported; no `keiro-dsl check` warning for hyphen-prefix names; and the 1.05 ceiling
  is the acceptance ceiling, no longer a proposal.
  Rationale: each default is the choice that adds no work to a per-step or per-run path.
  Entries above that say a choice is "left to the owner" or "a proposal awaiting the
  owner" are settled by this one. A measured result above a ceiling is still a stop: record
  it and ask, do not raise the ceiling.
  Date: 2026-12-10


- Decision: keep `NOT (w.stream_share = 1 AND EXISTS (…))` in the eligibility statement
  and accept that a backlog in which most rows are eligible is planned serially.
  Rationale: Milestone 5 measured 292 against 102 ms on one million eligible rows with the
  same buffers; the retention-window case keeps the same plan and buffers. The owner
  judged the backlog an edge case of a background path and chose no change over the
  correlated `NOT EXISTS` form (127 ms, one more plan node) and over a filter plus a
  separate representative pass (one more statement on every pass).
  Date/Author: 2026-12-11, owner (answer to the M5 stop), recorded by claude-opus-5-5.

## Outcomes & Retrospective

### Completion (2026-12-11)

At most one live workflow identity names a journal stream. Migration `0035` adds
`stream_share` and the unique index `keiro_workflows_stream_key`; a start whose stream
another identity holds fails with `WorkflowStreamShared` and writes nothing, and a child
refused this way fails its parent within the crash budget. Groups that already shared a
stream are marked, their active members parked, and marked rows are never discovered,
claimed or resurrected; collection deletes a shared stream only with its last member. The
stored-data preflight reports shared streams on a 0.27 or 0.28 schema, and `wf show`
reports the reason. BUG-25 is fixed; ADR-70 records the rule.

Guarantees: `keiro-dsl` unchanged (`git diff --stat 95ea854c..HEAD -- keiro-dsl` empty);
`Types.hs` gains only the constructor, its `displayException` and Haddock;
`Instance/Schema.hs` and `Journal.hs` unchanged; `just verify` (conformance corpus and
generated-name policies included) passes. Two 0.27.0.0 behaviours change and are listed as
breaking: the migration stops active members of shared groups, and a start is refused
while another identity holds the stream.

Performance: the paired workflow medians and the counted work pass, as below. One
criterion does not: on a backlog where most rows are eligible, collection eligibility
loses its parallel plan (292 against 102 ms, equal buffers). The owner accepted that cost
rather than change the statement.

Lesson: a correlated condition written as `NOT (a AND EXISTS …)` is not pulled up into an
anti join; PostgreSQL plans it as a hashed SubPlan, which is parallel-restricted. Statements
whose baseline plan is parallel should express such a condition as a top-level
`NOT EXISTS`, or be measured on a backlog-sized table before review.

### Milestone 5 performance evidence (2026-12-11, stopped for the owner)

Baseline B = `95ea854c` (M1, before any runtime or migration change), candidate =
`9eeb346b` (M4). Apple M5 Ultra, GHC 9.12.4, PostgreSQL 18.6. Raw CSVs, logs and probe
SQL are in the session scratchpad and are not committed.

Timing, six alternating pairs of the `workflow` cells, each run under the release
workspace lock with the guard's own options (`-j1 --time-mode wall --stdev 5 --timeout
10s +RTS -N2`). Load average 1.6 to 2.8 throughout; no cell timed out. Ratio is candidate
mean over baseline mean:

| Cell | Pair 1 (C,B) | 2 (B,C) | 3 (C,B) | 4 (B,C) | 5 (C,B) | 6 (B,C) | Median | Ceiling |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `fresh.steps-16` | 1.028 | 1.030 | 0.946 | 1.011 | 0.964 | 1.021 | **1.016** | 1.05 |
| `suspend.await-1` | 1.021 | 1.012 | 0.988 | 0.995 | 1.007 | 0.999 | **1.003** | 1.05 |
| `patch.steps-4` | 1.024 | 1.012 | 1.074 | 1.007 | 1.027 | 0.968 | **1.018** | 1.05 |
| `replay.steps-16` (control) | 1.022 | 1.009 | 0.960 | 1.018 | 1.031 | 1.018 | 1.018 | 0.95–1.05 |

Means in microseconds, baseline / candidate per pair: `fresh` 6051.6/6219.7,
5948.3/6124.6, 6549.4/6192.5, 6168.4/6236.1, 6217.1/5992.0, 6192.7/6324.9; `suspend`
1115.6/1139.2, 1129.0/1142.3, 1170.1/1156.5, 1134.5/1128.6, 1119.2/1127.5, 1134.1/1133.4;
`patch` 3451.5/3532.6, 3455.3/3497.7, 3464.1/3720.5, 3469.1/3493.5, 3458.9/3552.0,
3661.2/3542.9; `replay` 325.8/333.0, 329.0/332.1, 346.5/332.5, 324.8/330.6, 323.1/333.2,
325.4/331.3. Passes.

Counted work, on one million completed rows (`md5(g)`, `order-fulfillment`) plus one
running row. The scratch database `keiro_365_scratch` was migrated to `0034` with the
baseline worktree's `keiro-migrate`, seeded, and probed with the baseline statement text;
ten shared groups were added, `0035.sql` applied, the groups deleted, and the database
probed with the candidate text. The two plain-database comparisons put the probe rows on
different heap pages (the free-space map sent the baseline's to nearly full early pages),
so the buffer and heap-only figures below come from `keiro_365_base0034`, a
`CREATE DATABASE … TEMPLATE keiro_365_scratch` clone with `stream_share` dropped (which
drops both new indexes): identical heap pages, the baseline schema.

- First insert (`INSERT … ON CONFLICT DO NOTHING`), warm, same session after 2,000 filler
  rows so both write the end page: 9 shared buffers on the baseline schema, 12 on the
  candidate (+3; ceiling +5). Passes.
- Status transition (`UPDATE … SET status`), same conditions: 10 and 12 (+2; ceiling +5).
  Passes.
- Per-step update (`SET updated_at = now()`) on rows on a page with free space: three
  updates raise `n_tup_upd` by 3 and `n_tup_hot_upd` by 3 on both (baseline 0 → 3,
  candidate 19 → 22), each new version on the same page. Heap-only on both. Passes. (The
  first probe on the clone put each row on a page with one free slot; there the update
  was not heap-only, which the plan anticipates and which holds on either side.)
- Discovery, with 5,000 active rows on both sides: the same Bitmap Heap Scan over a
  BitmapOr with one added filter `stream_share = 0`; 141 and 76 buffers (the baseline's
  `running` arm chose `gc_idx` from its statistics). Passes.
- Claim, same rows: the same primary-key Index Scan with one added filter; 19 and 6
  buffers. Passes.
- Collection eligibility, **selective** (`$1 = now() - 1 day`, no row eligible, the usual
  case under a retention window): the same `gc_idx` Index Scan under a Nested Loop Anti
  Join, 6 buffers on both, about 0.01 ms. Passes.
- Collection eligibility, **backlog** (`$1 = now() + 1 day`, all one million rows
  eligible, batch 100): **fails the plan-shape criterion.** The baseline runs a Gather
  Merge over a parallel Hash Anti Join, 16,468 buffers, 98.9 / 104.3 / 101.7 ms (259 to
  269 ms with `max_parallel_workers_per_gather = 0`). The candidate's
  `NOT (w.stream_share = 1 AND EXISTS (…))` is planned as a hashed SubPlan, which is
  parallel-restricted, so the whole statement runs serially as a Nested Loop Anti Join:
  16,458 buffers (1.00×, within 1.05) but 298.9 / 287.2 / 291.3 ms, 2.9× the baseline's
  wall time. The same rule written as a correlated
  `AND NOT EXISTS (SELECT 1 FROM keiro.keiro_workflows d WHERE w.stream_share = 1 AND
  d.stream_share = 2 AND <keys equal>)`, tried on the scratch database only, plans as an
  anti join: the parallel Gather Merge returns with one more Hash Anti Join layer over
  `keiro_workflows_stream_duplicate_idx`, 16,476 to 16,482 buffers, 125.6 / 127.8 / 127.7
  ms (1.24× the baseline), and in the selective case the same `gc_idx` scan with one
  never-executed anti join, 6 buffers.
- Storage: on one million rows `keiro_workflows_stream_key` is 74 MB (77,676,544 bytes)
  beside the primary key's 96 MB; `keiro_workflows_stream_duplicate_idx` is 16 kB.
- Migration `0035` on 1,000,020 rows with ten shared groups (five with a running member),
  one transaction under `\timing`: `ALTER TABLE` with the constraint scan 43.4 ms, the
  ranked `UPDATE` (20 rows marked) 741.5 ms, `keiro_workflows_stream_key` 489.0 ms,
  `keiro_workflows_stream_duplicate_idx` 30.4 ms; 1.33 s wall from `BEGIN` to `COMMIT`.
  Afterwards 10 representatives completed, 5 duplicates completed and 5 duplicates
  suspended, as the M2 test expects.
- Statement inventory, `git diff 95ea854c..HEAD`: no `Tx.statement`, `Tx.sql`,
  `runTransaction` or `Pool.use` call added in `keiro/src`, `keiro-ops/src` or
  `keiro-ops-http/src`; `keiro/src/Keiro/Workflow/Instance/Schema.hs` and
  `keiro/src/Keiro/Workflow/Journal.hs` unchanged; `keiro-dsl` unchanged.
  `findUnfinishedWorkflowIdsStmt` gains only `AND stream_share = 0`. (The preflight's two
  new statements run only in the read-only preflight command.)

Owner decision, 2026-12-11: keep the drafted condition and accept the backlog-case cost
(see Decision Log). The backlog plan's buffers are unchanged and its CPU is about 1.1×
the baseline run serially (290 against 259 to 269 ms); what is lost is the baseline's
parallel speed-up, on a background path, only while most of the table is eligible. This
is an accepted cost, not a pass of the plan-shape criterion.

The `workflow` guard (`scripts/bench-regression.sh workflow`) at the final code state
(`9eeb346b` plus Haddock-only edits) prints `GUARD(workflow)=0` and
`BENCH_REGRESSION=PASSED`.


## Context and Orientation

The repository is a Haskell workspace. The package `keiro` (directory `keiro/`) holds the
runtime; `keiro-migrations/` holds the SQL migrations and a checked-in schema snapshot;
`keiro-ops/` holds the operator command line. Every command in this plan is run from the
repository root inside the Nix development shell, as `nix develop -c <command>`.

Terms. A *workflow identity* is a pair of `WorkflowName` and `WorkflowId`
(`keiro/src/Keiro/Workflow/Identity.hs`). The *journal* is the event stream that records
each completed step; replay reads it to skip finished steps. The *instance row* is the row
of `keiro.keiro_workflows` that summarizes one identity (status, generation, lease). The
*step index* is `keiro.keiro_workflow_steps`, one row per recorded step. A *generation* is
a numbered continuation of one identity onto a fresh stream, named by appending `#<g>`.
*Collection* is the background deletion of finished workflows
(`keiro/src/Keiro/Workflow/Gc.hs`). The *resume worker*
(`keiro/src/Keiro/Workflow/Resume.hs`) discovers runnable instance rows with
`findUnfinishedWorkflowIdsStmt` (`keiro/src/Keiro/Workflow/Schema.hs`) and runs them.
*Parked* means stopped on purpose with a reason an operator can read, never retried.

The code that matters:

- `workflowStreamName` and `workflowGenerationStreamName` in
  `keiro/src/Keiro/Workflow/Types.hs` build `wf:<name>-<id>` and `wf:<name>-<id>#<g>`.
  The Haddock already says a name containing `-` can make two pairs share a stream.
- `mkWorkflowDefinitionName` and `mkWorkflowId` in `Identity.hs` both admit `-`.
  `mkWorkflowName` refuses it, so identities built only with `mkWorkflowName` cannot
  collide; generated services use `mkWorkflowDefinitionName`
  (`keiro-dsl/src/Keiro/Dsl/Harness.hs`, about line 701).
- `deleteWorkflow` in `Gc.hs` hard-deletes every generation's stream and its snapshot,
  then the step, awakeable, child, timer and instance rows. `eligibleWorkflowsStmt` in
  the same file selects the rows to collect.
- `upsertStatement` in `keiro/src/Keiro/Workflow/Instance/Schema.hs` and
  `ensureInstanceStmt` in `Instance.hs` are the two statements that insert instance rows.
  Both name the primary key as their `ON CONFLICT` target, so a violation of any other
  unique index is raised as an error.
- `reviveFailedInstanceStmt` in `Instance.hs` is what `keiro-ops wf resurrect` runs.
- `WorkflowError` in `Types.hs` is the exception type the workflow runtime throws.

Migrations are `keiro-migrations/migrations/NNNN.sql`, listed in
`keiro-migrations/migrations/manifest`, with a SHA-256 per file in
`keiro-migrations/migrations.native.lock`, and the resulting schema snapshotted in
`keiro-migrations/expected-schema/native/keiro-v18.txt`. The last file is `0034.sql`,
which is unreleased and which plan 362 (path above) edits in place; no plan claims `0035`.
Plan 361 decided against adding one. This plan adds `0035.sql`. If another migration has
taken that number when this plan starts, use the next free number and replace `0035`
throughout.

Other plans of the same initiative that this one touches, all children of
`docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`:

- Plan 361 (path above) changes `Gc.hs`, `Resume.hs`, `Journal.hs` and `Instance.hs` in
  its M1, adds the preflight (`keiro/src/Keiro/StoredDataPreflight.hs`,
  `keiro-ops/src/Keiro/Ops/Preflight.hs`) in its M3, and writes an ADR on stored data in
  a retired format in its M5. This plan builds on each; see Interfaces and Dependencies.
- `docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md`
  reconciles changelogs and the upgrade edge after the code plans.
- `docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md`
  runs the final release gate and fills a coverage table from each plan's evidence.

Relevant ADRs.
`docs/adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md` says
data written in current formats keeps its identity and replay guarantees; a shared stream
is a current-format defect, which is why it is fixed and not only reported.
`docs/adr/0024-deterministic-ids-hash-utf-8-seed-bytes-and-are-frozen-replay-identity.md`
freezes the derived ids this plan must not change.
`docs/adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md`
governs the benchmark guards used below. No cross-repository ADR applies.


## Plan of Work

### Milestone 1: reproduce and file

Nothing in `keiro/src` changes. Add the test module
`keiro/test/WorkflowStreamCollisionSpec.hs`, list it under `other-modules` of
`test-suite keiro-test` in `keiro/keiro.cabal`, and call
`WorkflowStreamCollisionSpec.spec fixture` from `keiro/test/Main.hs` the way
`WorkflowContinuationSpec` is called. Its first case builds two definitions with
`mkWorkflowDefinitionName "order-fulfillment"` and `mkWorkflowDefinitionName "order"`,
each with one step named `reserve` that returns a different constant, runs the first with
id `x` to completion and then the second with id `fulfillment-x`, and asserts that the
second returns its own constant. Today it returns the first workflow's constant, because
replay finds `reserve` in the shared stream. A second case completes both, runs one
collection pass that collects only the first (give the second a later `completed_at`),
and asserts that the stream `wf:order-fulfillment-x` still exists; today it does not.
Mark both cases pending with the bug handle once the report is filed, so the suite stays
green until Milestone 2.

File the report. Take the handle from
`okf id next docs/bug-reports BUG --profile mori/bug-reports-profile.dhall`; never assume
the number. Copy the shape of an existing report in `docs/bug-reports/`, save the failing
transcript under `docs/bug-reports/evidence/`, add the report to
`docs/bug-reports/index.md` and an "Addition" line to `docs/bug-reports/log.md`.

Acceptance: with the two cases not pending, `nix develop -c cabal test keiro:keiro-test
--test-options='--match "stream collision"'` fails in exactly those two cases for the
stated reasons; with them pending, the suite passes; `nix develop -c just
bug-reports-validate` exits 0.

### Milestone 2: the index and the named refusal

Write `keiro-migrations/migrations/0035.sql`:

```sql
-- at most one live workflow identity per journal stream wf:<name>-<id>
SELECT set_config('lock_timeout', '5s', true);

ALTER TABLE keiro.keiro_workflows
  ADD COLUMN stream_share smallint NOT NULL DEFAULT 0,
  ADD CONSTRAINT keiro_workflows_stream_share_chk CHECK (stream_share IN (0, 1, 2));

-- Mark every member of a group that already shares a stream. The member with the
-- smallest key is the representative (1); the rest are duplicates (2). Active members
-- are stopped with a reason; terminal members keep their status.
WITH ranked AS (
  SELECT workflow_id, workflow_name,
         workflow_name || '-' || workflow_id AS stream_key,
         count(*) OVER w AS members,
         row_number() OVER (w ORDER BY workflow_name, workflow_id) AS position
  FROM keiro.keiro_workflows
  WINDOW w AS (PARTITION BY workflow_name || '-' || workflow_id)
)
UPDATE keiro.keiro_workflows AS t
SET stream_share = CASE WHEN r.position = 1 THEN 1 ELSE 2 END,
    status = CASE WHEN t.status = 'running' THEN 'suspended' ELSE t.status END,
    wake_after = CASE WHEN t.status IN ('running', 'suspended') THEN NULL ELSE t.wake_after END,
    leased_by = CASE WHEN t.status IN ('running', 'suspended') THEN NULL ELSE t.leased_by END,
    lease_expires_at = CASE WHEN t.status IN ('running', 'suspended') THEN NULL ELSE t.lease_expires_at END,
    last_error = CASE WHEN t.status IN ('running', 'suspended')
                      THEN 'parked: shares journal stream wf:' || r.stream_key || ' with another workflow identity'
                      ELSE t.last_error END,
    updated_at = now()
FROM ranked r
WHERE r.members > 1
  AND t.workflow_id = r.workflow_id AND t.workflow_name = r.workflow_name;

CREATE UNIQUE INDEX keiro_workflows_stream_key
  ON keiro.keiro_workflows ((workflow_name || '-' || workflow_id))
  WHERE stream_share < 2;

CREATE INDEX keiro_workflows_stream_duplicate_idx
  ON keiro.keiro_workflows ((workflow_name || '-' || workflow_id))
  WHERE stream_share = 2;
```

Add `0035.sql` to `keiro-migrations/migrations/manifest`, add its line to
`keiro-migrations/migrations.native.lock` (the output of `shasum -a 256` on the file, in
the format of the existing lines), and regenerate the snapshot with the command in
Concrete Steps. To find any other file a new migration must touch, run `git show --stat`
on the commit that added `0034.sql` (`git log --oneline -1 -- keiro-migrations/migrations/0034.sql`)
and mirror it. If the migration lint in `keiro-migrations/test/Lint.hs` objects to a
statement, change the statement, not the lint.

The named refusal. Add the constructor `WorkflowStreamShared !Text !Text !Text` (name, id,
stream name) to `WorkflowError` in `keiro/src/Keiro/Workflow/Types.hs`. A violation of
`keiro_workflows_stream_key` leaves `runTransaction` as the store error
`UnexpectedServerError "23505" message`, thrown through the `Error StoreError` effect,
where `message` contains the constraint name in double quotes (see Surprises &
Discoveries for where this was read). Add, in `Types.hs` or a small internal module, the
pure function

```haskell
-- | Recognize a violation of keiro_workflows_stream_key by its exact quoted name.
workflowStreamSharedFromStoreError :: WorkflowName -> WorkflowId -> StoreError -> Maybe WorkflowError
```

which answers `Just (WorkflowStreamShared …)` only for code `23505` and a message that
contains the exact text `"keiro_workflows_stream_key"` with its quotes, so that a name
with a prefix or suffix and every other unique violation are left alone. Apply it in one
wrapper around the body of `runWorkflowWith` (`keiro/src/Keiro/Workflow.hs`) and of
`runChildWorkflow` (`keiro/src/Keiro/Workflow/Child.hs`): catch `StoreError` with
`Error.catchError`, `throwIO` the `WorkflowStreamShared` when the function recognizes it,
and rethrow the store error unchanged with `throwError` otherwise. The wrapper adds no
statement. Do not add `Error StoreError :> es` to `appendJournalWithMetadata`,
`claimInstance` or `cancelAwakeable`; export the recognizer from `Keiro.Workflow` so a
caller of those can use it.

The identity the error names. The store error carries PostgreSQL's primary message only,
not the detail line with the key, and `spawnChild` has the constraints `(Workflow :> es,
Store :> es)` (`Child.hs`, line 191), so it cannot catch a store error itself. The wrapper
therefore knows only the workflow it is running. Give the constructor that meaning: its
first two fields are the name and id of the run in which the violation was raised, and
its third is that run's own stream name. Its Haddock and `displayException` text say that
the identity refused is either this workflow (when it has no instance row yet) or a child
it was spawning, and that `keiro-ops preflight stored-data` lists the identities per
stream. Do not add a constraint to `spawnChild` to improve the message.

What each start path does on the refusal: `runWorkflow` throws `WorkflowStreamShared` to
its caller and nothing is written (the stream append, the step-index row and the upsert
were in the aborted transaction). `spawnChild` throws it inside the parent's spawn step;
under the resume worker the exception is caught by `catchSync`, counted against the
existing crash budget (`maxAttempts` in `Resume.hs`, five by default), recorded in
`last_error`, and the parent ends `failed`: bounded and visible. Without the conversion
the same failure would be an `AdvTransient` store error and be retried for ever, which is
why the crash-budget test below is a required part of this milestone. `claimInstance` and
`cancelAwakeable` cannot hit the index for a row that exists; for an owner with no row
they surface the raw store error.

Tests, in `WorkflowStreamCollisionSpec.hs`: the Milestone 1 replay case now expects
`WorkflowStreamShared "order" "fulfillment-x" "wf:order-fulfillment-x"` (for a spawned
child the fields are the parent's, as the paragraph above says) and asserts the
first workflow's journal length is unchanged and no instance or step row exists for the
second; a three-member group (`a`/`b-c-x`, `a-b`/`c-x`, `a-b-c`/`x`) admits only the
first; a parent spawning a colliding child, driven by `resumeWorkflowsOnce`, ends `failed`
with the collision in `last_error` after exactly `maxAttempts` passes and the summary's
`transientErrors` stays 0 (this is the case that loops for ever if the conversion is
missing); the recognizer answers `Nothing` for `UnexpectedServerError "23505"` naming
`keiro_workflows_stream_key_old`, `x_keiro_workflows_stream_key` and
`keiro_workflows_pkey`; once the first identity is collected, the second
starts normally; and a property that for names built with `mkWorkflowName` no two distinct
identities have equal `workflowStreamName`. In `keiro-migrations/test/Main.hs`: a database
at `0034` seeded with one running and one completed member of a pair, plus an unrelated
row, migrates to `0035` with the representative at 1, the duplicate at 2, the running one
`suspended` with a `parked: ` reason, the completed one unchanged in status, the unrelated
row at 0; and a migration attempt while another session holds a row lock on the table
fails with `55P03` within ten seconds and leaves no `stream_share` column.

Acceptance: the commands in Concrete Steps for this milestone pass, including the
`keiro-ops-http` suite (its wide-key rows must still insert under the new index), and
`git diff keiro-migrations/expected-schema/native/keiro-v18.txt` shows only the new
column, constraint and two indexes.

### Milestone 3: marked rows never run and never take a stream with them

This milestone starts after plan 361's M1 is accepted, because it edits the statements
that milestone rewrites.

In `findUnfinishedWorkflowIdsStmt` (`Schema.hs`) add `AND stream_share = 0` to the whole
predicate (wrap the existing `OR` in parentheses). Add the same condition to the `WHERE`
of `claimInstanceStmt` (`Instance.hs`, about line 683), so that a marked row a wake has
flipped back to `running` can never be leased; the refusal classification that follows it
in `claimInstance` already reads the row and reports why. A direct `runWorkflow` call for
a marked identity is not refused by this plan (Decision Log); say so in the Haddock of
`runWorkflow`. In `reviveFailedInstanceStmt`
(`Instance.hs`) add the same condition, and make `resurrectFailedWorkflow` and the
`keiro-ops wf resurrect` arm report the code `shared_journal_stream` when the row exists,
is failed and is marked; use one existing lookup, not a new statement on the success
path. Add the field `streamShare :: Int16` to `WorkflowInstanceRow` and its decoder
(`instanceFields`) and to each `SELECT` list that feeds it; grep for
`trace_awaited_step` and `instanceRowDecoder` to find them. `keiro-ops wf cancel` needs no
change: the ordinary cancel appends a cancelled marker, which replay ignores, records the
terminal status and tells a parent, and a marked row is never replayed.

Collection. In `Gc.hs`, `eligibleWorkflowsStmt` returns `w.stream_share` as a third
column and gains the condition

```sql
AND NOT (w.stream_share = 1 AND EXISTS (
  SELECT 1 FROM keiro.keiro_workflows d
  WHERE d.stream_share = 2
    AND d.workflow_name || '-' || d.workflow_id = w.workflow_name || '-' || w.workflow_id))
```

which `keiro_workflows_stream_duplicate_idx` serves. `deleteWorkflow` takes the third
value and, when it is 2, skips the loop that deletes snapshots and streams and still
deletes the step, awakeable, child, timer and instance rows. Keep plan 361's exact-key
deletion and its `#<digits>` exclusion as they are.

Tests: a seeded group of two terminal members and one collection pass with batch 1
collects the duplicate first and leaves the stream; the next pass collects the
representative and the stream is gone; with the order of `completed_at` reversed the
representative is not eligible until the duplicate is gone; a marked row set to `running`
by hand is not returned by discovery across three passes and `claimInstance` on it does
not answer `ClaimAcquired`; `wf resurrect` on a marked
failed row answers `shared_journal_stream`; and a new identity for the group's stream key
is refused with `WorkflowStreamShared` while any member remains.

Acceptance: those tests pass; the Milestone 1 collection case passes and is no longer
pending.

### Milestone 4: preflight and operator view

This milestone starts after plan 361's M3 is accepted. Add one category to
`runStoredDataPreflight` in `keiro/src/Keiro/StoredDataPreflight.hs`, written to run on a
0.27 schema (it uses no column this plan adds):

```sql
-- 6. Journal streams shared by more than one workflow identity. One sequential scan
--    and one aggregate over keiro_workflows.
SELECT workflow_name || '-' || workflow_id AS stream_key,
       count(*) AS members,
       count(*) FILTER (WHERE status IN ('running', 'suspended')) AS active_members,
       array_agg(workflow_name || ' / ' || workflow_id ORDER BY workflow_name, workflow_id) AS identities
FROM keiro.keiro_workflows
GROUP BY 1 HAVING count(*) > 1
ORDER BY 1 LIMIT $1;
```

with a matching count. The category is blocking when any group has an active member, and
informational otherwise; the command's existing exit code 3 applies. Its text says that
each identity in the group has replayed the others' steps, that the upgrade will stop the
active ones, and that the operator should cancel them on 0.27.0.0 with `keiro-ops wf
cancel` or accept the stop. Follow the module's existing rule of one transaction per
statement. In `keiro-ops wf show`, print `parked: shares a journal stream` when
`streamShare > 0`, from the column and not from `last_error`.

Tests, added to plan 361's `keiro/test/RetiredStoredDataSpec.hs`: a seeded pair is
reported with both identities, a near miss (`a-b`/`x` and `a`/`b-y`) is not, a terminal
pair is informational, and the query text runs against a database migrated only to
`0033`. One `keiro-ops` parser test in the existing ops test suite that `wf show` on a
marked row contains the reason.

Acceptance: those tests pass and `nix develop -c cabal run keiro-ops -- preflight
stored-data --help` still lists one command.

### Milestone 5: performance evidence

Run the measurements in Concrete Steps and record the numbers in Outcomes. The acceptance
is in Validation and Acceptance under "Performance: no regression". This milestone changes
no code unless a threshold fails, in which case stop and record the result for the owner
before changing the design.

### Milestone 6: records

Amend the ADR that plan 361's M5 writes (find it with `ls docs/adr | grep retired-format`;
do not assume its number) with a section stating: at most one live identity per journal
stream is enforced by `keiro_workflows_stream_key`; the `stream_share` values and the
collection rule; and that the stream-name encoding is unchanged. If that ADR does not
exist when this milestone starts, write a new one with the handle from
`okf id next docs/adr ADR --profile docs/adr/profile.dhall`, and add it to `docs/adr/index.md` and `docs/adr/log.md`.

Correct the Haddock of `workflowStreamName`, `mkWorkflowDefinitionName` and `mkWorkflowId`
to state the guarantee and where it is enforced. Add changelog entries under the existing
headings of the `[Unreleased]` section: in `keiro/CHANGELOG.md`, under Breaking Changes
the new `WorkflowError` constructor, the `streamShare` field of `WorkflowInstanceRow`,
that a start 0.27.0.0 accepted is now refused while another identity holds the same
stream, and that the migration stops every active member of a stream already shared (some
of which were replaying correctly) with no un-park command, and under Bug Fixes the
collision; in `keiro-migrations/CHANGELOG.md`, migration `0035`,
its lock and its `lock_timeout`; in `keiro-ops/CHANGELOG.md`, the preflight category, the
`wf show` line and the `shared_journal_stream` code. In
`blueprints/keiro-upgrade/migrations/0.27.0.0-to-0.28.0.0.md`, under "Runtime and data",
add: run the preflight before the migration; what category 6 means; stop every process
that runs or starts workflows (resume, timer and collection workers and the application)
before applying `0035`, because the file's only existing stop instruction is about outbox
publishers, a 0.27.0.0 worker ignores `stream_share`, and every step append waits on the
migration's table lock; that `0035` holds a
lock on `keiro.keiro_workflows` for the time measured in M5 per million rows and fails
with `55P03` after five seconds if it cannot get it; and that a start refused with
`WorkflowStreamShared` needs a different id. State costs in the measured numbers only.
Plan 363 reconciles these entries; do not rewrite entries other plans added. Close the bug
report with a `resolution` naming this plan and an "Update" line in
`docs/bug-reports/log.md`.

Acceptance: `nix develop -c just verify` exits 0.


## Concrete Steps

All from the repository root.

Milestone 1:

```bash
nix develop -c cabal test keiro:keiro-test --test-options='--match "stream collision"'
okf id next docs/bug-reports BUG --profile mori/bug-reports-profile.dhall
nix develop -c just bug-reports-validate
```

Milestone 2:

```bash
shasum -a 256 keiro-migrations/migrations/0035.sql
KEIRO_REGENERATE_EXPECTED_SCHEMA=1 nix develop -c cabal test keiro-migrations:keiro-migrations-test --test-options='--match "checked-in snapshot"'
git diff keiro-migrations/expected-schema/native/keiro-v18.txt
nix develop -c cabal test keiro-migrations:keiro-migrations-test
nix develop -c cabal test keiro:keiro-test --test-options='--match "stream collision"'
nix develop -c cabal test keiro-ops-http:keiro-ops-http-test
```

Expected in the snapshot diff, and nothing else:

```text
+column	keiro_workflows.stream_share	smallint not null default 0
+constraint	keiro_workflows.keiro_workflows_stream_share_chk	CHECK ((stream_share = ANY (ARRAY[0, 1, 2])))
+index	keiro_workflows_stream_duplicate_idx	CREATE INDEX ...
+index	keiro_workflows_stream_key	CREATE UNIQUE INDEX ...
```

(a `NOT NULL` constraint line for the column may also appear, as it does for the table's
other columns).

Milestones 3 and 4:

```bash
nix develop -c cabal test keiro:keiro-test
nix develop -c cabal test keiro-ops:keiro-ops-test
```

Milestone 5. Run on a quiet machine with no compiler, test or other benchmark running.
The baseline is the commit before Milestone 2 (call it `B`), built in a second worktree.
Each worktree is built and run from its own root (entering the development shell from a
directory creates that directory's own database cluster under `db/`, so do not mix them):

```bash
git worktree add ../keiro-365-baseline B
nix develop -c cabal build keiro:bench:keiro-bench
nix develop -c cabal list-bin keiro:bench:keiro-bench
(cd ../keiro-365-baseline && nix develop -c cabal build keiro:bench:keiro-bench && nix develop -c cabal list-bin keiro:bench:keiro-bench)
nix develop -c cabal bench keiro-bench --benchmark-options='-l -p workflow'
```

The last command lists the cells; confirm the four `All.workflow.*` names before timing.
One timing run is the guard's own invocation with a CSV, from the worktree whose binary is
being measured, under the release workspace lock:

```bash
nix develop -c python3 scripts/release_workflow.py locked -- cabal bench keiro-bench --benchmark-options='-p workflow -j1 --time-mode wall --hide-progress --stdev 5 --timeout 10s --csv /tmp/keiro-365/candidate-1.csv +RTS -N2 -RTS'
```

(use a directory of your choice in place of `/tmp/keiro-365`, and `baseline-N.csv` in the
baseline worktree). Run six pairs, alternating which side goes first: candidate, baseline;
baseline, candidate; and so on. For each pair and each cell compute candidate mean divided
by baseline mean from the `Mean (ps)` column; the figure judged is the median of the six
ratios per cell. Copy all twelve CSVs' rows and the eighteen ratios for the three appending
cells into Outcomes. If a run reports a timeout for a cell, that pair does not count for
that cell and is repeated. Then the guard, and remove the worktree:

```bash
nix develop -c scripts/bench-regression.sh workflow
git worktree remove ../keiro-365-baseline
```

Buffer counts and migration time, in a scratch database (`nix develop -c just db-create
keiro_365_scratch`, migrated to `0034` for the baseline and `0035` for the candidate with
the migration tool the migration tests use):

```sql
INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status, completed_at)
SELECT md5(g::text), 'order-fulfillment', 'completed', now()
FROM generate_series(1, 1000000) g;
ANALYZE keiro.keiro_workflows;

BEGIN;
EXPLAIN (ANALYZE, BUFFERS)
INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, generation, status)
VALUES ('probe-1', 'order-fulfillment', 0, 'running')
ON CONFLICT (workflow_id, workflow_name) DO NOTHING;
EXPLAIN (ANALYZE, BUFFERS)
UPDATE keiro.keiro_workflows SET status = 'suspended'
WHERE workflow_id = 'probe-1' AND workflow_name = 'order-fulfillment';
ROLLBACK;
```

Run each `EXPLAIN` three times and keep the last (warm) result. On the candidate also
record `SELECT pg_size_pretty(pg_relation_size('keiro.keiro_workflows_stream_key'))` beside
the same figure for `keiro.keiro_workflows_pkey`, and run the per-step statement shape
against an existing running row to show it stays a heap-only update:

```sql
INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status)
VALUES ('probe-2', 'order-fulfillment', 'running');
SELECT n_tup_upd, n_tup_hot_upd FROM pg_stat_user_tables WHERE relname = 'keiro_workflows';
UPDATE keiro.keiro_workflows SET updated_at = now()
WHERE workflow_id = 'probe-2' AND workflow_name = 'order-fulfillment';
SELECT pg_stat_force_next_flush();
SELECT pg_stat_clear_snapshot();
SELECT n_tup_upd, n_tup_hot_upd FROM pg_stat_user_tables WHERE relname = 'keiro_workflows';
DELETE FROM keiro.keiro_workflows WHERE workflow_id = 'probe-2';
```

Run the statements outside a transaction block. Both counters must rise by one on the
baseline and on the candidate (if the page has no free space the update is not heap-only
on either side; repeat on a freshly inserted probe row). For the migration, seed
the one million rows at `0034`, add ten shared groups by hand, and time `0035` with
`\timing` in `psql`; record the time and the PostgreSQL version. Drop the scratch database
afterwards.

Milestone 6:

```bash
nix develop -c just verify
```


## Validation and Acceptance

Behaviour. After Milestone 2, starting `("order", "fulfillment-x")` while
`("order-fulfillment", "x")` has an instance row raises `WorkflowStreamShared` and leaves
the stream, the step index and the instance table exactly as they were. After Milestone 3
a marked row is not resumed, not resurrected, and its collection deletes the stream only
when it is the last row of its group. After Milestone 4 the preflight lists every shared
stream on a 0.27 database. The named tests above are the evidence; each fails if its part
is reverted.

Guarantees, each with its evidence:

- Language gating and solver exactness: untouched; no file under `keiro-dsl/` changes
  (`git diff --stat B..HEAD -- keiro-dsl` is empty).
- Fold identity and generated or wire bytes: untouched; `nix develop -c just
  conformance-corpus-policy` and `generated-name-policy` pass inside `just verify`, and no
  generator is edited. `keiro-ops` JSON gains one field on the instance view and one
  preflight category, both additive and listed in the changelog.
- Snapshot admission: no snapshot code changes; a duplicate's collection skips snapshot
  deletion along with the stream, covered by the collection test asserting the stream and
  snapshot survive.
- Replay and stored data: `workflowStreamName`, `deterministicJournalId`, `sleepTimerId`
  and the step keys are not edited (`git diff B..HEAD -- keiro/src/Keiro/Workflow/Types.hs`
  shows only the new constructor and Haddock), no stream is renamed, and the existing
  `keiro:keiro-test` and `workflow-recording-test` suites pass unchanged. Two behaviours
  that 0.27.0.0 allowed do change, and both are listed as breaking: active members of a
  group that already shares a stream are stopped by the migration, including groups with
  disjoint step names that were replaying correctly (they are stopped with a reason and
  listed by the preflight beforehand); and a start is refused while another identity,
  live or finished and not yet collected, holds the same stream. No identity outside such
  a group is stopped: the migration test's unrelated row and the full `keiro:keiro-test`
  suite are the evidence.
- No retry for ever and no silent drop: a refused start throws to its caller; a refused
  child fails its parent after the existing crash budget; a marked row leaves discovery.
  The crash-budget test and the three-pass discovery test are the evidence.

Performance: no regression. The paths this plan touches, the cost by reading, and the
evidence that must be recorded. Counted work is the primary evidence; timing is secondary,
because the recorded spreads of these cells are a third to a half of their means.

- First insert of an instance row (once per workflow start, including child spawn and the
  first journal append of a new identity): one more index entry in
  `keiro_workflows_stream_key` and its uniqueness probe. No statement added. Evidence: the
  `EXPLAIN` insert on the million-row table reads at most five more shared buffers on the
  candidate than on the baseline.
- Step append on an existing row (per step): no statement added and no statement text
  changed. The upsert finds the primary-key conflict and updates; the new index is not
  probed, and because `status`, `workflow_name`, `workflow_id` and `stream_share` are
  unchanged the update stays heap-only. Evidence: the heap-only probe in Concrete Steps
  raises `n_tup_hot_upd` by one on both sides; a grep inventory in Outcomes shows that
  `Journal.hs`, `Instance/Schema.hs` and `Schema.hs` gained no `Tx.statement` and that the
  text of `upsertStatement` is byte-identical (`git diff B..HEAD --
  keiro/src/Keiro/Workflow/Instance/Schema.hs` is empty).
- Status transitions (per suspend, wake and terminal append): already not heap-only,
  because `status` is a key of `keiro_workflows_active_idx` and `keiro_workflows_gc_idx`,
  so each writes one more index entry. Evidence: the `EXPLAIN` update reads at most five
  more shared buffers on the candidate.
- Claim (per resumed instance) and discovery (per resume poll): one more filter on rows
  the existing statements already fetch from the heap. Evidence: `EXPLAIN` of
  `findUnfinishedWorkflowIdsStmt`'s and `claimInstanceStmt`'s text on the scratch database
  before and after shows the same index and scan node with one added filter condition.
- Collection (per pass): one more `NOT (… AND EXISTS …)` condition; the subquery runs
  only for rows with `stream_share = 1`. Evidence: `EXPLAIN (ANALYZE, BUFFERS)` of the
  eligibility text with no marked rows shows the same plan shape and at most 1.05 times
  the buffers.
- Timing, all of the above together: for each of `fresh.steps-16`, `suspend.await-1` and
  `patch.steps-4` (the cells that insert a row, run the per-step upsert and make a status
  transition), the median of the six candidate-to-baseline ratios is at most 1.05. A
  median above 1.10 is a regression. Between the two is inconclusive. `replay.steps-16`
  appends nothing and is reported only as a control: its median ratio shows the noise of
  the comparison, and if it is itself outside 0.95 to 1.05 the whole set is inconclusive.
- Storage: the size of `keiro_workflows_stream_key` on one million rows is recorded beside
  the primary key's. There is no threshold; it is a stated cost for the upgrade edge.
- Migration `0035` (one-off): an `ACCESS EXCLUSIVE` lock on `keiro.keiro_workflows` is held
  from the first `ALTER TABLE` to commit, across the constraint validation scan, one window
  aggregate and two index builds. Every step append of every workflow waits for it, not
  only starts. Evidence: the measured time on one million rows is recorded and quoted in
  the upgrade edge; there is no threshold, because this is a stated cost.
- The `workflow` guard (`nix develop -c scripts/bench-regression.sh workflow`) prints
  `BENCH_REGRESSION=PASSED` at the final code commit. It compares with an old pinned
  source at 1.25, so it is required and is not counted as the evidence above.

A result that neither passes nor clearly fails is inconclusive: repeat the six pairs once,
and if it is still inconclusive record it and stop for the owner. Do not change a
threshold, a baseline or a workload to obtain a pass. Plan 364's final milestone quotes
these results in its coverage table.


## Idempotence and Recovery

The migration is one transaction: a failure, including the `55P03` lock timeout, leaves
no column and no index, and it can be run again. `0035.sql` may be edited only while no
release tag contains it (`git tag --contains <commit that added it>` prints nothing); a
development database that applied an earlier text reports a checksum mismatch and is
recreated with `nix develop -c just db-create`. The snapshot regeneration is deterministic
and can be repeated. Tests seed and clean their own rows. The scratch database and the
baseline worktree are disposable. Do not leave the tree with the index and without the
conversion to `WorkflowStreamShared`: the index alone prevents the corruption, but the
resume worker would retry the unnamed store error for ever (Surprises & Discoveries). If
the crash-budget test of Milestone 2 cannot be made to pass, revert the migration commit
and take the question to the owner.

A rolling upgrade is not supported across `0035`: a 0.27 worker does not know the column
and would resume a marked row that a wake has flipped to `running`, and a 0.27 worker
that hits the unique index reports a raw store error it treats as transient. The upgrade
edge has no instruction to stop workflow workers (its stop instruction for `0034` is about
outbox publishers only); Milestone 6 adds one.


## Interfaces and Dependencies

New or changed interfaces:

- `keiro.keiro_workflows.stream_share smallint NOT NULL DEFAULT 0`, the unique index
  `keiro_workflows_stream_key` and the index `keiro_workflows_stream_duplicate_idx`
  (migration `0035`).
- `Keiro.Workflow.Types.WorkflowError` gains `WorkflowStreamShared !Text !Text !Text`, and
  `Keiro.Workflow` exports `workflowStreamSharedFromStoreError`. No existing function gains
  a constraint.
- `claimInstanceStmt` and `findUnfinishedWorkflowIdsStmt` gain `AND stream_share = 0`.
- `Keiro.Workflow.Instance.WorkflowInstanceRow` gains `streamShare :: Int16`.
- `Keiro.StoredDataPreflight` gains category 6; `keiro-ops wf resurrect` gains the code
  `shared_journal_stream`.

Prerequisites among the sibling plans, by milestone:

- Milestone 1 and Milestone 2 depend on nothing.
- Milestone 3 requires M1 of plan 361 accepted (its rewrite of `deleteWorkflow`,
  `eligibleWorkflowsStmt`, `advance` and the stored-identity readers), so that this plan
  adds to the final text instead of conflicting with it.
- Milestone 4 requires M3 of plan 361 accepted (the preflight module and command, and
  `RetiredStoredDataSpec.hs`).
- Milestone 6 amends the ADR of plan 361's M5 if it exists and otherwise writes its own.
- Plan 362 edits `0034.sql` and regenerates the same snapshot file; whichever lands second
  regenerates again. It claims no migration number this plan uses.
- Plan 363's final milestone must wait for this plan, because it reconciles the changelog
  and edge entries added in Milestone 6 and quotes the preflight category.
- Plan 364's final milestone (the gate at the commit to be tagged, with the paired
  comparison and the coverage table) must wait for this plan.

Shared artifacts owned elsewhere that this plan edits: `Gc.hs`, `Resume.hs`/`Schema.hs`
discovery and `Instance.hs` (plan 361 owns their stored-identity changes; this plan adds
the `stream_share` conditions only); `Keiro.StoredDataPreflight` and
`RetiredStoredDataSpec.hs` (plan 361 owns; this plan adds one category and its tests);
`keiro-migrations/expected-schema/native/keiro-v18.txt` (regenerated, also by plan 362);
the `[Unreleased]` changelog sections and the upgrade edge (each plan adds entries, plan
363 reconciles). The Codd tree under `keiro-migrations/expected-schema/v18/` is not
touched; plan 364 owns it.
