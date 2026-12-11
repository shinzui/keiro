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
  reviews:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      verdict: "changes-requested"
      note: "Pre-implementation round: wrong module name, park rule overstated (hyphen-boundary collision), performance unevidenced"
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      mode: "update"
      note: "Applied review corrections; per-path performance acceptance; rule scope stated"
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T03:15:36Z
      mode: "update"
      note: "Added dependency on new child plan 365 (EP-9)"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-11T03:29:28Z
      mode: "implement"
      note: "M1: stored identities classified; ambiguous rows parked; wake sources settle their own rows"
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

- [x] M1. Stored workflow identities are classified instead of refused: unambiguous rows run
  and are collected, ambiguous rows are parked once with a reason, and the wake paths settle
  their own rows instead of throwing (`keiro/test/RetiredStoredDataSpec.hs` identity cases
  pass). Completed 2026-12-11. The parked-child cancel case moved to M3
  (see Surprises); the sleep-timer decode in `Sleep.hs` is M2's.
- [x] M2. A timer whose fire action fails is recorded and does not stop the batch; a
  retired or parked sleep timer is dead-lettered with its reason and a terminal owner is
  checked first (timer cases in the same spec pass). Completed 2026-12-11. The existing
  `keiro/test/Main.hs` example that expected a retired sleep payload to throw
  `WorkflowStepDecodeError` now expects the row `Dead` with the reason in `last_error`.
- [x] M3. `keiro-ops preflight stored-data` reports every category on a 0.27 or 0.28
  schema, and `keiro-ops wf show|cancel` work for any stored identity
  (`keiro-ops:keiro-ops-test` passes). Completed 2026-12-11. On a freshly
  migrated database the command printed the plan's table and exited 0, then 3 after one
  `('tenant:42', 'orders')` row was inserted.
- [x] M4. `Keiro.Workflow.Recording` decides patches as the runtime does, the `awaitChild`
  Haddock is true, `deterministicRouterCommandId` has a frozen literal, and the positional
  manager form is no longer named "legacy" in the API. Completed 2026-12-11. Both router literals
  (`77e38827-1875-59d7-91aa-b4db1cf844e7` for the ASCII vector,
  `2b78886a-80bb-5b23-a230-f34ed7c972ee` for the non-ASCII one) were computed first with
  Python's RFC 4122 `uuid5` over the length-prefixed fields, and the library agreed on the
  first run. `positionalProvenanceFamily` is internal, so the test asserts the stored
  string on a captured `keiro.pm` frame.
- [x] M5. ADR-70, user documentation and changelogs are written and
  `nix develop -c just verify` passes. Completed 2026-12-11.
- [x] Performance evidence (see "Performance: no regression" under Validation and
  Acceptance) is recorded in Outcomes & Retrospective: the `workflow` guard result at the
  final code commit, the paired `timer-100` drain timings from before and after M2, the
  added-statement inventory, and the two collection plans.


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

Found in the pre-implementation review round of 2026-12-09, by reading the tree at
`7d410f36`. Nothing was built or run in that round.

- There is no module `Keiro.Ops.Command`. The top-level `Command` sum is declared in
  `keiro-ops/src/Keiro/Ops.hs` (module `Keiro.Ops`, line 98), beside the top-level
  `validateCommand`, `isMutation` and `runCommand`. M3 and Interfaces were corrected.

- The park rule does not remove every stream-name collision, and cannot. The stream is
  `"wf:" <> name <> "-" <> id` (`workflowStreamName`, `keiro/src/Keiro/Workflow/Types.hs`
  line 108), `mkWorkflowDefinitionName` admits `-` in a name and `mkWorkflowId` admits `-`
  in an id, so name `order-fulfillment` with id `x` and name `order` with id
  `fulfillment-x` share `wf:order-fulfillment-x`. Both pairs pass `mkWorkflowIdentity`
  today, so this is a hazard of current 0.28 identities, not of retired ones: it needs two
  registered names where one is a hyphen-prefix of the other. REV-21 does not record it.
  This plan does not park on it, because doing so would park identities 0.28 accepts. The
  earlier sentences "the argument fails only for the three shapes" and "only the
  `#<digits>` shape makes the stream name ambiguous" are true only for the shapes
  `mkWorkflowIdentity` rejects. See the Decision Log entry of 2026-12-09.

- One benchmark cell already exercises the code M2 wraps. `All.durable-tracing.timer-100`
  in `keiro/bench/DurableTraceBench.hs` schedules 100 timers and drains them with
  `Timer.drainDueTimersWith` and a constant fire action, so its cost is 100 passes through
  `claimAndFireOne`. It has no row in any `keiro/bench/baseline-*.csv` and no guard
  compares it. The four rows of `keiro/bench/baseline-workflow.csv` (`fresh.steps-16`,
  `replay.steps-16`, `suspend.await-1`, `patch.steps-4`) call `runWorkflow` directly; none
  runs the resume worker, a sleep, an awakeable signal, a child completion or collection.
  `keiro-ops-http/bench/InspectionInterference.hs` is wired to no recipe or guard.

- `Keiro.Ops.WorkflowHeaderCache.runHeaderCached` calls `validateWorkflowRef` on every
  header request served by `keiro-ops-http` (line 61), then issues one conditional lookup.
  It is a per-request path, so the resolver change in M3 must add no statement when
  `mkWorkflowIdentity` succeeds.

- `JournalAppendOutcome (..)` is re-exported from `Keiro.Workflow` (line 136) as well as
  from `Keiro.Workflow.Instance`, so the new constructor breaks an exhaustive match in
  any application that imports the umbrella module.

- `catchSync` around a fire action also catches a `throwError` of an `Error e` effect
  that the caller handles outside the timer worker, because effectful raises those as
  synchronous exceptions. After M2 such an error no longer reaches the caller's handler;
  it is recorded on the row like any other. This is within the existing decision that
  fire exceptions do not leave the drain, and the changelog entry must say it.

- During a rolling upgrade a 0.27 worker can still advance a row a 0.28 worker parked: its
  next journal append sets the row `running`, and the 0.28 resume pass parks it again. Each
  such round is one `UPDATE`, one log event and one increment of `keiro.workflow.parked`,
  so the counter counts park transitions, not distinct workflows, and "parked once" holds
  only when every worker runs 0.28.

Found while implementing M1 (2026-12-11):

- The case "cancelling a parked child of a valid parent" cannot be driven through the
  public API in M1. `cancelChild` and `cancelWorkflow` take a `WorkflowId`, which only
  `mkWorkflowId` builds, and it refuses every parked id shape; the hidden constructors
  are the point of 0.28. `ensureChildCancelled` now skips the append for a parked side,
  parks it and still marks the child row, but its only caller for a parked child is the
  operator path M3 adds (`cancelParkedWorkflow`). The case moves to M3 and is asserted
  there.
- The collection plan does not change shape. On a scratch database (migrations 0001 to
  0025 and 0033, 5000 terminal rows, 1000 running, 500 child links), `EXPLAIN (ANALYZE,
  BUFFERS)` of the eligibility statement shows the same Hash Anti Join over a sequential
  scan of `keiro_workflows`, with the same 283 shared buffer hits, before and after M1;
  the regex appears only as one more conjunct of the scan filter. Both plans are copied
  into Outcomes & Retrospective.
- The ADR handle "ADR-69" that this plan named was taken by plan 358 (ADR-69 records that
  language 6 source meaning is independent of declaration order and formatting). M5 took
  the next free id from `okf id next`, ADR-70, and updated the references in this plan;
  plan 365 names no ADR handle for this decision.
- The first `just verify` after M4 failed in `keiro-dsl-conformance-workflow-fragment`.
  Its fixture preloads an ordinary step (`examples-review`), activates the patch, and
  expects the nested `examples-audit` step. Under the runtime's rule, which M4 gave to the
  recorder, a journal past its first step with no recorded patch set decides the patch
  off, so the nested step was not reached. The fixture now preloads
  `__workflow_patches__ = ["examples-audit-v1"]` as well, which is what a worker would
  have recorded on the first run; the test's intent is unchanged. Any user test that
  preloads steps and relies on `activePatches` alone must do the same; the changelog
  entry for `Keiro.Workflow.Recording` covers it.
- Before M2 a sleep owned by a terminal workflow returned 'Nothing' from the sleep fire
  action, and `workflowSleepOrPmFire` then handed the already-cancelled row to the
  process-manager fallback, which could fire a workflow sleep as if it were a manager
  timer. The internal `SleepFire` result (`NotASleep | SleepSettled`) closes that: only a
  row without the sleep kind reaches the fallback.
- `keiro-ops-http` derives its route domains from the `keiro-ops` command tree, so
  `preflight` became an HTTP read (`GET /preflight/stored-data`) with no extra code; a
  blocking result is returned with HTTP 200 and the `Keiro-Ops-Exit-Code: 3` header, as
  every exit-coded read already is. The HTTP boundary test now lists the domain.
- `cancelParkedWorkflow` takes the ordinary `cancelWorkflow` path when the stored row is
  not parked, so `wf cancel` needs only one entry point for any reference the resolver
  returns. The unreleased `keiro-ops` and `keiro-ops-http` changelog lines about
  `invalid_workflow_identity` are no longer true. M5 adds entries that supersede them and
  leaves the rewrite to plan 363, which alone rewrites changelog entries.
- Catching inside `withTimerFireSpan` would hide a fire failure from the span, because
  `inSpan'` marks an error only when an exception escapes its body. The worker sets the
  span status to `Error` with the exception text itself, as `Keiro.Outbox` and
  `Keiro.Command` already do.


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

- Decision: the park rule stays at the three shapes and is not extended to the
  hyphen-boundary collision between two identities that `mkWorkflowIdentity` accepts (see
  Surprises). ADR-70 states the rule's scope accurately: it covers the stored shapes the
  0.28 constructors refuse, and it names the hyphen-boundary collision as a known property
  of accepted identities that this plan leaves unchanged. Owner may open a separate plan.
  Rationale: parking an accepted identity would stop workflows 0.28 runs today, which is
  outside F17 and would be a new behaviour change with no preflight of its own.
  Date: 2026-12-09

- Decision: performance evidence for this plan is three things, each recorded in Outcomes:
  the `workflow` guard at the final code commit; a same-machine before-and-after pairing
  of the existing `durable-tracing.timer-100` cell for the timer drain; and, for the paths
  no harness measures (resume pass, collection, awakeable signal, child completion,
  operator reference resolution), a mechanical inventory showing that no statement or
  transaction was added on a branch a supported identity takes. No baseline CSV is added
  or re-recorded and no guard threshold changes.
  Rationale: the owner asked that the initiative introduce no performance regression.
  The supported branches change only by replacing one pure text check with another, which
  a timing harness over database round trips cannot resolve; the timer drain gains an
  exception handler per fired timer, which the existing cell does measure. ADR-58 forbids
  inventing a historical budget for a cell that has none, so the timer pairing is recorded
  as plan evidence and not added to a guard.
  Date: 2026-12-09


## Outcomes & Retrospective

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original purpose. Before marking the plan complete,
distill durable project context from the Decision Log, Surprises & Discoveries, and
this section into docs/adr/. Keep task-local execution details here.

### Completion (2026-12-11)

The purpose is met. A 0.27 database that holds retired data no longer wedges a 0.28
worker. An unambiguous stored identity runs. An ambiguous one is parked once, with its
reason, and leaves discovery. Every wake source settles its own row instead of throwing.
A failing timer is recorded and the drain continues, and a retired sleep is dead-lettered
once. Before upgrading, an operator can run `keiro-ops preflight stored-data` and get a
count, a sample and a blocking flag for each retired format. After upgrading, `wf show`
and `wf cancel` reach any stored row. The commits are `9227d6b7` (M1), `d56c2850` (M2),
`d6f9c705` (M3), `9f02111d` (M4), and the M5 commit that adds ADR-70.

Gaps, all deliberate:

- The hyphen-boundary stream collision between accepted identities is left to plan 365.
- Two categories stay undetectable and the report says so: retired dispatch dedupe ids,
  and raw child results shaped like an envelope.
- The `invalid_workflow_identity` changelog lines stay for plan 363 to rewrite.

Lessons:

- The storage-layer modules take `Text` coordinates. So the classification had to happen
  where rows are read, not where they are written, and one classifier now serves the
  runtime, collection, the wake paths, the preflight's SQL (checked for agreement in a
  test) and the operator tools.
- Wrapping the timer fire action needed `catchSync`, not `catch`, so that cancellation
  still stops the worker.
- A single paired timing near the ceiling was noise. Running a third pair, as the plan
  allowed, settled it.

Durable context is in
[ADR-70](../adr/0070-stored-data-in-a-retired-format-is-counted-parked-and-reported.md).

### Workflow guard at the final code commit

`nix develop -c scripts/bench-regression.sh workflow` against the working tree at
`9f02111d` (the M4 commit; M5 adds one export and documentation only), 2026-12-11
04:11–04:14Z, load average 2.1 to 3.6. The guard compares the candidate with the pinned
reference build on the same machine at the ADR-58 ceiling of 1.25.

```text
case                            ratio   historical  band
All.workflow.fresh.steps-16     0.998   0.805       0.869..1.151
All.workflow.patch.steps-4      1.023   0.847       0.463..2.345
All.workflow.replay.steps-16    0.987   0.877       0.834..1.168
All.workflow.suspend.await-1    0.974   0.855       0.318..2.738
PERFORMANCE(workflow)=PASSED cases=4
GUARD(workflow)=0
BENCH_REGRESSION=PASSED
```

The evidence directory
`keiro/bench/results/release-gates/comparison-f11543e7316b4ddf9ed3a52a58fd8c1f/` is local
and, like earlier comparison directories, not committed.

### Added-statement inventory

```bash
git diff f5f50215..HEAD -- keiro/src keiro-ops/src keiro-ops-http/src \
  | grep -nE '^\+.*(Tx\.statement|Tx\.sql|runTransaction|Pool\.use)'
```

Each matched line, by file, with the branch it runs on. Lines that the diff shows only
because the surrounding code was re-indented are marked "moved": for those files the count
of matching lines is the same before and after (`Gc.hs` 10, `Sleep.hs` 3,
`WorkflowHeaderCache.hs` 1, `Child/Cancel.hs` 2).

```text
file                                  added line                                       branch
Ops/WorkflowHeaderCache.hs            Pool.use … lookupInstanceConditionalSession     moved; accepted arm, unchanged
StoredDataPreflight.hs                runTransaction (Tx.statement …) ×1 helper       preflight only, on request
Timer/Schema.hs                       recordTimerFireError statement                  fire action threw
Workflow/Awakeable.hs                 runTransaction (signal, cancel)                 Left problem (parked owner) arms
Workflow/Child.hs                     parkInstanceTx ×2                                parked parent arms
Workflow/Gc.hs                        delete statements                                moved; exact-text delete, same statements
Workflow/Instance.hs                  cancelParkedWorkflow transaction, 3 statements  operator cancel of a parked row
Workflow/Instance/Schema.hs           parkInstanceTx definition                        called only on parked arms
Workflow/Resume.hs                    runTransaction (parkInstanceTx …)               Left problem arm
Workflow/Sleep.hs                     append transaction                               moved; same single fire transaction
```

No line runs on a branch a supported identity takes. `keiro-ops` resolution issues its
lookup only for a refused reference; the test "resolves an accepted reference without a
statement and looks up only a refused one" drops `keiro.keiro_workflows` and still resolves
an accepted reference. The plan's acceptance described an unreachable store; `withStore`
opens a notification connection when it is acquired, so a dropped table is the
equivalent check.

### M2 timer drain timings

`timer-100` and `timer-100/tracer` (the listing selects exactly these two cells), timed
with `scripts/release_workflow.py locked -- cabal bench keiro-bench --benchmark-options='-p
timer-100 -j1 --time-mode wall --hide-progress --stdev 2 --timeout 120s +RTS -N2 -RTS'` on
the Apple M5 Ultra (36 cores, load average 1.3 to 3.4, other projects' virtual machines
running). M1 is commit `9227d6b7`, M2 is commit `d56c2850`; the second and third pairs
timed M1 from a worktree of `9227d6b7`. Ceiling 1.10.

```text
pair  order    cell               M1        M2        M2/M1
1     M1, M2   timer-100          16.0 ms   15.9 ms   0.994
1     M1, M2   timer-100/tracer   16.2 ms   16.4 ms   1.012
2     M2, M1   timer-100          16.0 ms   17.5 ms   1.094
2     M2, M1   timer-100/tracer   16.5 ms   16.8 ms   1.018
3     M1, M2   timer-100          16.1 ms   16.0 ms   0.994
3     M1, M2   timer-100/tracer   16.7 ms   16.7 ms   1.000
```

No ratio exceeds the ceiling. The pair 2 value of 1.094 is run-to-run noise: the same M2
build measured 15.9 ms one minute earlier and 16.0 ms in pair 3. A third pair, timed back
to back, was added because 1.094 is close to the ceiling. All three pairs are reported.
Across the three runs per commit, the median is 16.0 ms for both M1 and M2
(`timer-100`) and 16.5 against 16.7 ms (`timer-100/tracer`, 1.012). The fire path adds
one `catchSync` per timer and no statement: the reordered sleep action still runs one
instance lookup and one append transaction per fired sleep.

### M1 collection plans

`EXPLAIN (ANALYZE, BUFFERS)` of the eligibility statement in `keiro/src/Keiro/Workflow/Gc.hs`
with `$1` = `now() - interval '1 day'` and `$2` = 100, on a scratch database migrated
with `keiro-migrations` 0001 to 0025 and 0033 (0026 to 0032 and 0034 need the kiroku schema
and touch neither table) and seeded with 5000 terminal rows, 1000 running rows and 500
child links, then `ANALYZE`d. The shape and the buffer count are unchanged; the regex is
one more conjunct of the scan filter.

Before M1 (statement text at `f5f50215`):

```text
Limit  (cost=457.00..457.25 rows=100 width=20) (actual time=1.512..1.517 rows=100.00 loops=1)
  Buffers: shared hit=283
  ->  Sort  (cost=457.00..463.10 rows=2439 width=20) (actual time=1.511..1.513 rows=100.00 loops=1)
        Sort Key: w.completed_at
        Sort Method: top-N heapsort  Memory: 39kB
        Buffers: shared hit=283
        ->  Hash Anti Join  (cost=128.83..363.78 rows=2439 width=20) (actual time=0.481..1.218 rows=3561.00 loops=1)
              Hash Cond: ((w.workflow_id = c.child_id) AND (w.workflow_name = c.child_name))
              Buffers: shared hit=280
              ->  Seq Scan on keiro_workflows w  (cost=0.00..197.50 rows=2473 width=20) (actual time=0.201..0.768 rows=3561.00 loops=1)
                    Filter: ((completed_at IS NOT NULL) AND (status = ANY ('{completed,cancelled,failed}'::text[])) AND (completed_at <= (now() - '1 day'::interval)))
                    Rows Removed by Filter: 2439
                    Buffers: shared hit=70
              ->  Hash  (cost=127.59..127.59 rows=83 width=11) (actual time=0.276..0.276 rows=500.00 loops=1)
                    Buckets: 1024  Batches: 1  Memory Usage: 30kB
                    Buffers: shared hit=210
                    ->  Merge Join  (cost=34.70..127.59 rows=83 width=11) (actual time=0.082..0.246 rows=500.00 loops=1)
                          Merge Cond: ((p.workflow_id = c.parent_id) AND (p.workflow_name = c.parent_name))
                          Buffers: shared hit=210
                          ->  Index Scan using keiro_workflows_pkey on keiro_workflows p  (cost=0.28..547.22 rows=1000 width=12) (actual time=0.002..0.091 rows=991.00 loops=1)
                                Filter: (status <> ALL ('{completed,cancelled,failed}'::text[]))
                                Index Searches: 1
                                Buffers: shared hit=203
                          ->  Sort  (cost=34.41..35.66 rows=500 width=22) (actual time=0.078..0.086 rows=500.00 loops=1)
                                Sort Key: c.parent_id, c.parent_name
                                Sort Method: quicksort  Memory: 44kB
                                Buffers: shared hit=7
                                ->  Seq Scan on keiro_workflow_children c  (cost=0.00..12.00 rows=500 width=22) (actual time=0.002..0.023 rows=500.00 loops=1)
                                      Buffers: shared hit=7
Planning:
  Buffers: shared hit=316
Planning Time: 0.488 ms
Execution Time: 1.548 ms
```

After M1:

```text
Limit  (cost=472.00..472.25 rows=100 width=20) (actual time=1.879..1.884 rows=100.00 loops=1)
  Buffers: shared hit=283
  ->  Sort  (cost=472.00..478.10 rows=2439 width=20) (actual time=1.879..1.881 rows=100.00 loops=1)
        Sort Key: w.completed_at
        Sort Method: top-N heapsort  Memory: 39kB
        Buffers: shared hit=283
        ->  Hash Anti Join  (cost=128.83..378.78 rows=2439 width=20) (actual time=0.568..1.603 rows=3561.00 loops=1)
              Hash Cond: ((w.workflow_id = c.child_id) AND (w.workflow_name = c.child_name))
              Buffers: shared hit=280
              ->  Seq Scan on keiro_workflows w  (cost=0.00..212.50 rows=2473 width=20) (actual time=0.295..1.171 rows=3561.00 loops=1)
                    Filter: ((completed_at IS NOT NULL) AND (workflow_id !~ '#[0-9]+$'::text) AND (status = ANY ('{completed,cancelled,failed}'::text[])) AND (completed_at <= (now() - '1 day'::interval)))
                    Rows Removed by Filter: 2439
                    Buffers: shared hit=70
              ->  Hash  (cost=127.59..127.59 rows=83 width=11) (actual time=0.269..0.269 rows=500.00 loops=1)
                    Buckets: 1024  Batches: 1  Memory Usage: 30kB
                    Buffers: shared hit=210
                    ->  Merge Join  (cost=34.70..127.59 rows=83 width=11) (actual time=0.072..0.234 rows=500.00 loops=1)
                          Merge Cond: ((p.workflow_id = c.parent_id) AND (p.workflow_name = c.parent_name))
                          Buffers: shared hit=210
                          ->  Index Scan using keiro_workflows_pkey on keiro_workflows p  (cost=0.28..547.22 rows=1000 width=12) (actual time=0.002..0.088 rows=991.00 loops=1)
                                Filter: (status <> ALL ('{completed,cancelled,failed}'::text[]))
                                Index Searches: 1
                                Buffers: shared hit=203
                          ->  Sort  (cost=34.41..35.66 rows=500 width=22) (actual time=0.068..0.077 rows=500.00 loops=1)
                                Sort Key: c.parent_id, c.parent_name
                                Sort Method: quicksort  Memory: 44kB
                                Buffers: shared hit=7
                                ->  Seq Scan on keiro_workflow_children c  (cost=0.00..12.00 rows=500 width=22) (actual time=0.002..0.020 rows=500.00 loops=1)
                                      Buffers: shared hit=7
Planning:
  Buffers: shared hit=326
Planning Time: 0.477 ms
Execution Time: 1.910 ms
```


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
ADR-70.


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

Cost and locking. Every statement is a plain `SELECT`: it takes only `ACCESS SHARE`
locks, so it never blocks a worker's inserts, updates or deletes and is blocked only by a
schema change, which is why the operations page says to run the preflight before starting
the 0.28 migration and not during it. Run each statement, and its `count(*)`, as its own
`runTransaction`, so no snapshot is held across the whole report and vacuum is not held
back for longer than the slowest single statement. Query 1 and its count each read every
row of `keiro_workflows`, terminal rows included; that is the largest cost and it grows
with table size, not with the number of matches. Query 3 reads every step row of the
current generation of every active workflow. Query 4 runs one step-index probe per
pending awakeable. None of this is on a worker path: the command runs when an operator
asks. The operations page states these costs so an operator with a very large instance
table can choose a quiet moment or a replica.

Query 4 is narrower than the brief's "generation-zero awakeable whose owner lacks an
`awkid:` step": it matches the awakeable id against the recorded value, so an id recorded
in an earlier generation is not reported and one that was never recorded is. Query 3
cannot see a raw result that is itself an object with an `ok` key; the report says so,
and lists retired dispatch dedupe ids as not detectable.

Add `keiro-ops/src/Keiro/Ops/Preflight.hs` (`Command = StoredData { limit }`,
`commandParser`, `isMutation = const False`, `runCommand`), a `Preflight` constructor in
the `Command` sum of `keiro-ops/src/Keiro/Ops.hs` (module `Keiro.Ops`; there is no
`Keiro.Ops.Command` module), the subcommand `preflight` with child `stored-data` and option
`--limit N` (default 20), and the corresponding arms in that module's `isMutation`,
`validateCommand` and `runCommand`. List `Keiro.Ops.Preflight` under `exposed-modules` in
`keiro-ops/keiro-ops.cabal` and `Keiro.StoredDataPreflight` under `exposed-modules` in
`keiro/keiro.cabal`. The result has one row per category (`category`, `count`, `blocking`,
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
`Keiro.Ops.WorkflowHeaderCache.runHeaderCached` goes through the same resolver; it is the
per-request header path of `keiro-ops-http`, so the order matters: the pure
`mkWorkflowIdentity` check runs first and a reference it accepts reaches the existing
conditional lookup with no statement before it. Only a reference it refuses costs the one
extra primary-key lookup, where today it costs none. `wf show` prints the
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
an empty database reports zeros), and the case moved from M1: `cancelParkedWorkflow` on a
parked child of a valid parent marks the child link cancelled and appends the parent's
`{"cancelled": true}` envelope. In `keiro-ops/test/Main.hs`: replace "checks workflow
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

Write `docs/adr/0070-stored-data-in-a-retired-format-is-counted-parked-and-reported.md`
(docId ADR-70, originating plan this file) recording: new admission is strict and stored
reads are trusted unless derivations are ambiguous; the three parked shapes and why; a
retired format is counted, parked or dead-lettered once with its reason, reported by a
preflight, never retried for ever and never dropped; parking uses no schema change; and
the rule's scope, including the hyphen-boundary collision between accepted identities
that it leaves unchanged (Decision Log, 2026-12-09).
Update `docs/adr/index.md` and `docs/adr/log.md`.

Update `docs/user/durable-workflows.md` (identity rules for stored rows, parking, the
recording section), `docs/user/operations.md` (a "Stored-data preflight" section holding
the queries above, the timer runbook, both new counters in the metric catalogue),
`docs/user/process-managers-and-timers.md` and `docs/user/api-reference.md` (the renamed
constructor; remove the sentence that the positional form retires). Add entries to
`CHANGELOG.md`, `keiro/CHANGELOG.md`, `keiro-ops/CHANGELOG.md` and
`keiro-ops-http/CHANGELOG.md` under Unreleased. Breaking Changes: `ResumeSummary.parked`,
`JournalRefusedParked`, the rename, timer fire exceptions no longer propagating
(including an `Error e` effect thrown by a fire action and handled outside the worker),
the end of `invalid_workflow_identity`. New Features: the preflight command and module,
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


Performance evidence. Timing commands need a quiet machine with no build, test or other
benchmark running; they take the shared workspace lock themselves. Before starting M2,
at the commit that ends M1, list the cell and time it as the baseline; time it again at
the commit that ends M2. That is the first pair. For the second pair, in the opposite
order, time the M2 commit first and then the M1 commit from a second worktree created
with `git worktree add ../keiro-m1 <M1 commit>` (run the same command from that
directory, and remove it afterwards with `git worktree remove ../keiro-m1`).

```bash
nix develop -c cabal bench keiro-bench --benchmark-options='-l -p timer-100'
nix develop -c python3 scripts/release_workflow.py locked -- cabal bench keiro-bench --benchmark-options='-p timer-100 -j1 --time-mode wall --hide-progress --stdev 2 --timeout 120s +RTS -N2 -RTS'
```

The listing must show `All.durable-tracing.timer-100` and
`All.durable-tracing.timer-100/tracer`; if the pattern selects anything else, narrow it
before timing. At the final code commit (after M4, before the documentation-only M5):

```bash
nix develop -c scripts/bench-regression.sh workflow
git diff <commit before M1>..HEAD -- keiro/src keiro-ops/src keiro-ops-http/src | grep -nE '^\+.*(Tx\.statement|Tx\.sql|runTransaction|Pool\.use)'
```

The first must end with `GUARD(workflow)=0` and `BENCH_REGRESSION=PASSED`. Every line the
second prints is copied into Outcomes with the branch it sits on. For collection, seed a
development database with a few thousand terminal rows, run `EXPLAIN` on the text of
`eligibleWorkflowsStmt` (with literal values for `$1` and `$2`) at the commit before M1
and at the commit after it, and copy both plans into Outcomes.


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
- Performance. See the next subsection; it is part of acceptance.
- Capability gating, solver exactness, fold identity and snapshot admission are untouched;
  `nix develop -c just verify` is the evidence.

### Performance: no regression

The owner requires that this plan slow no existing path. Each changed path is listed with
how often it runs, what the change costs on the branch a supported identity takes, what
measures it, and the acceptance for it. "Supported" means a pair `mkWorkflowIdentity`
accepts or a stored pair that is not parked. The commands are in Concrete Steps.

- Step, await and patch execution (per step). Not edited: `prepareJournalAppendWithMetadata`
  and the `Keiro.Workflow` interpreter keep their statements; `JournalAppendOutcome` gains
  a constructor no supported append returns. Measured by the `workflow` guard
  (`fresh.steps-16`, `replay.steps-16`, `suspend.await-1`, `patch.steps-4`), which compares
  the candidate with the pinned reference source on the same machine at the 1.25 ceiling of
  ADR-58. Acceptance: `GUARD(workflow)=0` at the final code commit. A failed or
  inconclusive result blocks this plan; it is not rerun until it passes.
- Timer claim and fire (per fired timer; `claimAndFireOne` in `Timer.hs`). Adds one
  `catchSync` frame around the fire action and no statement unless the action throws. The
  sleep fire action reorders its pure checks and keeps its single `lookupInstance`.
  Measured by the existing cell `All.durable-tracing.timer-100` (100 claims and fires per
  sample), paired on one machine: the commit that ends M1 against the commit that ends M2,
  two pairs in opposite orders. Acceptance: in both pairs the candidate mean is at most
  1.10 times the baseline mean. If one pair passes and one fails, run a third pair; two
  failures are a regression and M2 is reworked before it is committed as done. All means
  and standard deviations are recorded in Outcomes. This cell has no historical budget and
  this plan adds none (ADR-58).
- Resume pass (per pass, and per discovered candidate; `resumeWorkflowsOnceUpTo`).
  Discovery SQL is unchanged. Per candidate, `readStoredWorkflowIdentity` (two scans for
  `:` and one suffix test) replaces `mkWorkflowIdentity` (two to four `Text.find` scans);
  no statement is added. A parked row costs one `UPDATE` and afterwards leaves discovery,
  because `findUnfinishedWorkflowIdsStmt` returns a `suspended` row only with a due
  `wake_after`; today the same row is returned by every pass for ever, so the pass gets
  cheaper where it changes at all. Nothing measures a resume pass. Acceptance: the
  added-statement inventory shows no line in `Resume.hs` outside the `Left problem` arm
  and the parked arms, and the M1 test's third pass discovers nothing.
- Collection (per pass; `gcWorkflowsOnce`). `eligibleWorkflowsStmt` gains one regular
  expression test on rows that already passed the status and cutoff tests; no statement is
  added, and `deleteWorkflow` issues the statements it issues today. Terminal rows whose id
  ends in `#<digits>` are never deleted, so every pass reads past them; their number
  cannot grow on 0.28, which cannot create such an id, and today the same rows fill the
  batch and stop collection entirely. Nothing measures collection. Acceptance: the two
  recorded `EXPLAIN` plans use the same scan node and index, and the new test appears
  only as a `Filter` line.
- Awakeable signal and cancel, child completion and cancellation, failed-child wake (per
  wake). A pure `readStoredWorkflowIdentity` replaces `decodeWorkflowIdentity` or
  `mkWorkflowIdentity`; `parkInstanceTx` runs only on the parked arm, inside the
  transaction the site already opens. Nothing measures these. Acceptance: the
  added-statement inventory shows no line in `Awakeable.hs`, `Child.hs`, `Child/Cancel.hs`
  or `Journal.hs` outside a parked arm.
- Operator reference resolution (per `keiro-ops` invocation and per `keiro-ops-http`
  workflow request, including the cached header path). No statement when
  `mkWorkflowIdentity` accepts the reference; one primary-key lookup when it refuses it,
  where today the request is refused without touching the store. Nothing measures it.
  Acceptance: a `keiro-ops` test asserts that resolving an accepted reference does not
  call `lookupStoredWorkflow` (resolve against an environment whose store cannot be
  reached and expect `Right`), and the inventory shows the lookup only on the refused arm.
- Preflight (one-off, on request). Cost and locking are stated in M3. No acceptance
  threshold; it is not on a worker path.
- `Keiro.Workflow.Recording`, the Haddock changes, the frozen literal and the rename (M4)
  touch no stored-data path. `Recording` is a test-support interpreter.

If the inventory shows a statement on a supported branch, or either timing acceptance
fails, the plan is not complete; changing a threshold or a baseline is not a way to pass.


## Idempotence and Recovery

Every step is additive or a pure code change; there is no migration. `parkInstanceTx` and
`deadLetterTimer` match only non-terminal rows, so repeating them changes nothing. A
concurrent wake that flips a parked row to `running` is parked again on the next pass;
during a rolling upgrade a 0.27 worker can cause this repeatedly, and each round
increments `keiro.workflow.parked`, so finish the rollout before reading that counter as
a number of workflows.
The preflight only reads. To undo a park by hand, an operator sets the row back to
`running`, which a worker of this release parks again; the supported exits are `wf
cancel` or finishing the workflow on 0.27.0.0 before upgrading. If a milestone's tests
fail midway, revert that milestone's commit; milestones do not depend on later ones.


## Interfaces and Dependencies

No new library dependency. No prerequisite from another child plan.

Added on 2026-12-09 when the parent MasterPlan gained a ninth child plan,
`docs/plans/365-prevent-two-workflow-identities-from-sharing-one-journal-stream.md`, which stops two accepted workflow identities from sharing one journal stream
(migration `0035`, a `stream_share` column, a `WorkflowStreamShared` start refusal, one new
preflight category). That plan builds on this one: its M3 starts only after this plan's M1 is accepted and stops marked rows in the parked representation defined here, and its M4 adds a category to the preflight after this plan's M3 is accepted. Keep the parked representation, the classifier's entry point and the preflight's category list extensible by one case each, and do not fix the hyphen-boundary collision here; the ADR written in M5 describes it as fixed by that plan, not as a known property.

New or changed in package `keiro`: `Keiro.Workflow.Types` exports
`StoredIdentityProblem (..)`, `storedIdentityProblem`, `renderStoredIdentityProblem`;
`Keiro.Workflow.Resume.ResumeSummary` gains `parked :: !Int` and `ResumeLogEvent` has
`ResumeWorkflowParked` in place of `ResumeRetiredIdentity`;
`Keiro.Workflow.Instance` exports `StoredWorkflow`, `lookupStoredWorkflow`,
`cancelParkedWorkflow` and the `JournalRefusedParked` constructor (also visible through
the `JournalAppendOutcome (..)` re-export of `Keiro.Workflow`); `Keiro.Timer` behaviour
changes as in M2; `Keiro.Telemetry` gains `recordWorkflowParked` and
`recordTimerFireErrors`; `Keiro.ProcessManager.Inspect` exports
`ReadPositionalProvenance`; new module `Keiro.StoredDataPreflight` exports
`StoredDataReport` and `runStoredDataPreflight`.

New in package `keiro-ops`: module `Keiro.Ops.Preflight` and the `Preflight` constructor
of `Keiro.Ops.Command` (the sum in module `Keiro.Ops`); `Keiro.Ops.Workflow.validateWorkflowRef` no longer returns
`invalid_workflow_identity`. `keiro-ops-http` changes only through the command tree.

Consumed by plan 363: the SQL in M3 (kept in `Keiro.StoredDataPreflight` and in
`docs/user/operations.md`), the command name `preflight stored-data`, exit code 3, and
the category names.
