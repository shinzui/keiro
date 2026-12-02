---
id: 349
slug: preserve-stored-timer-trace-context-across-untraced-reschedules-to-fix-bug-14
title: "Preserve stored timer trace context across untraced reschedules to fix BUG-14"
kind: exec-plan
created_at: 2026-11-19T02:49:05Z
intention: "intention_01m7rva7n0eyjr2gj8fa860bb6"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-11-19T02:49:05Z
  revisions:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-21T15:29:11Z
      mode: "update"
      note: "Separate the untraced regression from the traced control and specify row, span and rollback evidence."
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-02T02:02:19Z
      mode: "update"
      note: "Apply review findings: doc-bundle and changelog steps, single-commit rule, guard test evidence, kept-link decision, prototype evidence."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-02T05:31:16Z
      mode: "implement"
      note: "Milestones 1-3 implemented: re-arm examples, pair-preserving statement, docs and BUG-14 closure"
  reviews:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-02T02:02:19Z
      verdict: "approved"
      note: "Claims checked against the tree; both examples and the candidate statement prototyped (1 failure before, 843/843 after); findings applied in the same session."
---

# Preserve stored timer trace context across untraced reschedules to fix BUG-14

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Keiro timers are rows in the PostgreSQL table `keiro.keiro_timers`. Since Keiro 0.25.0.0
each row can remember the trace context of the code that scheduled it, so that when the
timer fires, the span named `timer fire <manager>` carries a link back to the trace that
created the timer. A trace context here is the W3C pair `traceparent` (which trace and
span) and `tracestate` (optional vendor data), stored in two nullable text columns.

A scheduled timer can be re-armed: scheduling the same timer id again while the row is
still `scheduled` moves its fire time and replaces its payload. Today the re-arm also
overwrites both trace columns with whatever the new request carries. If the new request
carries no trace context, the stored context is replaced by NULL and the eventual fire
span has no link. This is bug report
[BUG-14](../bug-reports/14-untraced-timer-reschedule-clears-stored-trace-context.md). It
happens whenever some schedulers have a tracer and others do not (for example during a
rolling deployment), when a tracer is configured but no span is current, and when
application code calls `scheduleTimer` without capturing context first.

After this change, a re-arm that supplies no trace context keeps the stored pair, and a
re-arm that supplies one replaces the pair. Fire time, payload and every other re-armed
field behave exactly as before. You can see it working by running the durable tracing
tests: a new example schedules a traced timer, re-arms it without a context, fires it,
and finds the original creation link on the fire span. That example fails before the fix
and passes after it.


## Progress

- [x] Milestone 1 (2026-12-02): both examples added to `keiro/test/DurableTracingSpec.hs`.
  On the unchanged statement the `/durable tracing/` group reported 8 examples and 1
  failure: the traced control passed and the untraced regression failed with `Nothing`
  in the fired row (output under Surprises & Discoveries). BUG-14 went from `confirmed`
  straight to `fixed` in the closing documentation commit instead of passing through
  `in-progress`, because the examples and the fix had to land in one commit anyway.
- [x] Milestone 2 (2026-12-02): `scheduleTimerStmt` keeps the stored pair on an untraced
  re-arm and replaces it as a pair on a traced one. The whole `keiro-test` suite reported
  `843 examples, 0 failures`, including both new examples, the legacy unlinked-timer
  example and the `Rearm` guard example.
- [x] Milestone 3 (2026-12-02): the `scheduleTimerTx` Haddock, the operations guide
  (DOC-15), ADR-60 and both changelogs state the re-arm rule; BUG-14 is `fixed` with
  `fixedVersion: unreleased`, with its index row and the three bundle logs updated.
  `nix develop -c just verify` exited 0 with these edits in the tree: every test suite
  reported PASS and every OKF bundle validated.


## Surprises & Discoveries

- Plan review on 2026-12-02 prototyped both examples and the candidate statement in the
  working tree at `122d9c81`, then reverted them; nothing from the prototype is
  committed, so Milestones 1 and 2 are still to do. The examples compiled as specified,
  with two import changes in `keiro/test/DurableTracingSpec.hs`: `TraceContext (..)`
  from `Keiro.Integration.Event`, and `UTCTime (..)` and `fromGregorian` from
  `Data.Time` for the fixed times. On the current statement the group reported 8
  examples and 1 failure, the control passing and the regression failing with:

  ```text
  1) durable tracing keeps the creation link across an untraced timer re-arm
       expected: Just (TraceContext {traceparent = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01", tracestate = Just "vendor=a"})
        but got: Nothing
  ```

  With the candidate statement the whole `keiro-test` suite reported
  `843 examples, 0 failures`, including both new examples and the `Rearm` guard example.
  The implementer must reproduce both runs; this entry only shows that the plan's
  predictions hold.

- Implementation on 2026-12-02 reproduced both runs. Before the statement change the
  `/durable tracing/` group reported `8 examples, 1 failure`:

  ```text
  test/DurableTracingSpec.hs:182:30:
  1) durable tracing keeps the creation link across an untraced timer re-arm
       expected: Just (TraceContext {traceparent = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01", tracestate = Just "vendor=a"})
        but got: Nothing
  ```

  After it the whole `keiro-test` suite reported `843 examples, 0 failures`. The fire
  and stored-row checks are factored into three helpers at the bottom of the spec
  (`fireOnlyTimer`, `assertCreationLink`, `fixedTime`) so both examples share them.


## Decision Log

- Decision: Fix the SQL statement in `keiro/src/Keiro/Timer/Schema.hs`; add no migration
  and change no Haskell type or function signature.
  Rationale: The defect is in the `ON CONFLICT … DO UPDATE` clause of one prepared
  statement that lives in Haskell source. The columns from migration `0033` are already
  nullable and need no change.
  Date: 2026-11-19

- Decision: Treat the two trace columns as one pair. A request with a `traceparent`
  replaces both columns, so a new context without `tracestate` clears the old
  `tracestate`. A request without a `traceparent` keeps both stored columns.
  Rationale: A `tracestate` is only meaningful beside the `traceparent` it was captured
  with. Merging the columns independently could attach one vendor's state to another
  trace.
  Date: 2026-11-19

- Decision: A traced re-arm continues to replace the stored context, as it does today.
  Rationale: The operations guide says a supplied `TimerRequest.traceContext` wins. Only
  the untraced case contradicts the documentation. Keeping the first context for ever
  would be a behaviour change that nobody has asked for.
  Date: 2026-11-19

- Decision: Leave `scheduleTimerOnceTx` unchanged.
  Rationale: It uses `ON CONFLICT (timer_id) DO NOTHING`, so an existing row, including
  its trace columns, is never touched.
  Date: 2026-11-19

- Decision: Accept that a kept link can name an earlier scheduler than the one that set
  the current fire time and payload, and document it in the operations guide.
  Rationale: The untraced request has no context to offer, so the alternatives are the
  earlier link or no link. The data is advisory (ADR-59), and the earlier link still
  leads to the trace that created the timer. A reader of the trace must not take it as
  the origin of the current payload, which is why the guide says so.
  Date: 2026-12-02


## Outcomes & Retrospective

Completed on 2026-12-02 in two commits: the examples and the statement change together,
then the documentation and the BUG-14 closure. An untraced re-arm of a scheduled timer now
keeps the stored `traceparent`/`tracestate` pair, so the `timer fire` span keeps its
creation link; a traced re-arm replaces both columns together. The untraced regression
failed before the change and passes after it, and the traced control passed on both runs.

Evidence that no other guarantee changed:

- Re-armed fields: the untraced regression asserts that the fired row carries the second
  request's manager, correlation id, fire time and payload.
- No resurrection: the SQL diff touches only the two trace assignments, leaving the
  `WHERE keiro_timers.status = 'scheduled'` guard, the parameter list and the encoders
  unchanged. The example "preserves timer statement order, Once payloads, and
  later-source Rearm updates", which re-arms a cancelled timer, passes.
- Untraced timers: "deduplicates first-event sleep as wake and leaves legacy timers
  unlinked" passes, so a timer never given a context still fires with an unlinked span.
- Workflow sleeps: `scheduleTimerOnceTx` is unchanged, and the sleep re-arm examples
  ("does not postpone fire_at when a resume pass re-arms the sleep", "keeps a due
  wake_after stable on re-arm and clears it on fire") pass.
- Replay and wake identity: the trace columns are advisory (ADR-59) and nothing that
  decides behaviour reads them; the full suite passes.
- Cost: no gate measures timer scheduling (the `keiro-bench` release gates cover other
  paths). The evidence is the statement's shape: it is still one primary-key upsert with
  the same parameters, round trips and locks, and the new expressions read two columns of
  the row the update already holds.

Durable context is recorded in ADR-60, which now states the re-arm rule. No new ADR was
needed. Lesson: the test helpers (`fireOnlyTimer`, `assertCreationLink`, `fixedTime`)
make further timer-trace examples cheap to add if more re-arm paths need coverage.


## Context and Orientation

All paths are relative to the repository root. Run every command from the repository
root, because entering the Nix development shell from a package directory creates a stray
PostgreSQL cluster there.

The timer store is `keiro/src/Keiro/Timer/Schema.hs`. Its function
`scheduleTimerTx :: TimerRequest -> Tx.Transaction ()` runs the prepared statement
`scheduleTimerStmt` (near line 689). The statement inserts a row and, when a row with the
same `timer_id` exists and is still `scheduled`, updates it. The update currently contains
these two assignments, which are the defect:

```sql
traceparent = EXCLUDED.traceparent,
tracestate = EXCLUDED.tracestate,
```

`EXCLUDED` is PostgreSQL's name for the row the `INSERT` tried to add, and `keiro_timers`
names the row already stored. `scheduleTimerTx` passes
`fmap (^. #traceparent) (request ^. #traceContext)` and
`(request ^. #traceContext) >>= (^. #tracestate)` as the two trace parameters, so a
request whose `traceContext` is `Nothing` sends two NULLs.

`TimerRequest` is defined in `keiro/src/Keiro/Timer/Types.hs` with a field
`traceContext :: Maybe TraceContext`. `TraceContext` comes from
`Keiro.Integration.Event` and has a `traceparent` and an optional `tracestate`.
`withTimerTraceContext` in the same file and `captureTimerTraceContext` in
`keiro/src/Keiro/Timer.hs` fill a missing context from the current span; both leave the
request unchanged when there is nothing to add. The callers that reach `scheduleTimerTx`
are `keiro/src/Keiro/ProcessManager.hs` (lines near 599, 610, 743 and 752) and
`keiro/src/Keiro/ProcessManager/Reaction.hs` (near line 547, the `Rearm` follow-up). Workflow sleeps in
`keiro/src/Keiro/Workflow/Sleep.hs` use `scheduleTimerOnceTx` and are not affected.

The timer worker is `runTimerWorkerWith` in `keiro/src/Keiro/Timer.hs`. It claims one due
timer, opens the span `timer fire <processManagerName>` with a link built from the row's
stored context, runs the caller's fire action, and returns the claimed `TimerRow`, whose
`traceContext` field shows what was stored.

The tests are in `keiro/test/DurableTracingSpec.hs`, part of the `keiro-test` suite
declared in `keiro/keiro.cabal`. The example "deduplicates first-event sleep as wake and
leaves legacy timers unlinked" already schedules a timer with `Timer.scheduleTimerTx`,
fires it with `Timer.runTimerWorkerWith`, finds the span with the local helper `named`,
and checks links with `assertLinks`. Use it as the model for both new examples.

One existing example in `keiro/test/Main.hs` already covers the re-arm guard: "preserves
timer statement order, Once payloads, and later-source Rearm updates" (near line 5038).
It cancels a timer and then re-arms it, and expects the row to stay `cancelled` with its
first payload; it also re-arms a scheduled timer and expects the new fire time and
payload. No existing example re-arms a timer and then inspects its trace columns, so no
test depends on the current clearing behaviour.

The documented behaviour is in `docs/user/operations.md` (the paragraph beginning "Timers
persist creation context outside their opaque payload", near line 535) and in
[ADR-60](../adr/0060-event-creation-context-and-durable-span-correlation.md), which says
"Timers persist request context in dedicated nullable columns, preserving explicit
context." [ADR-59](../adr/0059-durable-trace-correlation-preserves-replay-and-exact-wake-identity.md)
establishes that this trace data is advisory: it never controls when a timer fires, what
it replays, or which workflow it wakes. Neither ADR says what a re-arm does to the stored
context; this plan adds that sentence to ADR-60. No other ADR is relevant.

The bug was validated on 2026-11-19 by the owning repository. The statement text was
run on PostgreSQL 18.6 in the project Nix shell beside the candidate statement below; the
current statement left both columns NULL after an untraced re-arm, and the candidate kept
the pair and replaced it on a traced re-arm. The transcript is in
`docs/bug-reports/evidence/BUG-14-untraced-reschedule-clears-trace-context.txt`.


## Plan of Work

### Milestone 1: reproduce the loss and establish the traced control

Add two independently runnable examples to the `durable tracing` group in
`keiro/test/DurableTracingSpec.hs`. Each example gets a fresh database from
`withFreshResourceStore`, so each can use `Timer.TimerId UUID.nil`. Import the
`TraceContext` constructor from `Keiro.Integration.Event`. Use a known source context
with traceparent `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01`
and tracestate `Just "vendor=a"`.

1. Name the regression "keeps the creation link across an untraced timer re-arm".
   Schedule the traced request, then schedule the same id with `traceContext = Nothing`.
   Give the second request a different manager, correlation id, fire time and JSON
   payload. Use fixed whole-second UTC times for both requests and a worker cutoff
   after both times so exact equality survives the database round trip.
2. Name the control "replaces the creation link across a traced timer re-arm".
   Schedule the traced request, then re-arm it with traceparent
   `00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01` and no tracestate.
   This catches a repair that preserves the first link forever or merges tracestate
   independently of traceparent.

In each example call `runStore (Store.runTransaction (Timer.scheduleTimerTx request))`
for each write and expect `Right ()`. Use `withRecorder` and run the worker as in the
legacy example, passing `Nothing` for metrics, options with `#tracer .~ Just tracer`,
the cutoff, and `const (pure Nothing)` as the fire action. Match `Right (Just fired)`.
Assert the complete `fired ^. #traceContext` against the expected request context
(original for the regression, replacement for the control). In the regression also
assert that the returned manager, correlation id, fire time and payload match the
second request. Read the exported span with `named` using the re-armed manager name
in `timer fire <manager>`. Convert the expected request context with
`Telemetry.creationLinkFromTraceContext`, fail the example if conversion yields
`Nothing`, and use `assertLinks fire [(Nothing, linkContext link)]` to check the
exact single creation link.

Run both examples on the current statement. The untraced regression must fail with
`Nothing` in the fired row and the traced control must pass. Then set BUG-14's `status` to `in-progress` in
`docs/bug-reports/14-untraced-timer-reschedule-clears-stored-trace-context.md`, update
its row in `docs/bug-reports/index.md`, and add a line to `docs/bug-reports/log.md` with
`okf log add docs/bug-reports -m "<message>"`.

This milestone leaves `keiro-test` with one failing example. Copy the failure output into
Surprises & Discoveries as the before-fix evidence, and do not commit until Milestone 2
makes the suite pass: the examples and the statement change go in one commit, so that no
commit on `master` has a red suite.

### Milestone 2: the statement

In `scheduleTimerStmt` in `keiro/src/Keiro/Timer/Schema.hs`, replace the two trace
assignments with:

```sql
traceparent = COALESCE(EXCLUDED.traceparent, keiro_timers.traceparent),
tracestate = CASE WHEN EXCLUDED.traceparent IS NULL
                  THEN keiro_timers.tracestate
                  ELSE EXCLUDED.tracestate END,
```

Change nothing else in the statement: the parameter list, the `WHERE
keiro_timers.status = 'scheduled'` guard and the other assignments stay as they are.
Extend the Haddock comment on `scheduleTimerTx` with one sentence stating that a re-arm
without a trace context keeps the stored one and a re-arm with one replaces it.

### Milestone 3: documentation and closure

In `docs/user/operations.md`, add to the timer tracing paragraph that re-arming a
scheduled timer without a context keeps the stored creation context, and that a supplied
context replaces it together with its `tracestate`. Say also what the kept link means:
after an untraced re-arm the fire span links to the last scheduler that supplied a
context, which may not be the one that set the current fire time and payload.

`docs/user` and `docs/adr` are OKF bundles: directories of Markdown documents with YAML
frontmatter and a `log.md`, validated by `okf validate` with `--log-enforce`.
`operations.md` is document `DOC-15` of the first and ADR-60 belongs to the second. For
each edited document, advance the `timestamp` in its frontmatter to the current UTC time
and add a log entry to its bundle with `okf log add docs/user -m "<message>"` or
`okf log add docs/adr -m "<message>"` (add `--preview` first to see the diff). In ADR-60,
extend the sentence about timers with the same re-arm rule.

Add the fix to both changelogs. In the root `CHANGELOG.md`, `## [Unreleased]` holds one
bullet and no subsection; add a `### Bug Fixes` heading below that bullet with an entry
that begins `**keiro**:`, as released sections do. In `keiro/CHANGELOG.md`,
`## [Unreleased]` is empty; add `### Bug Fixes` with the same entry without the package
prefix. Set BUG-14 to `fixed` with `fixedVersion: "unreleased"` and a
`resolution` sentence, and update the bug-report index and log, following the shape of
`docs/bug-reports/12-ops-schema-verification-flags-keiro-managed-binding-view.md`.


## Concrete Steps

Check the shell first, from the repository root:

```bash
nix develop -c z3 --version
```

Run the durable tracing examples:

```bash
nix develop -c cabal test keiro:test:keiro-test --test-show-details=direct \
  --test-option=--match --test-option='/durable tracing/'
```

Before Milestone 2, confirm that both new example names appear in the output. The
traced control passes and the untraced regression reports a failure of this shape:

```text
  expected: Just (TraceContext {traceparent = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01", tracestate = Just "vendor=a"})
   but got: Nothing
```

After Milestone 2 every example in the group passes. Then run the whole suite and the
repository gate:

```bash
nix develop -c cabal test keiro:test:keiro-test --test-show-details=direct
nix develop -c just verify
```

`just verify` includes `adr-validate`, `bug-reports-validate` and
`user-documentation-validate`, which check the documentation edits of Milestone 3.


## Validation and Acceptance

The change is accepted when all of the following hold.

Record the untraced regression failing before the SQL edit and passing afterwards.
The traced control must pass on both runs. Each example checks the complete stored
pair and the identity and count of links on its fire span.

The existing example "deduplicates first-event sleep as wake and leaves legacy timers
unlinked" still passes. It proves that a timer never given a context still fires with an
unlinked span.

No other guarantee changes, and this must be stated with evidence when the plan is
closed. The re-arm still updates `fire_at`, `payload`, `process_manager_name` and
`correlation_id`, which the untraced regression checks through the returned row. A timer that is
`firing`, `fired`, `cancelled` or `dead` is still not resurrected, because the `WHERE`
guard restricts conflict updates to scheduled rows. The example "preserves timer
statement order, Once payloads, and later-source Rearm updates" in `keiro/test/Main.hs`
is the evidence: it re-arms a cancelled timer and expects the row unchanged. It must
pass, and the SQL diff must leave the predicate untouched. The other lifecycle examples
in that file exercise claiming, cancellation and dead-lettering through their own
operations.
Replay and wake identity are unaffected, because the trace columns are advisory (ADR-59)
and no code reads them to decide behaviour.

Check the SQL diff for the scheduling cost that this plan can verify. The statement
remains one upsert on the
primary key with the same parameters, round trips and locks; the new expressions read
two columns of the row the update already holds. The `keiro-bench` release-gate guards do
not cover timer scheduling, so record statement shape as the available cost evidence.

Binaries built before this fix still clear the context when they re-arm a timer. During
a rolling deployment the stored context is safe only from schedulers that carry the fix.
Say so in both changelog entries.


## Idempotence and Recovery

Every step is an ordinary source or documentation edit and can be repeated. The tests
create their own databases through the fixture in `Keiro.Test.Postgres` and leave nothing
behind. Reverting the statement restores the old behaviour for future re-arms. Deploying
the fix preserves context still present in a row. Recovering a pair cleared before
deployment requires a subsequent request that supplies it.


## Interfaces and Dependencies

No public interface changes. `Keiro.Timer.Schema.scheduleTimerTx`,
`Keiro.Timer.scheduleTimer`, `Keiro.Timer.Types.TimerRequest` and the
`keiro.keiro_timers` table keep their types and columns. The only behavioural contract
that changes is the one documented above: on a re-arm of a `scheduled` timer,
`traceContext = Nothing` now means "keep the stored context" where it used to mean
"clear it". No dependency is added or upgraded.

Commits made under this plan carry both trailers:

```text
ExecPlan: docs/plans/349-preserve-stored-timer-trace-context-across-untraced-reschedules-to-fix-bug-14.md
Intention: intention_01m7rva7n0eyjr2gj8fa860bb6
```

Revision (2026-11-21). Split preservation and replacement into independent examples,
made the re-armed field assertions explicit, and aligned lifecycle and recovery
claims with the SQL predicate and stored data.

Revision (2026-12-02). Review against the working tree. Corrected the caller line
references; named the existing `Rearm` example as the test evidence for the status
guard; required one commit for the examples and the fix so no commit has a red suite;
added the `timestamp` and log steps that the `docs/user` bundle needs, and the package
changelog `keiro/CHANGELOG.md`; recorded the decision on what a kept link means; and
recorded the prototype run that confirmed the before and after results.
