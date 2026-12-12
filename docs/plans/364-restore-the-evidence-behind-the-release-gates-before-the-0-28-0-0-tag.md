---
id: 364
slug: restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag
title: "Restore the evidence behind the release gates before the 0.28.0.0 tag"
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
      note: "Pre-implementation round: final gate not at tagged commit; changelog check red at cut; gate alone not no-regression evidence"
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      mode: "update"
      note: "Applied review corrections; paired comparison and coverage table in M8; doc-example check wired post-build"
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T03:15:36Z
      mode: "update"
      note: "Added dependency on new child plan 365 (EP-9)"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-12T21:51:16Z
      mode: "implement"
      note: "M8: gate at the 0.28.0.0 candidate, paired comparison, coverage table; plan complete"
---

# Restore the evidence behind the release gates before the 0.28.0.0 tag

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Keiro 0.28.0.0 is about to be tagged on the strength of two commands, `just verify` and
`just release-gate`. The review record REV-21
(`docs/reviews/keiro-0-22-to-0-28-candidate-review.md`, findings F32, F33 and F34) found that
several of the checks behind those commands pass without checking what they claim, that a
documented operator action has no test at all, and that the retained benchmark evidence was
recorded two days before the outbox schema and claim SQL changed.

After this plan a releaser can rely on the following, each of which is observable. The
operator command `keiro-migrate import-codd-history` and the preflight that guards it are
exercised by `nix develop -c cabal test keiro-migrations-test`. The retirement check refuses
a coverage mapping whose "replacement assertion" is an import line instead of a test. Every
shell proof under `keiro-dsl/test/` is run by `just verify` or is gone. A new command,
`nix develop -c just changelog-exports`, fails when a package removed or changed an export
since the last tag without naming it in that package's changelog. `just release-gate`
refuses to rerun a failed stage for the same candidate until someone has written down why
the failure was not a regression, and `just release-ready` refuses a manifest recorded at a
commit whose tested files differ from `HEAD`. A new benchmark guard measures the outbox
claim against a table that already holds 200,000 published rows. The last milestone is the
gate itself: one `nix develop -c just verify` and one `nix develop -c just release-gate` on
a quiet machine at the commit to be tagged, with the accepted manifest committed. Beside
it the same milestone records a paired, same-machine comparison of that commit with the
commit this initiative started from (`7d410f36`), and a table naming every run-time path
the initiative changed and the harness that measured it, because the gate alone compares
with sources months older at a 1.25 ceiling and cannot show that this initiative cost
nothing.


## Progress

- [x] M1. The Codd preflight, history import and poisoned-ledger recovery cases run in
  `keiro-migrations-test` and pass. Completed 2026-12-11: ten cases restored, 45 examples,
  0 failures.
- [x] M2. The retirement check accepts only named tests in run components; the manifest's
  21 failing mappings are repaired; the conformance baseline no longer lists Languages 4
  and 5 or the word "candidate". Completed 2026-12-11: the strict rule refuses exactly
  the 21 predicted mappings on the old manifest and passes the repaired one; 11 unit cases.
- [x] M3. Fifteen unrun shell proofs run under `just verify`, two are deleted as
  superseded, and `docs/corpus/keiro-dsl-corpus.md` is checked mechanically. Completed
  2026-12-11; the fifteen take 1,676 s together, over the fifteen-minute figure, so on
  the owner's decision the two slowest run only in the release gate (Decision Log).
- [x] M4. `scaffold --codec-comparison` output is compiled and run by a suite, and
  `RmProjectionWithoutNode` and `ProcessInputChanged` each have a test. Completed
  2026-12-11 at `9e2e314c`; the retirement mapping names its three labels.
- [x] M5. `just changelog-exports` exists with unit tests and reports today's known gaps.
  Completed 2026-12-11: 14 unit cases; 104 failures against `keiro-0.27.0.0`, handed to
  plan 363; 2.5 s on the recording machine.
- [x] M6. The rerun and commit-binding policy is enforced by `scripts/release_workflow.py`
  and written into the release skill, `REGRESSION.md`, the evidence README and ADR-58. Completed
  2026-12-11: 10 new release-workflow cases; the 28 existing ones pass unchanged.
- [x] M7. The `retained-sent` guard exists, its baseline is recorded from five samples, and
  it is the eighth guard of the release gate. Completed 2026-12-12: workload `5b17e7b8`,
  registration `1e7fcfba`. The guard prints 0 at the recording revision and 1 with the
  `pg_sleep(0.002)` slowdown. Against `keiro-0.27.0.0`, 0.28 runs at 0.779 (hot-key) and
  0.992 (multi-key). Each invocation runs VACUUM (Decision Log).
- [x] M8. After plans 357, 358, 361, 362 and 363 are Complete: `changelog-exports` is wired
  into `release-static`, and one `just verify` and one `just release-gate` pass at the
  commit to be tagged with the manifest committed.
- [x] M8. The paired comparison of `7d410f36` with the candidate reports no case over 1.10
  in both pairs, and the path-coverage table is filled in and committed.
  Done 2026-12-12: manifest `20261212T163446Z-dd64a1f0` is accepted at `a22e5ce6`. The
  pair has 0 regressions; one case is inconclusive and was accepted by the owner (see
  Outcomes).


## Surprises & Discoveries

- M7 (2026-12-12): a workload that never deletes drifts, and tasty-bench's spread
  estimate cannot tell drift from noise. It derives the spread from successive doubled
  batches, so a per-invocation cost that rises with dead index entries looked like a
  two-standard-deviation spread of 25-40%. A process's mean also depended on how many
  doublings it reached: 57 ms at 34 invocations, 75 ms at 130. The quiet-machine invocation
  count (130) was also double the count under load (66), which a sizing probe taken under
  load would have missed.
- M7 (2026-12-11): the full `just verify` ran the thirteen remaining falsification proofs
  in 1,022 s, against 698 s for the same scripts measured earlier. Other sessions held the
  machine's one-minute load average at 9-16 during that run; the timings in Outcomes are
  the quieter ones.

- M4 (2026-12-11): committing a generated comparison module needs a corpus-manifest row. The
  regen check refuses any file under a `Generated` tree that no scaffold history records,
  unless an `extra-args` row names it as a `--comparison-out`. Commit `4bb0b11a` deleted
  those rows together with the old suites.

- M3 (2026-12-11): the fifteen proofs take 1,676 s together, about 28 minutes, against the
  plan's fifteen-minute figure; `_verify` pays this on every gate and rerun. The per-script
  figures are in Outcomes. `mapped-surface-mutation-test.sh` is 708 s alone because four of
  its mutations edit `keiro-dsl/src`, and each rebuilds the library and its dependants;
  `behavior-complete-mutation-test.sh` is 270 s. No proof was dropped or shortened. The
  owner was asked whether the slowest should move to a recipe that only `release-gate` runs;
  see the Decision Log.
- M3: two of the fifteen had rotted. `mapped-surface-mutation-test.sh` had three
  substitutions that no longer matched (`mappedRootConsumer` became `consumer`,
  `valuesForNode` gained its `service` argument, and generated lambdas now name `value0`
  and `other0`). A non-matching `perl -pi` leaves the file unchanged, so the suite stayed
  green and read as a missed mutation. The patterns are repaired, and every substitution now
  goes through `mutate`, which fails when the pattern changes nothing.
  `structural-mutation-test.sh` failed because of this plan's M2 commit `f4e6b6b7`: the
  extra PASS lines moved a block-buffered stdout flush to land mid-line just before the
  topology proof's stderr message, and the script matches whole lines. The aggregates suite
  now line-buffers stdout.
- M3: deleting `mutation-test.sh` removes the only guard-polarity flip (`./=` to `.==`) on
  the v2 Reservation transducer. The remaining case, "generated guard is bypassed" in
  `aggregate-scalar-expression-mutation-test.sh`, replaces the ScalarAccount guard with
  `PTop`: the same suite and the same harness mechanism, but a different aggregate and a
  different fault.

- M2 (2026-12-11): `harnessAssertions` is a generated list whose labels live in each
  aggregate's `Harness.hs`, not in the proof a mapping names, so a mapping cannot cite them
  by label. Each proof that relies on it now prints one labelled check that the harness is
  non-empty and passes (and the import-planning proof requires the colliding types' laws,
  codec round-trip and transition by name). Labels built by comprehension (the contract
  TypeID checks, the queue-name agreement, the router event counts) gained one whole
  label each. `_generatedContractAgrees` is a compile-time witness with no run-time value;
  it was dropped as an anchor and named in that mapping's disposition instead.
- M2: the repaired mappings' evidence names commit `f4e6b6b7`, the commit that added the
  labels, with the command that runs the mapping's own suite. Two mappings whose earlier
  evidence was a falsification script keep it: `behavior` runs the source-anchor and
  behavior-complete mutation scripts after its suite, and `keiro-dsl-conformance-replay`
  runs `mapped-register-construction-mutation-test.sh`; all three pass at `f4e6b6b7`.
- M2: the checker scans `scripts/` for retired component names, so the new unit cases look
  mapping keys up by test path rather than spelling them.

- M1 (2026-12-11): the plan's expected counts were written for 34 Keiro migrations; plan 365
  added `0035` first. The restored cases therefore expect `replicate 19 AppliedNow` after
  the sixteen imported Keiro migrations, a rerun of `replicate 52 AlreadyApplied`, import
  facts `(52, 23, True)`, and pending issues ending in `0034` and `0035`. The poisoned
  ledger's facts `(5, 5, 0)` and the 23 imported rows are unchanged.

Found while drafting, by reading the code at `43edc0f6`. Each differs from REV-21.

- The deleted Codd fixtures were already synthetic. Commit `1b06789d` is titled "remove
  historical Codd fixtures", but the ten cases it removed from
  `keiro-migrations/test/Main.hs` built their Codd ledger in the test itself
  (`coddFixtureSql` wrote a `sql_migrations` table row by row) and applied the payloads the
  library still embeds (`keiroCoddSourcePayloads`). Nothing historical has to come back;
  restoring them is a `git show` away. The same commit also deleted
  `keiro-migrations/test-legacy/Main.hs`, which held the two drills that
  `docs/plans/189-remove-the-legacy-codd-runner-while-retaining-history-import-compatibility.md`
  said must be ported before deletion. Those two needed the `codd` library and are not
  restored here; see the Decision Log.

- `RmStrongInlineOnly` is not a live code. F33 lists it as live with no test. Its only
  emitter, in `projectionSafety` in `keiro-dsl/src/Keiro/Dsl/Validate.hs`, requires
  `ProjectionSpec.consistency == Just Strong`, and `pProjection` in
  `keiro-dsl/src/Keiro/Dsl/Parser/Aggregate.hs` refuses the `consistency` keyword for
  Language 6. Reproduced with the 0.28.0.0 binary: `projection things consistency = Strong
  key = thingId` fails to parse with "Language 5 aggregate projections do not declare
  consistency". The fixture named `readmodel-strong-inline.keiro` asserts a different code,
  `CatalogQueryWaitWithoutCompatibleCursor`. This code belongs to
  `docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`.

- Fifteen manifests are not accepted, not fourteen. Of the 23 `*-manifest.json` files under
  `keiro/bench/results/release-gates/`, 8 have `accepted: true`, 14 record a failed stage
  and one (`20261115T163643Z-2dadcb44`) is an interrupted run with no stage at all.

- `release-ready` already refuses stale evidence, by content. `check_manifest` in
  `scripts/release_workflow.py` compares a digest that includes every tracked file's bytes
  except the evidence directory and plan documents. The 0.28.0.0 candidate evidence would
  be refused today. What is missing is a message that names the commit and the changed
  files, and any rule about reruns.

- The stage count is wrong in three places and in three different ways. The gate runs one
  correctness stage and seven guards, eight stages. `agents/skills/release/SKILL.md` says
  "all six guards", `keiro/bench/results/release-gates/README.md` says "all six guards" and
  "all seven stages", and the error text in `check_manifest` says "all seven stages".

- A new outbox scenario cannot join the existing `outbox` guard. `scripts/bench_guard.py`
  compares each case with the same case built from a pinned older commit
  (`b8695a0d`). That commit has no such scenario and no `enqueue_seq` column, so the case
  would be inconclusive for ever. It needs its own guard family with its own pinned source.

- The retirement manifest's record for the removed suite `keiro-dsl-conformance-codec-compare`
  says its replacement assertions include `harnessAssertions` and `proveTopologyMachines`.
  Both are import lines in `StructuralCodecProof.hs`. The loose check is what hid F33's
  codec-comparison gap.

- `docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md`
  was still a skeleton when this plan was drafted, so whether it produces a script that
  extracts documentation examples is not known. M8 handles both cases. (Second review
  round: plan 363 now defines `scripts/check-doc-keiro-examples.py` in its M2; M8 keeps the
  conditional wording in case that milestone changes.)

Found in the second review round on 2026-12-09, by reading the tree at `7d410f36`.

- The release cut edits tracked files after the point where M8 first placed its gate.
  Step 3 of `agents/skills/release/SKILL.md` ("leave `## [Unreleased]` in place and insert a
  new" version section; "Existing `[Unreleased]` content becomes that section's body")
  rewrites all nine changelogs, and `excluded_source` in `scripts/release_workflow.py`
  excludes only the evidence directory and Markdown plan documents. A gate accepted before
  that step has a different `source` digest from the commit that is tagged, so it is not
  the tag's evidence. M8 now runs after that step.

- For the same reason a changelog check that reads only `## [Unreleased]` would fail at the
  release cut and stay red afterwards: step 3 empties Unreleased, and the default `--since`
  rule in the first draft ("the highest tag below the current cabal version") keeps
  comparing with `keiro-0.27.0.0` after `keiro-0.28.0.0` exists. The recipe is in
  `release-static`, which `preflight` runs before every gate and every `release-ready`.
  M5 now says which section is read in each state.

- The gate's `identity` is not a stable key for "the same candidate". `identity()` in
  `scripts/release_workflow.py` digests `pg_postmaster_start_time()`, every `PG*`, `NIX*`
  and `PATH` variable and the machine name with the source. Restarting PostgreSQL or
  re-entering the shell after a flake change gives a new identity for unchanged source, so
  a rerun rule keyed on `identity` is bypassed by a reboot. `manifest["inputs"]["source"]`
  is the stable part. M6 keys on it.

- `just release-ready` needs more than the manifest. The `ready` command runs
  `check_artifacts`, which requires `dist-release/<version>/artifacts.json` and a passing
  staged-consumer result less than 24 hours old (`just release-artifacts`, `just
  release-consumer`, step 5 of the release skill), and `check_manifest` requires every
  receipt to be under 24 hours old with an identical `identity`, PostgreSQL start time
  included. M8's first acceptance text asked for `RELEASE_READY`, which this plan cannot
  produce; it is now the release cut's check.

- A passing gate is not evidence that this initiative caused no slowdown.
  `scripts/bench_guard.py` compares the candidate with `REFERENCE_SOURCES`, a module
  constant (`b8695a0d` for five families, `cadfa6ab` for workflow) with no flag or
  environment override, at `CEILING = 1.25`. A change that costs 20% passes, and so does a
  smaller one stacked on headroom spent before this initiative. Nor do the guards reach
  most of what the initiative changes. Read from `keiro/bench/Main.hs`,
  `WorkflowBench.hs`, `DurableTraceBench.hs` and the baseline CSVs:
  the `outbox` family (3 cases) times enqueue, claim, a publisher that always answers
  `PublishSucceeded`, and `markOutboxSentBatchTx`, from a truncated table, so it reaches
  the sent finalize statement and never the rejected, failed or skipped ones; `workflow`
  (4 cases) times `runWorkflow` fresh, replay, suspend and patch in process and never the
  resume worker, the timer worker or collection; `inbox` (38), `command` (15),
  `projection` (12) and `read-model` (10) do not touch anything this initiative changes;
  `producer-identity` times enqueue only and calls `Schema.listOutbox` outside timing. The
  group `durable-tracing` in `keiro-bench` (`timer-100`, `resume-snapshot-1`,
  `resume-snapshot-1000`, each with and without a tracer) does time
  `Timer.drainDueTimersWith` and a resume from a snapshot, but no guard pattern selects it
  and it has no baseline. Nothing times `outbox list` or `inbox list`, and nothing in a
  recipe times an HTTP request: `inspection-interference` in `keiro-ops-http` is a manual
  program that needs an output directory and a rate as arguments, is built only under the
  `compose-example` flag, and is named by no recipe or script.

- `keiro-dsl` has no benchmark that builds. Commit `ab495156` removed the stanzas
  `keiro-dsl-codec-bench`, `keiro-dsl-parser-bench` and `process-scaling` from
  `keiro-dsl/keiro-dsl.cabal` and left their sources under `keiro-dsl/bench/`;
  `docs/user/keiro-dsl-reference.md` ("Parser scaling") still tells the reader to run
  `cabal bench keiro-dsl:keiro-dsl-parser-bench`. Plans 357 to 360 are right that no guard
  measures the DSL, and there is no manual program to fall back on either. This plan
  records the fact in M8's table and leaves the stanzas and the page to the owner.

- The `retained-sent` design has two limits it did not state. A flagged case is confirmed
  by four more processes inside `CONFIRM_SECONDS = 240`, "including fixture setup", so a
  200,000-row setup that takes a minute per process can never be confirmed and the family
  would be inconclusive for ever. And tasty-bench doubles its iteration count until the 5%
  target is met or the 10-second timeout passes, so a growth bound of 200 invocations is
  reached before the timeout whenever one invocation takes under about 50 ms, turning
  noise into an assertion failure, which blocks immediately. M7 now measures both first.


## Decision Log

- Decision (M7, 2026-12-12, owner): each `retained-sent` invocation ends with
  `VACUUM keiro.keiro_outbox`, and the setup runs `VACUUM (ANALYZE)`. As specified, with no
  vacuum and nothing deleted, every claim also walked the dead index entries of all earlier
  invocations. tasty-bench read the resulting drift as a spread of 25-40% of the mean, and
  the deliberate slowdown compared as inconclusive in every pair, so M7's acceptance could
  not be met. Three alternatives were measured and failed: autovacuum off, 2,000 events
  per invocation, and deleting each invocation's rows. Asked how to proceed, the owner chose
  "Add per-invocation VACUUM" over keeping the design and accepting exit 2, dropping the
  guard, or pausing M7. The timed cost therefore includes one visibility-map-guided vacuum.
  The growth bound is 300 invocations, not 200, because a quiet process made 130. The
  evidence is in `keiro/bench/results/retained-sent-v1/README.md`.
  Date: 2026-12-12

- Decision (M3, 2026-12-11, owner): `mapped-surface-mutation-test.sh` (708 s) and
  `behavior-complete-mutation-test.sh` (270 s) move out of `verify` into
  `release-falsification-proofs`. The gate's correctness stage now runs `_release-verify`,
  which is `_verify` plus that recipe, so every gate and rerun still runs all fifteen;
  `just verify` keeps thirteen, 698 s. Both recipes run through
  `scripts/run-falsification-proofs.sh`, which keeps the clean-tree check and the timing
  lines. Rationale: the owner chose this over keeping all fifteen in `verify` (about 28
  minutes) and over moving four.
- Decision (M6, 2026-12-11): the same-source control is made mechanical by an optional
  `--reference-source COMMIT` on `scripts/bench_guard.py`, and by three informational
  fields in its `result.json`: `candidate_commit`, `candidate_clean` and
  `reference_override`. The release gate never passes the option. An attribution counts
  a control only when the guard result names the failed family, a clean candidate, and
  candidate and reference both at the rejected manifest's commit. Rationale: no artifact
  recorded the candidate's commit, so "built from the same commit" could not be checked;
  the option changes no ceiling, sample count or comparison.
- Decision (M6): a guard result is a confirmed regression when the stage's `result.json`
  says `regression`. The producer-identity guard writes no such file, so its failures need
  an attribution but no control.
- Decision (M5, 2026-12-11): a wildcard export narrowed (`T (..)` to `T` or to a list) is
  a removal and must be named under Breaking Changes, like a removed constructor.
  Rationale: the narrowing removes constructors or fields from the public API, which
  breaks callers exactly as removing the names would.
- Decision (M5): modules named in `reexported-modules` count as exposed modules, with no
  export comparison. Rationale: a package that stops re-exporting a module breaks its
  importers just as removing one does; the export list belongs to the other package.

- Decision: Restore the Codd preflight, import and recovery cases into the default
  `keiro-migrations-test` suite and keep the import path in 0.28.0.0. Owner may overturn.
  Rationale: `keiro-migrate import-codd-history`, `preflightFreshLedgerOverCodd` and
  `Keiro.Migrations.History.Codd` are documented operator actions in
  `keiro-migrations/README.md`, `docs/user/migration-ownership.md` and
  `docs/user/migrations.md`, and ADR-10 keeps the preflight. The alternative, removing the
  import at 0.28.0.0 with the other retirements, is a product decision about databases
  first created under `keiro-migrations 0.1.0.0`; if the owner takes it, M1 is replaced by
  deleting the module, the subcommand, the `pg-migrate-import-codd` dependency and the three
  documentation sections, and by listing the removals under Breaking Changes.
  Date: 2026-12-10

- Decision: Do not restore the two legacy drills (sentinel-ledger realignment and the
  `0.1.0.0` schema relocation). Record their loss in plan 189 and `docs/backlog.md`.
  Rationale: they ran the retired `codd` library, which this workspace can no longer
  solve. Plan 189 owns porting them to plain SQL; this plan only corrects its record that
  the legacy suite still exists.
  Date: 2026-12-10

- Decision: A replacement assertion must be the complete label of a test in a file that
  belongs to a test component a `_verify` recipe runs. Identifiers and label fragments are
  refused.
  Rationale: a scratch trial of this rule against the current manifest refused 21 of 52
  mappings (40 of 331 anchors): 26 anchors are Haskell identifiers such as
  `harnessAssertions`, 14 are fragments of a label.
  Date: 2026-12-10

- Decision: Wire fifteen unrun shell proofs into `just verify` and delete
  `mutation-test.sh` and `mapped-surface-locality-test.sh`.
  Rationale: the fifteen are falsification proofs (they break a generated file and require
  a named assertion to fail), all but two were updated for Language 6 on 2026-12-05 or
  2026-12-06, and six are cited by the retirement manifest as evidence. No passing test
  supersedes a proof that a suite can fail. The two deleted ones are covered elsewhere,
  as Plan of Work states.
  Date: 2026-12-10

- Decision: Keep `scaffold --codec-comparison` and add a compiled check. Owner may overturn.
  Rationale: the flag is documented in `docs/user/keiro-dsl-cli.md`,
  `docs/guides/brownfield-migration-and-transducer-modeling.md` and four other pages, and
  ADR-13 names codec comparison as migration evidence. It is brownfield tooling, not a
  predecessor-language reader. The compiled check uses a synthetic historical codec, in
  keeping with the manifest's recorded decision to retire comparisons against the concrete
  previous codec.
  Date: 2026-12-10

- Decision: The changelog check lands as its own recipe in M5 and joins `release-static`
  only in M8.
  Rationale: it fails today (two removed modules unnamed, stray bullets in four package
  changelogs) and plan 363 owns the repair. Wiring it earlier would break `just verify` for
  every other plan in the MasterPlan.
  Date: 2026-12-10

- Decision: A failed gate stage may be rerun for an unchanged candidate only after an
  attribution record is written, and the accepted manifest links every rejected manifest it
  supersedes. A waiver is never the default path. Owner may overturn.
  Rationale: `keiro/bench/REGRESSION.md` says there is no retry-until-green loop, which is
  true inside one guard run and false across runs: nothing stops running the gate again
  until it passes. Requiring a written reason keeps the rerun and makes it auditable.
  Date: 2026-12-10

- Decision: The retained-population scenario is a new guard family named `retained-sent`
  with the commit that introduces it as its pinned reference source.
  Rationale: see the sixth discovery. This follows the precedent of the `workflow` family,
  whose reference is the commit that added its workloads.
  Date: 2026-12-10


- Decision: M8 runs as step 4 of `agents/skills/release/SKILL.md`, after that skill's steps
  1 to 3 (version confirmation and the changelog version sections) and `just
  release-prepare` are committed. Owner may overturn.
  Rationale: see the first discovery of the second review round. The alternative keeps the
  release cut wholly outside this plan; then M8's gate is a rehearsal, the release cut runs
  the gate again at the tagged commit, and `accepted-gate.json` and the paired comparison
  are recorded there instead. Both are honest; this one runs the gate once. Steps 5 to 7
  (archives, Hackage, the GitHub release) stay outside this plan either way.
  Date: 2026-12-09

- Decision: The rerun rule is keyed on `inputs.source`, not on `identity`.
  Rationale: see the third discovery of the second review round. A reboot must not turn a
  rejected candidate into a new one.
  Date: 2026-12-09

- Decision: `changelog-exports` reads the Unreleased section together with the section
  headed by the current cabal version when no tag for that version exists, and compares
  with the tag of the current version once it exists.
  Rationale: see the second discovery of the second review round.
  Date: 2026-12-09

- Decision: M8 adds a paired comparison of `7d410f36` with the candidate for the six CSV
  families and `durable-tracing`, accepted at a mean ratio of 1.10 in both of two
  opposite-order pairs. It is evidence for this initiative, not a stage of the release
  gate. Owner may overturn the ceiling.
  Rationale: the owner asked that the initiative cause no performance regression, and the
  gate cannot show that (fifth discovery of the second review round). `bench_guard.py`
  cannot take another reference without an edit, so the comparison runs the two
  `keiro-bench` executables directly with the guard's own options and reads the CSVs with
  the guard's own `estimates`. 1.10 is the tightest ceiling ADR-58 already uses for
  adjacent pairs (the producer guard); each mean is sampled to a 5% relative deviation, so
  a tighter ceiling on a ratio of two means would fail on noise. No baseline CSV,
  `REFERENCE_SOURCES` entry, ceiling or confirmation rule changes.
  Date: 2026-12-09

- Decision: M7 should land before milestone 4 of
  `docs/plans/362-close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock.md`.
  Rationale: the `retained-sent` reference is pinned to the commit that adds the workload.
  If that commit precedes the finalize fence, the new guard measures the fence against
  retained rows in every later gate; if it follows, only M8's paired comparison does, and
  only from an empty table.
  Date: 2026-12-09


## Outcomes & Retrospective

M8 (2026-12-12): complete.

- Candidate `a22e5ce6`, after release-skill steps 1 to 3 (`c443a7b9`) and an empty
  `release-prepare`. `changelog-exports` is in `release-static`, and the new
  `doc-keiro-examples` recipe runs in `_verify` after `haskell-verify`.
- `just verify` passed. The first `just release-gate --fresh`
  (`20261212T151748Z-3ce336a0`) passed correctness and seven guards. Its read-model guard
  was inconclusive on one case: the unchanged reference drifted from 64.55 to 79.39 µs
  within the run. The case was attributed `environmental` in
  `20261212T151748Z-3ce336a0-attribution.json`, the first attribution record. The rerun
  (`20261212T163446Z-dd64a1f0`, accepted) measured read-model afresh, with the case at
  0.996, and reused the other eight stages. Its `supersedes` names the rejected run.
- Paired comparison against `7d410f36`: 105 cases, 0 regressions. Eight were
  inconclusive in attempt 1 and passed in attempt 2. One stayed inconclusive and was
  accepted by the owner, as recorded in
  `keiro/bench/results/release-gates/0.28.0.0-candidate/initiative-pair/README.md`.
- `accepted-gate.json` names the manifest, its SHA-256 and its commit.

Coverage table, also copied into the README:

| Path changed | Owning plan | Harness that times it | Result |
|---|---|---|---|
| Outbox claim, publish, sent finalize (`markOutboxSentBatchTx`) | 362 M4 | `outbox` guard (3 cases, empty table); `retained-sent` guard (2 cases, 200,000 sent rows); paired comparison `outbox` | `GUARD(outbox)=0` and `GUARD(retained-sent)=0` in manifest `20261212T163446Z-dd64a1f0`; paired `outbox` ratios 0.959 to 1.033, all passed. |
| Outbox rejected, failed and skipped finalize statements | 362 M4 | none: the bench publisher always succeeds | not measured by any harness; substitute: plan 362's `EXPLAIN (ANALYZE, BUFFERS)` plans on 200,000 rows (`keiro/bench/results/outbox-finalize-fence-v1/plans.txt`, `plans-many-publishing.txt`). The single-row statements have the same plan and buffers before and after the fence. |
| `outbox list` and `inbox list` paging SQL | 362 M3 | none | not measured by any harness; substitute: plan 362's plans on 200,000 rows (`outbox-finalize-fence-v1/README.md`). The pending page uses `claim_order_idx` and reads 71 buffers. The sent and no-status pages read 11,489 buffers, the same as the old full load, with no disk sort. Inbox pages read 8 to 101 buffers. |
| HTTP `Host` check on every request; `/health` and `/ready` | 362 M1, M2 | none in a gate; `inspection-interference` is manual and unrun | not measured by any harness; substitute: plan 362's paired `GET /wf/list` medians, base, candidate, candidate, base: 2210.1, 2229.4, 2231.7 and 2213.7 µs, ratio of means 1.008 (`outbox-finalize-fence-v1/http-medians.txt`). |
| Workflow step, await, patch, replay | 361 (states it changes none) | `workflow` guard (4 cases); paired comparison `workflow` | `GUARD(workflow)=0`. Paired `workflow` ratios 0.986 to 1.038, all passed in attempt 2. In attempt 1, `workflow.patch.steps-4` was inconclusive (0.987, 1.116). |
| Workflow start: refusing a stream another identity holds | 365 | `workflow` guard; paired comparison `workflow` | As the row above. Plan 365's own paired medians: 1.016 (fresh), 1.003 (suspend), 1.018 (patch), against 1.05. |
| Timer worker claim and fire | 361 M2 | paired comparison `durable-tracing` (`timer-100`); no guard | Paired `timer-100` and `timer-100/tracer` ratios 0.977 to 1.087, all passed. |
| Workflow resume from snapshot | 361 M1 | paired comparison `durable-tracing` (`resume-snapshot-1`, `-1000`); no guard | Paired ratios 0.978 to 1.039, all passed in attempt 2. In attempt 1, `resume-snapshot-1000` was inconclusive (1.151, 1.026). |
| Resume worker candidate scan, collection, identity classifier | 361 M1; 365 | none | not measured by any harness; substitute: plan 361's added-statement inventory. Statements are added only on the park, fire-error and operator-cancel paths, and the classifier is a pure function over rows already read. Plan 365 measured collection eligibility on a backlog where most rows are eligible: 292 against 102 ms, with equal buffers, because the parallel plan is lost. The owner accepted that cost. |
| `keiro-dsl` parse, check, scaffold (build time, not run time) | 357, 358 | `keiro-dsl-parser-bench`, restored by plan 358 M0 (manual, not in a gate); `check` timed on the built binary by plan 357 | Parse: plan 358's paired medians 0.995 to 1.038 against 1.10, scaling 1.96 to 2.01 against 2.5. Check: plan 357's medians 0.989 to 1.050 against 1.25. Scaffold: not measured by any harness. Plan 357 left `Scaffold.hs` unedited; plan 358 records a small consistent `domain-outcomes` cost in `keiro-dsl/bench/results/plan-358/README.md`. EP-3 and EP-4 time the corpus. |
| Inbox, command, projection, read-model paths | none expected | their guards; paired comparison | All four guards 0 (read-model after the attribution of `20261212T151748Z-3ce336a0`). Paired ratios: inbox 0.866 to 1.057, command 0.896 to 1.076, read-model 0.833 to 1.026 (all passed); projection 0.959 to 1.107, with one case inconclusive after two attempts, `projection.inline.legacy.three-groups`, which the owner accepted as noise on 2026-12-12. |

M1 (2026-12-11). The Codd preflight (four cases), combined history import (four), poisoned-ledger
recovery (one) and the legacy payload-byte case are back in `keiro-migrations-test`, with
`validateHistoryMappingTargets` asserted in the plan-shape case. The rule in
`keiro-migrations/app/Main.hs` that `--allow-fresh-ledger-over-codd` applies only to `up`
needs the executable and remains untested.

M3 (2026-12-11). `dsl-falsification-proofs` runs the fifteen scripts from `_verify` and
fails if any leaves `keiro-dsl/test` changed. Elapsed seconds, one serial run each on the
recording machine (Apple M5 Ultra), with warm builds except where a script rebuilds what
it mutates:

| Script | Seconds |
| --- | ---: |
| `aggregate-scalar-expression-mutation-test.sh` | 137 |
| `aggregate-scalars-mutation-test.sh` | 25 |
| `behavior-complete-mutation-test.sh` | 270 |
| `source-anchor-mutation-test.sh` | 52 |
| `structural-mutation-test.sh` | 133 |
| `domain-command-outcome-mutation-test.sh` | 48 |
| `mapped-queue-mutation-test.sh` | 54 |
| `mapped-readmodel-mutation-test.sh` | 32 |
| `mapped-surface-mutation-test.sh` | 708 |
| `projection-supply-mutation-test.sh` | 47 |
| `router-mutation-test.sh` | 50 |
| `workflow-mutation-test.sh` | 35 |
| `structural-nominal-mutation-test.sh` | 36 |
| `structural-nominal-key-ordering-mutation-test.sh` | 46 |
| `diff-test.sh` | 3 |
| Total | 1,676 |

`structural-mutation-test.sh` and `mapped-surface-mutation-test.sh` are their passing
reruns after the repairs in Surprises; the other thirteen passed on the first run. The
corpus check (`scripts/check-corpus-document.py`) reads files only and takes 0.022 s; its
seven unit cases take 0.054 s. `mutation-test.sh` and `mapped-surface-locality-test.sh` are
deleted.

M7 (2026-12-12). `retained-sent` is the eighth guard: nine gate stages. The workload is in
`5b17e7b8` and the registration and baseline in `1e7fcfba`. The baseline is 63.7 ± 5.6 ms
(hot-key) and 60.2 ± 4.0 ms (multi-key), taken from five runs at load 2.3-3.5. Setup takes
2.4-3.4 s; at most 130 invocations were observed, and the bound is 300. Both acceptance runs
behaved as required, `GUARD(retained-sent)=0` at the recording revision and `=1` with the
slowdown, and the 0.27 comparison shows no slowdown. Evidence and figures are in
`keiro/bench/results/retained-sent-v1/README.md`.

M4 (2026-12-11). The comparison module for `ArtifactInfo` is committed, regenerated with its
corpus through an `extra-args` row in `keiro-dsl/test/conformance-corpus-manifest.txt`, and
run by `Conformance.Structural.CodecCompareProof`. Its three labels pass, and the differing
codec acts as the negative control: it must report a difference at `display_name`. The
hspec cases "warns when an aggregate projection has no read model node", "refuses
consistency on an aggregate projection" and "classifies a removed process as breaking for
each input field" pass. The emitter case now pins the committed bytes, and plan 359 is told
that `RmStrongInlineOnly` is unreachable.

M5 (2026-12-11). `scripts/check-changelog-exports.py` reads the tag's files through one
`git cat-file --batch` process and finishes in 2.5 s (Apple M5 Ultra; the budget is ten
seconds). Against `keiro-0.27.0.0` it reports 104 failures, recorded in plan 363's
Surprises: 99 removed or changed exports not named, four Unreleased sections with entries
before the first heading, and one IR-71 bullet added to the published `## 0.27.0.0`
section of `keiro/CHANGELOG.md`. No exposed module lacks an export list, so the allowlist
is empty. The recipe is not yet in `release-static`; M8 adds it once plan 363 has made it
pass.

M6 (2026-12-11). `release-gate` calls `attribution_supersedes` after preflight and before the
manifest is created, so a refused rerun writes nothing. `check_manifest` verifies the
`supersedes` checksums, requires the gate's commit to be an ancestor of `HEAD` with only
retained evidence and plan notes changed since, and computes its stage count from `GUARDS`.
No ceiling, confirmation count or baseline is read or written by the new code; the reuse
and later-failure rules are untouched, and the 28 existing cases pass unchanged.

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original purpose. Before marking the plan complete,
distill durable project context from the Decision Log, Surprises & Discoveries, and
this section into docs/adr/. Keep task-local execution details here.

(To be filled during and after implementation.)


## Context and Orientation

Keiro is a Haskell event-sourcing framework in eight packages, each a directory at the
repository root with a `.cabal` file and a `CHANGELOG.md`: `keiro-core`, `keiro`,
`keiro-pgmq`, `keiro-migrations`, `keiro-test-support`, `keiro-dsl`, `keiro-ops` and
`keiro-ops-http`. This plan is the eighth child (EP-8) of
`docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`.
The MasterPlan gives it F32 to F34, ownership of the script that compares removed exports
with the changelogs, and the Phase 1 gate. Its early milestones depend on nothing. Its last
milestone waits for every other Phase 1 plan.

Recipes live in `Justfile`. `just verify` takes a workspace lock and runs the private
recipe `_verify`, whose dependency list is the whole correctness suite: `release-static`
(document and inventory checks that need no build), the Haskell test suites
(`haskell-test`), and about twenty named proofs. `just release-gate` runs
`scripts/release_workflow.py gate`: a preflight, then a "correctness" stage that is
`just _verify`, then seven benchmark guards through `scripts/bench-regression.sh`. Each
stage writes a receipt (a JSON file with its command, status and log checksum) and the run
writes a manifest (a JSON file that lists the receipts and says `accepted: true` or
`false`) under `keiro/bench/results/release-gates/`. `just release-ready <manifest>` checks
an accepted manifest against the current tree before publication. The steps a releaser
follows are in `agents/skills/release/SKILL.md`.

A benchmark guard is a fixed workload whose timing on this machine is compared with the
same workload built from a pinned older commit, the reference source.
`scripts/bench_guard.py` holds the pins in `REFERENCE_SOURCES` and fails a case whose mean
is more than 1.25 times the reference. Each family also has a CSV of historical timings,
`keiro/bench/baseline-<family>.csv`, which supplies the list of required case names. The
workloads are in `keiro/bench/Main.hs`. The outbox is the table `keiro.keiro_outbox` of
integration events waiting to be published; a publisher claims pending rows in enqueue
order, publishes them and marks them `sent`. Sent rows stay until a retention job deletes
them. Every existing outbox scenario (`runScenario`) begins with `TRUNCATE
keiro.keiro_outbox`, so the claim never runs against retained rows. Migration
`keiro-migrations/migrations/0034.sql` added the `enqueue_seq` column and rebuilt the
claim indexes on 2026-12-08.

Codd was Keiro's first migration runner; `pg-migrate` replaced it. A database created under
the old runner has a ledger table `codd.sql_migrations` (or `codd_schema.sql_migrations`)
and no native ledger. The preflight `preflightFreshLedgerOverCodd` in
`keiro-migrations/src/Keiro/Migrations.hs` stops `keiro-migrate up` from starting a fresh
native ledger over such a database, and `keiro-migrate import-codd-history`
(`keiro-migrations/app/Main.hs`, using `frameworkCoddSourceConfig` and
`frameworkCoddHistoryMappings` from `keiro-migrations/src/Keiro/Migrations/History/Codd.hs`)
imports the old history so that the native plan treats the first sixteen Keiro migrations
as applied. A "poisoned ledger" is what results from running `up` before the import.

`keiro-dsl` turns a `.keiro` specification into Haskell modules; Language 6 is the only
language it executes. Its tests are one hspec suite (`keiro-dsl/test/Main.hs`) and about
thirty compiled conformance suites under `keiro-dsl/test/conformance-*`, each of which
compiles committed generated code and runs a proof program that prints `PASS` or `FAIL`
lines from a list of `("label", Bool)` pairs or `assert "label"` calls.
`keiro-dsl/test/conformance-baseline.json` lists every compiled suite and is read by
`keiro-dsl/test/Keiro/Dsl/ConformanceBaseline.hs`. The retirement manifest
`docs/maintenance/pre-1.0-compatibility-retirement.json` records, for each of 52 old test
groups deleted with Languages 1 to 5, which current test replaces it (`coverageMappings`);
`scripts/check-compatibility-retirement.py` validates it in the
`compatibility-retirement-policy` recipe. A falsification proof (the repository says
"mutation test") is a shell script that edits one committed file, runs a suite, requires a
named assertion to fail, and restores the file.

`scaffold --codec-comparison NAME --comparison-out FILE` writes a module exporting
`compareWithHistorical`, which a consumer compiles beside a hand-written
`HistoricalCodec` to show that a generated codec reads and writes the same bytes as the
codec it replaces. The emitter is `emitCodecComparison` in
`keiro-dsl/src/Keiro/Dsl/Scaffold.hs`; the engine is `Keiro.Dsl.CodecCompare`. Commit
`4bb0b11a` deleted the suite `keiro-dsl-conformance-codec-compare` and every committed
comparison module, so only a text assertion in the hspec suite remains.

Relevant ADRs. `docs/adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md`
requires that every old assertion about a function that remains supported has a passing
Language 6 replacement; M1 to M4 restore that for the Codd import, the retirement mappings
and the comparison flag. `docs/adr/0010-keiro-guards-fresh-native-history-over-codd-ledgers.md`
defines the preflight M1 tests and the recovery it documents.
`docs/adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md`
governs M6 to M8: a guard measures a stated fixed workload, fixture growth has an explicit
bound, a new CSV is recorded from five serial samples on a quiet machine with a README, the
recording revision must reproduce its own baseline, and a failing gate never justifies
moving a baseline. `docs/adr/0068-outbox-publication-follows-enqueue-sequence.md` describes
the claim order M7 measures. `docs/adr/0013-structural-coverage-is-reporting-first-and-opacity-gates-are-opt-in.md`
is why codec comparison stays. No cross-repository ADR applies. The unfinished
`docs/plans/347-make-the-release-gate-benchmark-guards-robust-to-machine-load.md` would add
an `ENVIRONMENT_BUSY` status to the guards; nothing here depends on it, and M6's
attribution record has a classification that plan can reuse.


## Plan of Work

### M1. Restore the Codd tests

Recover the deleted cases with `git show 1b06789d^:keiro-migrations/test/Main.hs` and put
them back into `keiro-migrations/test/Main.hs`: the `describe` groups "codd-ledger
preflight" (four cases), "combined Codd history import" (four cases) and "poisoned-ledger
recovery" (one case), the case "preserves every legacy payload byte recorded by
migrations.lock", the `validateHistoryMappingTargets plan frameworkCoddHistoryMappings`
assertion, and the helpers `assertBlockedCoddPreflight`, `importFixture`,
`postCoddImportPendingIssues`, `assertPoisonedLedger`, `findLockfile`, `importOutcomes`,
`applyLegacyPayloads`, `installCoddLedger`, `coddFixtureSql` and the four statements.
Restore `pg-migrate-import-codd ^>=1.2.0.0` in the test suite's `build-depends` in
`keiro-migrations/keiro-migrations.cabal`. The plan has grown by one migration since the
deletion (0034), so in `importFixture` the expected `up` outcomes end in `replicate 18
AppliedNow`, the rerun is `replicate 51 AlreadyApplied`, the import facts are `(51, 23,
True)`, and `postCoddImportPendingIssues` gains `("keiro", "0034")`, the name
`keiro-migrations/migrations/manifest` gives the newest migration; check the recovered list
against the manifest for 0033 as well, and make the same adjustment in the poisoned-ledger
case. The rule in `app/Main.hs` that `--allow-fresh-ledger-over-codd` applies only to `up`
needs the executable and stays untested; say so in Outcomes. In
`docs/user/migrations.md` ("Repository verification") and `keiro-migrations/README.md`
("Testing") say that the suite covers the Codd preflight and import. In plan 189 add a
Surprises entry that the legacy suite was deleted by `1b06789d` before its drills were
ported, and correct row 189 of `docs/backlog.md` to match.

### M2. Make the retirement check and the baseline say what is true

In `scripts/check-compatibility-retirement.py` replace the `anchor not in contents` test
with two requirements. The replacement's `test` file must lie under an `hs-source-dirs`
directory of a test suite listed in the manifest's `testComponents` for a cabal file whose
suites a `_verify` recipe runs (`keiro-dsl/keiro-dsl.cabal`, `keiro/keiro.cabal`), or be a
shell script that a recipe reachable from `_verify` runs; compute the latter by reading
`Justfile`. Each anchor must equal a whole test label in that file: the string argument of
`it`, `describe`, `prop`, `specify`, `assert`, `assertion` or `check`; the first string of
a `("label", …)` pair; or, in a shell script, the text after `ok: ` or `PASS: ` or the
argument of `expect_red`. Labels built by concatenation (`prefix <> "register automatic"`)
are matched by their rendered form only if the manifest gives the full rendered label and
the file contains both parts; otherwise choose another label. Add unit cases to
`scripts/tests/test_compatibility_retirement.py`: an identifier anchor is refused, a label
fragment is refused, a file outside every suite is refused, a full label passes.

Then repair the 21 mappings the rule refuses. For each, replace identifier anchors with
the labels of the assertions that actually cover the old case, and where no such assertion
exists add one to the proof program. Three need new assertions rather than relabelling:
`skeleton` and `keiro-dsl-conformance-skeletons` (the proof prints one `PASS` line; turn
its checks into labelled pairs), `keiro-dsl-conformance-import-planning` (only
`harnessAssertions`), and `keiro-dsl-conformance-codec-compare` (M4 supplies it). Refresh
each repaired mapping's `evidence.revision` and `command`.

In `keiro-dsl/test/conformance-baseline.json` set `primaryLanguageVersions` to `[6]` and
remove "candidate " from the sixteen suite reasons that begin "candidate Language 6". In
`keiro-dsl/test/Keiro/Dsl/ConformanceBaseline.hs` add an assertion that the primary list
equals the registered language numbers, so a stale entry fails. Leave the role names
`candidate-primary` and `published-compatibility` in that file alone; they depend on types
plan 359 deletes.

### M3. Run or delete every shell proof, and check the corpus page

Eight of the 25 scripts under `keiro-dsl/test/` are run today:
`compatibility-retirement-test.sh` (recipe `compatibility-retirement-policy`),
`history-dependent-holes-mutation-test.sh` (`initial-hole-proof`),
`process-reaction-mutation-test.sh` and `process-hydration-test.sh`
(`process-reaction-proof`), `checked-mapping-adoption-test.sh`
(`checked-mapping-adoption`), `mapped-register-construction-mutation-test.sh`,
`mapped-structural-enum-equality-mutation-test.sh` and
`consumer-enum-literal-sampling-test.sh` (recipes of the same names with `-proof`).

Add a recipe `dsl-falsification-proofs` to `Justfile`, in `_verify`'s dependency list, that
runs these fifteen in sequence: `aggregate-scalar-expression-mutation-test.sh`,
`aggregate-scalars-mutation-test.sh`, `behavior-complete-mutation-test.sh`,
`source-anchor-mutation-test.sh`, `structural-mutation-test.sh`,
`domain-command-outcome-mutation-test.sh`, `mapped-queue-mutation-test.sh`,
`mapped-readmodel-mutation-test.sh`, `mapped-surface-mutation-test.sh`,
`projection-supply-mutation-test.sh`, `router-mutation-test.sh`,
`workflow-mutation-test.sh`, `structural-nominal-mutation-test.sh`,
`structural-nominal-key-ordering-mutation-test.sh` and `diff-test.sh`. The retirement
manifest cites `behavior-complete-mutation-test.sh`, `source-anchor-mutation-test.sh`,
`domain-command-outcome-mutation-test.sh`, `router-mutation-test.sh` and `diff-test.sh`
among these as evidence (and `mapped-register-construction-mutation-test.sh` and
`compatibility-retirement-test.sh`, which already run). Run each once before wiring it;
none has run in a gate since the Language 6 rename, so expect to repair paths or expected
strings. The two structural-nominal scripts were last touched on 2026-09-17 and are the
likeliest to need it. Each script must leave `git status --porcelain -- keiro-dsl/test`
empty; make the recipe assert that after each one. Have the recipe print each script's
elapsed seconds, and record the fifteen figures and the total in Outcomes. `_verify` is
also the gate's correctness stage, so this time is paid on every gate and every rerun. If
the total exceeds fifteen minutes on the recording machine, say so in Surprises with the
per-script figures and ask the owner whether the slowest move to a recipe that only
`release-gate` runs; do not drop or shorten a proof to meet the figure.

Delete `keiro-dsl/test/mutation-test.sh`: its single mutation, breaking a generated guard
in a transducer of `keiro-dsl-conformance-aggregates-language6`, is the case "generated
guard is bypassed" of `aggregate-scalar-expression-mutation-test.sh` against the same
suite. Delete `keiro-dsl/test/mapped-surface-locality-test.sh`: it mutates nothing and
runs the hspec group "mapped surface qualification" (which composes
`projection-catalog-grown.keiro-workspace`) and the suite
`keiro-dsl-conformance-projections-language6`, both run by `cabal test keiro-dsl:tests`.
Update the command block in `docs/user/mapped-consumer-adoption.md` accordingly.

`docs/corpus/keiro-dsl-corpus.md` is hand-written and describes Languages 1 to 5 as
accepted, a "Historical source-language lane" of thirteen fixtures, and three scripts that
no longer exist (`process-mutation-test.sh`, `replay-mutation-test.sh`,
`id-domain-migration-mutation-test.sh`). Keep it hand-written, because its value is the
one-line description of each entry, and check it: add `scripts/check-corpus-document.py`,
which fails when a backticked path in the page does not exist under `keiro-dsl/`, when a
compiled suite in `conformance-baseline.json` or a `keiro-dsl/test/*.sh` script is missing
from the page, or when the page contains "Language 1", "Languages 1", "compatibility-only"
or "deprecation warning". Add unit tests in `scripts/tests/test_corpus_document.py`, run
both from a new recipe `corpus-document-policy` listed in `release-static`, and rewrite the
page until it passes. `release-static` runs in the preflight of every gate and every
`release-ready`, so the script reads files only and must finish in under five seconds;
record its elapsed time in Outcomes.

### M4. Compile the comparison module and test two diagnostics

Generate the comparison module for the structural fixture with the built tool and commit
it at
`keiro-dsl/test/conformance-aggregates-language6/structural/Generated/StructuralConformance/Structural/CodecCompare/ArtifactInfo.hs`.
Add `Conformance/Structural/CodecCompareProof.hs` beside the existing proofs in that
directory and list both modules in the `keiro-dsl-conformance-aggregates-language6` suite
in `keiro-dsl/keiro-dsl.cabal`. The proof builds two `HistoricalCodec ArtifactInfo` values:
one that delegates to the generated codec, and one that differs in one field spelling. It
calls `compareWithHistorical` over a small directory of JSON goldens (five files; the
deleted `fixtures/generated-parity` directory at `4bb0b11a^` is a model) and asserts, as
labelled pairs, "codec comparison: an identical historical codec reports parity",
"codec comparison: a differing historical codec reports a difference" and "codec
comparison: declared branch coverage is complete". Do not reuse the removed suite name;
`keiro-dsl-conformance-codec-compare` is in the manifest's `retiredInvocations`. Extend
the hspec case "emits an opt-in non-production runner without entering the ordinary module
registry" in `keiro-dsl/test/Main.hs` to require that the committed file's bytes equal
`codecComparisonModule`'s output, so the committed module cannot drift from the emitter.
Point the manifest mapping `keiro-dsl-conformance-codec-compare` at the three new labels.

For the diagnostics, add `keiro-dsl/test/fixtures/projection-without-readmodel.keiro` (an
aggregate with `projection things key = thingId`, a total `status-map`, and no `readmodel`
node) and an hspec case "warns when an aggregate projection has no read model node"
asserting that the warnings are exactly `[RmProjectionWithoutNode]` and there are no
errors. Add a case "classifies a removed process as breaking for each input field" that
diffs `test/fixtures/process-reactions-minimal.keiro` against a new
`process-reactions-removed.keiro` (the same file without the process) with `diffFixtures`
and expects `ProcessInputChanged` and `DerivedIdentityChanged` among the breaking codes.
Add a parser case "refuses consistency on an aggregate projection" expecting the message
quoted in Surprises. `RmStrongInlineOnly` gets no fixture; tell plan 359 through its
Surprises section that the code is unreachable and that the refusal message says
"Language 5".

### M5. The changelog and export check

Add `scripts/check-changelog-exports.py` and a recipe `changelog-exports`. Given `--since
TAG` (default: the highest `keiro-X.Y.Z.W` tag not above the current cabal version, parsed
as `blueprint_preflight` parses tags), it reads each package's cabal file and exposed
modules at the tag and at the working tree, with no build. Read the tag's files through one
`git archive TAG` into a temporary directory or one `git cat-file --batch` process, not one
`git show` per module: the recipe joins `release-static` in M8 and must stay under ten
seconds.

Which changelog section must name a change depends on the release state, because step 3
of the release skill moves the Unreleased entries under a `## <version> — <date>` heading
before the gate runs. Call the section headed by the current cabal version the version
section. When the default tag is below the current version (a candidate), a name may
appear in `## [Unreleased]` or in the version section, and the heading rule below applies
to both. When the default tag equals the current version (released, version not yet
bumped), the comparison is from that tag and names must appear in `## [Unreleased]`; the
version section is then a published section and falls under the byte-identity rule.
Wherever the rest of this milestone says "Unreleased", read it with this rule.

For each package it computes: exposed modules removed (including modules listed under a
flag conditional); and, for each module exposed at both ends, the names removed from the
export list and the exported names whose top-level type signature text, with whitespace
collapsed, differs. A removed module or name must appear in that package's `## [Unreleased]`
section under `### Breaking Changes`; a changed signature must appear anywhere in the
section. A name "appears" when it occurs as a whole identifier, qualified or not; naming a
removed module covers every name it exported. Re-exports: an export item `module M` is
expanded to M's own export list when M is a module of the same package, recursively, and
is otherwise one opaque item named `module M`. A name re-exported individually is compared
by name only. Constructor wildcards: `T (..)` narrowed to `T` or `T (A, B)` counts as a
change to `T`; under an unchanged `T (..)` the script reads the `data` or `newtype`
declaration of `T` when it is in the same module and treats a removed constructor or field
as a removed name; when `T` is defined elsewhere it prints the item under "wildcards not
expanded" and does not fail. A module without an explicit export list is refused unless
named in a short allowlist in the script with a reason.

The same script enforces the heading rule on the root `CHANGELOG.md` and the eight package
changelogs: inside Unreleased every `###` heading is one of Breaking Changes, New
Features, Bug Fixes, Other Changes, and no entry precedes the first heading. It also
requires every section older than Unreleased to be byte-identical to the same section at
the tag, which catches an entry added under a published version. Unit tests go in
`scripts/tests/test_changelog_exports.py`, using small temporary git repositories: a
removed module, a removed name, a narrowed wildcard, a removed constructor, a same-package
`module` re-export, a changed signature, a stray bullet, an edited published section, and
a passing case, a candidate whose entries sit in the version section, and a released tree
whose tag equals the cabal version. Plan 363 uses this recipe as the acceptance of its
reconciliation.

### M6. Rerun policy and commit binding

In `scripts/release_workflow.py`: when `gate` starts and the newest manifest whose
`inputs.source` equals the current `source_identity()` is rejected, require a file
`<rejected-run-id>-attribution.json` beside it, or stop before any stage with a message
naming the file to write. Compare `inputs.source` and not `identity`: `identity` also
digests the PostgreSQL start time and the shell environment, so it changes on a reboot
while the candidate does not. A manifest is rejected when it has `accepted: false`, or has
no `accepted` key and at least one stage with a non-zero status; a manifest with no
`accepted` key and no failed stage is an interrupted run and needs no attribution, which
is what `20261115T163643Z-2dadcb44` is. The record
names the rejected manifest and its SHA-256 and, for each failed stage, the guard or
"correctness", a classification (`environmental`, `harness-defect`, `flaky-test`), a
one-sentence statement, and at least one evidence path that exists under the evidence
directory. A stage whose guard result was `regression` (both confirmations over the
ceiling) may be classified `environmental` only if the evidence includes a same-source
control: the guard run with candidate and reference built from the same commit. A changed
candidate has a new `inputs.source` and needs no attribution; that is a fix, not a rerun.
The rule adds a refusal and removes none: receipts are reused exactly as before, a later
failed or interrupted receipt still voids an older pass in `check_manifest`, and no
ceiling, confirmation count or baseline is read or written by this code. The new
manifest records `supersedes`: each rejected manifest and attribution with checksums.
`check_manifest` verifies those checksums, and additionally requires `manifest["commit"]`
to be an ancestor of `HEAD` with `git diff --name-only <commit> HEAD` listing only paths
for which `excluded_source` is true; on failure it prints the commit and the first changed
paths. Make its stage-count message compute the number from `GUARDS` instead of spelling
"seven". Add cases to
`scripts/tests/test_release_workflow.py` for each refusal and for the accepted path.

Write the policy where the release skill reads it. In `agents/skills/release/SKILL.md`
step 4: correct "all six guards" to seven guards and eight stages (eight guards and nine
stages after M7); state the attribution rule; state that the tag goes on the `HEAD` at
which `release-ready` printed `RELEASE_READY`; state that a waiver in the shape of
`keiro/bench/results/release-gates/0.24.0.0-publication/performance-review.json` is an
owner decision recorded in the release status file and never an agent's choice. Make the
same corrections in `keiro/bench/results/release-gates/README.md` and replace the last
sentence of the fourth paragraph of `keiro/bench/REGRESSION.md` with the two-level
statement: two confirmations inside a run, an attribution before a rerun. Amend ADR-58's
Decision with the rule and add its line to `docs/adr/log.md`.

### M7. A guard for claims against retained rows

Add a benchmark group `retained-sent` to `keiro/bench/Main.hs` with two cases,
`hot-key` and `multi-key`, both with a zero-latency broker model. Setup, outside timing and
once per case: migrate a private fixture, insert 200,000 rows and mark them `sent` with
`published_at` set, spread over 200 message keys, then `ANALYZE keiro.keiro_outbox`. Timed
action: enqueue 500 pending events with fresh identifiers (the existing scenarios reuse
identifiers because they truncate) and drain them with `drainOutbox`. Nothing is truncated
or deleted inside the action, so each invocation adds 500 sent rows; bound the growth at
100,000 rows, check the row count and a zero backlog after measuring, and fail the case if
the bound is exceeded. Before fixing these numbers, measure two things at the intended
population and write them in the README. First, the wall time of one process's fixture
setup (migrate, insert, `ANALYZE`): four confirmation processes must fit in
`CONFIRM_SECONDS` (240) with their measurements, so if setup exceeds 30 seconds, lower the
population until it does not and record the population chosen. Second, the time of one
timed invocation and the number of invocations tasty-bench makes at `--stdev 5 --timeout
10s`, warm-up included: the growth bound must be at least twice the largest count
observed in five runs, so that the bound catches a harness fault and never ordinary
sampling. The name must not contain another family's name, because
`-p outbox` matches by substring; confirm with `--list-tests` that `-p retained-sent`
selects exactly the two cases.

Register the family in a second commit, because the pin is the hash of the first: commit
the workload, then add `"retained-sent"` to `REFERENCE_SOURCES` in
`scripts/bench_guard.py` pinned to that commit's full hash, to `GUARDS` in
`scripts/release_workflow.py`, and to the case list in `scripts/bench-regression.sh`.
Record `keiro/bench/baseline-retained-sent.csv` as ADR-58 prescribes: five serial runs on
a quiet machine with the options the guard uses, the median of the five means and of the
five spreads, raw CSVs and a README under `keiro/bench/results/retained-sent-v1/` stating
machine, compiler, PostgreSQL settings, the population and growth bounds, and the source
revision; then run the guard at the recording revision to show it reproduces its own
baseline. In the same README record one attributed comparison that the pinned reference
cannot give: apply the workload as a patch to a scratch worktree of tag `keiro-0.27.0.0`
(before `enqueue_seq`) and report the ratio of the 0.28 candidate to it for both cases.
That number is evidence for the outbox change, not a gate. Update `REGRESSION.md`, the
`Justfile` comment above `bench-regression`, and ADR-58's family list.

### M8. The gate at the commit to be tagged

Start only when plans 357, 358, 361, 362 and 363 are Complete in the MasterPlan registry,
and only after steps 1 to 3 of `agents/skills/release/SKILL.md` and `just release-prepare`
have been carried out and committed by whoever is cutting the release, with the owner's
version confirmation that skill requires. Step 3 moves every Unreleased changelog entry
under a version heading; a gate run before it is evidence for a different source digest
than the one tagged. This milestone is that skill's step 4. If the owner keeps the release
cut wholly separate, run this milestone anyway as a rehearsal, say so in Outcomes, and
leave the MasterPlan's Phase 1 box to be checked with the manifest of the release cut's
own gate.

Add `changelog-exports` to the dependency list of `release-static` and confirm it passes.
If plan 363 produced a script that extracts and checks documentation examples
(`scripts/check-doc-keiro-examples.py`), wire it into a new `doc-keiro-examples` recipe
listed in `_verify` after `haskell-verify`, and add its unit test to a `unittest discover`
line that a gate runs. Do not add it to `user-documentation-validate`: that recipe is a
dependency of `release-static`, which runs before anything is compiled, and the script
needs a built `keiro-dsl` (the parent MasterPlan's Integration Points record this
constraint). If plan 363 did not produce the script, record that in Outcomes and change
nothing. In `docs/maintenance/pre-1.0-compatibility-retirement.json` set
`candidateRevision` to the full hash of the current `HEAD` and add
`releases.removal.gateEvidence` with the fixed path
`keiro/bench/results/release-gates/0.28.0.0-candidate/accepted-gate.json`; commit. This
commit is the candidate. The manifest file is an input to the gate, so it cannot be edited
afterwards, which is why the pointer has a fixed path inside the evidence directory, which
the gate's source identity excludes. Remove the stale files in `0.28.0.0-candidate/` in
the same commit. Then, on a quiet machine with no compiler, test or other benchmark
running, run the two commands in Concrete Steps. Write `accepted-gate.json` with the
manifest path, its SHA-256 and its `commit`, and commit it with the manifest and every
receipt and log it references. The tag goes on that evidence commit. `just release-ready`
is not part of this milestone: it needs the archives and the staged consumer of the
release skill's step 5, and it accepts the manifest only within 24 hours of the gate and
with the same PostgreSQL server still running, so do not restart the database or re-enter
a changed shell between the gate and that step.

The paired comparison. After the gate has passed and before the evidence commit, on the
same quiet machine, compare the candidate with the commit this initiative started from,
`7d410f36` (the last commit before any child plan of the MasterPlan changed code; confirm
with `git log --oneline 7d410f36..HEAD -- keiro keiro-core keiro-pgmq keiro-ops
keiro-ops-http keiro-migrations` that the first code change comes after it). The release
gate cannot do this: its reference revisions are fixed in `scripts/bench_guard.py` and its
ceiling is 1.25. Save the driver in Concrete Steps as
`keiro/bench/results/release-gates/0.28.0.0-candidate/initiative-pair/run.sh` and run it
under the workspace lock. It builds `keiro-bench` from a `git archive` of the base in
`dist-newstyle/initiative-base`, exactly as `reference_binary` builds a reference, and
runs the two executables with the guard's options for seven groups: the six CSV families
and `durable-tracing`, the only group that times timer draining and snapshot resume. Each
group is run as two adjacent pairs in opposite orders (candidate, base, base, candidate).

First check that the comparison is like for like: `git diff --stat 7d410f36 HEAD --
keiro/bench keiro-test-support/src` must show no change to the timed action or fixture of
an existing case. `retained-sent` is new and has no base; a changed existing case is
excluded from the verdict, named in the README with the reason, and counted as "not
measured" in the table below.

The verdict, per case, from the mean ratio candidate over base in each pair. Passed: both
ratios are at most 1.10. Regression: both ratios exceed 1.10 and both lower bounds,
(candidate mean minus its spread) over (base mean plus its spread), exceed 1.10.
Inconclusive: anything else, including a case missing from any of the four CSVs because a
run timed out. The spread is the CSV's `2*Stdev` column, as the guard uses it. An
inconclusive group may be measured once more, all four runs, keeping the first attempt's
files in `attempt-1/`; there is no third attempt. A regression stops the milestone: find
the commit with `git bisect` over the child plans' commits using the same two-pair
measurement of the one case, and fix it in the plan that owns the path, which makes a new
candidate and a new gate. A regression may stand only if the owning plan's Decision Log
already records the cost as intended (for example an added predicate in a finalize
statement) and the owner accepts the measured ratio in writing in the README. A case
still inconclusive after the second attempt is reported to the owner with both attempts'
ratios and is not called a pass. Also list, without a verdict, every case whose ratio is
above 1.05 in both pairs, so a real but small cost is visible.

Write `initiative-pair/README.md` (machine, compiler, PostgreSQL version and durable
settings, both commit hashes, both executable hashes, the load averages `run.sh`
recorded, the per-case table of four means and two ratios, the verdicts) and
`initiative-pair/verdict.json`, and commit them with the CSVs and logs in the evidence
commit. The directory is under the evidence path, so it does not change the gate's source
digest.

The coverage table. Fill in the table below in Outcomes & Retrospective and copy it into
the README. The first two columns are what the second review round read from the tree;
correct them from `git diff --stat 7d410f36 HEAD` if a child plan changed something else,
and add a row for every run-time path any Phase 1 plan changed that is not listed. A row
with no harness must say "not measured by any harness" in so many words and quote the
substitute evidence the owning plan recorded (a statement count, an `EXPLAIN` plan, an
argument that the path is not per-event); if the owning plan recorded none, say "none
recorded" and tell the owner. Do not write "no regression" against such a row.

| Path changed | Owning plan | Harness that times it | Result |
|---|---|---|---|
| Outbox claim, publish, sent finalize (`markOutboxSentBatchTx`) | 362 M4 | `outbox` guard (3 cases, empty table); `retained-sent` guard (2 cases, 200,000 sent rows); paired comparison `outbox` | to fill in |
| Outbox rejected, failed and skipped finalize statements | 362 M4 | none: the bench publisher always succeeds | not measured by any harness; substitute: to fill in |
| `outbox list` and `inbox list` paging SQL | 362 M3 | none | not measured by any harness; substitute: to fill in |
| HTTP `Host` check on every request; `/health` and `/ready` | 362 M1, M2 | none in a gate; `inspection-interference` is manual and unrun | not measured by any harness; substitute: to fill in |
| Workflow step, await, patch, replay | 361 (states it changes none) | `workflow` guard (4 cases); paired comparison `workflow` | to fill in |
| Timer worker claim and fire | 361 M2 | paired comparison `durable-tracing` (`timer-100`); no guard | to fill in |
| Workflow resume from snapshot | 361 M1 | paired comparison `durable-tracing` (`resume-snapshot-1`, `-1000`); no guard | to fill in |
| Resume worker candidate scan, collection, identity classifier | 361 M1 | none | not measured by any harness; substitute: to fill in |
| `keiro-dsl` parse, check, scaffold (build time, not run time) | 357, 358 | none: the three programs under `keiro-dsl/bench/` have had no cabal stanza since `ab495156` | not measured by any harness; substitute: to fill in |
| Inbox, command, projection, read-model paths | none expected | their guards; paired comparison | to fill in |


## Concrete Steps

All commands run from the repository root through the Nix development shell. Commits follow
Conventional Commits and each carries these trailers:

```text
MasterPlan: docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md
ExecPlan: docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md
Intention: intention_01m9enj4v5e5z8ek8vm51j02wy
```

M1:

```bash
git show 1b06789d^:keiro-migrations/test/Main.hs > "$TMPDIR/codd-tests-before.hs"
nix develop -c cabal test keiro-migrations-test --test-show-details=direct
```

Expect the three restored groups in the output, each case ending in a pass mark, and
`0 failures`.

M2 to M5, the fast checks:

```bash
nix develop -c just compatibility-retirement-policy
nix develop -c just corpus-document-policy
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_c*.py'
nix develop -c just changelog-exports
```

Before the manifest repair the first command prints 21 lines of the form `replacement
assertion is not a named test: <key> (<anchor>)`; afterwards it prints `ok: compatibility
retirement removal gate`. Until plan 363 finishes, the last command exits 1 and its output
includes at least:

```text
keiro: removed module not under Breaking Changes: Keiro.Workflow.Awakeable.Compatibility
keiro-test-support: removed module not under Breaking Changes: Keiro.Test.ReplayCompatibility
keiro-migrations: entry before the first heading in [Unreleased]
```

M3 and M4, the compiled checks:

```bash
nix develop -c just dsl-falsification-proofs
nix develop -c cabal test keiro-dsl:keiro-dsl-conformance-aggregates-language6 --test-show-details=direct
nix develop -c cabal test keiro-dsl:keiro-dsl-test --test-show-details=direct
nix develop -c just conformance-corpus-policy generated-name-policy
```

M6:

```bash
nix develop -c python3 -m unittest discover -s scripts/tests -p 'test_release*.py'
```

M7, on a quiet machine:

```bash
nix develop -c just bench-regression retained-sent
```

Expect `GUARD(retained-sent)=0` and `BENCH_REGRESSION=PASSED`.

M8, on a quiet machine, nothing else building or testing:

```bash
git status --short            # must print nothing
nix develop -c just verify
nix develop -c just release-gate --fresh
```

The last line of the gate is `RELEASE_GATE=PASSED manifest=keiro/bench/results/release-gates/<run>-manifest.json`.
If it is `FAILED`, do not run it again: read the failed stage's log, write the attribution
record M6 defines or fix the cause, and only then rerun.

M8, the paired comparison, after the gate, same machine, still quiet. Save this as
`keiro/bench/results/release-gates/0.28.0.0-candidate/initiative-pair/run.sh`:

```bash
#!/usr/bin/env bash
# Two adjacent opposite-order pairs per group: candidate, base, base, candidate.
set -uo pipefail
base=7d410f36
root=$PWD
out=$root/keiro/bench/results/release-gates/0.28.0.0-candidate/initiative-pair
scratch=$root/dist-newstyle/initiative-base
rm -rf "$scratch" && mkdir -p "$scratch" "$out"
git archive "$base" | tar -x -C "$scratch" || exit 1
(cd "$scratch" && cabal build keiro:bench:keiro-bench) > "$out/base-build.log" 2>&1 || exit 1
cabal build keiro:bench:keiro-bench > "$out/candidate-build.log" 2>&1 || exit 1
base_bin=$(cd "$scratch" && cabal list-bin keiro:bench:keiro-bench)
cand_bin=$(cabal list-bin keiro:bench:keiro-bench)
{ git rev-parse "$base" HEAD; shasum -a 256 "$base_bin" "$cand_bin"; } > "$out/identity.txt"
measure() { # role group pair
  local bin=$cand_bin dir=$root/keiro p95=0
  if [ "$1" = base ]; then bin=$base_bin; dir=$scratch/keiro; fi
  if [ "$2" = projection ]; then p95=1; fi   # as scripts/bench-regression.sh sets it
  (cd "$dir" && if [ "$p95" = 1 ]; then export KEIRO_READ_MODEL_P95=1; fi
   "$bin" -p "$2" -j1 --time-mode wall --hide-progress --stdev 5 --timeout 10s \
     --csv "$out/$2-$3-$1.csv" +RTS -N2 -RTS) > "$out/$2-$3-$1.log" 2>&1
  echo "$2 $3 $1 exit=$? load=$(uptime | sed 's/.*averages*: //')" >> "$out/runs.txt"
}
for group in "${@:-outbox workflow durable-tracing inbox command projection read-model}"; do
  for g in $group; do
    measure candidate "$g" 1; measure base "$g" 1
    measure base "$g" 2; measure candidate "$g" 2
  done
done
```

Run it, then compute the verdict:

```bash
chmod +x keiro/bench/results/release-gates/0.28.0.0-candidate/initiative-pair/run.sh
nix develop -c python3 scripts/release_workflow.py locked -- \
  keiro/bench/results/release-gates/0.28.0.0-candidate/initiative-pair/run.sh
nix develop -c python3 - <<'PY'
import json, sys
sys.path.insert(0, "scripts")
import bench_guard as g                      # only its CSV reader; nothing is modified
out = g.ROOT / "keiro/bench/results/release-gates/0.28.0.0-candidate/initiative-pair"
CEILING, verdict = 1.10, {}
for group in ("outbox", "workflow", "durable-tracing", "inbox", "command", "projection", "read-model"):
    runs = {}
    for pair in "12":
        for role in ("candidate", "base"):
            path = out / f"{group}-{pair}-{role}.csv"
            runs[pair, role] = g.estimates(path, allow_empty=True) if path.exists() else {}
    for name in sorted(set().union(*runs.values())):
        if any(name not in run for run in runs.values()):
            verdict[name] = {"status": "inconclusive", "reason": "missing from a run"}
            continue
        ratios, lowers = [], []
        for pair in "12":
            c, b = runs[pair, "candidate"][name], runs[pair, "base"][name]
            ratios.append(c.mean / b.mean)
            lowers.append(max(0, c.mean - c.spread) / (b.mean + b.spread))
        status = ("passed" if max(ratios) <= CEILING
                  else "regression" if min(ratios) > CEILING and min(lowers) > CEILING
                  else "inconclusive")
        verdict[name] = {"status": status, "ratios": ratios, "lower_bounds": lowers,
                         "above_1.05_in_both": min(ratios) > 1.05}
(out / "verdict.json").write_text(json.dumps(verdict, indent=2, sort_keys=True) + "\n")
for state in ("regression", "inconclusive", "passed"):
    print(state, sum(v["status"] == state for v in verdict.values()))
PY
```

Expect `regression 0` and `inconclusive 0`. The required names are the rows of the six
`keiro/bench/baseline-<family>.csv` files (82 cases) and the six `durable-tracing` cases;
check that each has an entry in `verdict.json`, because a group that failed to start
writes no CSV and would otherwise contribute nothing. To repeat one inconclusive group,
move its twelve files into `attempt-1/` and run `run.sh <group>` under the lock again.


## Validation and Acceptance

M1 is accepted when `keiro-migrations-test` reports the ten restored cases passing, and
when temporarily changing `CoddPreflightBlocked` to `CoddPreflightClear` in
`preflightFreshLedgerOverCodd` makes "blocks a current codd ledger before native history
exists" fail (revert afterwards). M2 is accepted when the retirement recipe passes, the
four new unit cases pass, and replacing one repaired anchor with `harnessAssertions` makes
the recipe fail naming that mapping. M3 is accepted when `dsl-falsification-proofs` exits
0 with the tree clean, `ls keiro-dsl/test/*.sh` shows 23 scripts each named in `Justfile`,
and `corpus-document-policy` passes and fails when a listed path is misspelled. M4 is
accepted when the aggregates suite prints the three "codec comparison:" lines as `PASS`,
when editing one character of the committed comparison module fails the hspec byte
comparison, and when the three new hspec cases pass. M5 is accepted when its unit tests
pass and the recipe prints the three lines shown above on today's tree. M6 is accepted
when its unit tests pass, including: a second `gate` after a rejected manifest stops with
the attribution file name before running a stage; with the record present it runs and the
accepted manifest lists the rejected one under `supersedes`; `ready` refuses a manifest
whose commit differs from `HEAD` in a tracked source file and accepts one that differs
only in evidence. M7 is accepted when the guard passes at the recording revision and a
deliberate slowdown (a `pg_sleep(0.002)` per claimed batch, applied and reverted) ends in
`GUARD(retained-sent)=1`. M8 is accepted when the committed manifest has `accepted: true`
and eight guard stages plus correctness; `git diff --name-only <manifest commit> HEAD` at
the evidence commit lists only paths under `keiro/bench/results/release-gates/` and
Markdown plan documents; `initiative-pair/verdict.json` has an entry for every required
case with no `regression`, and no `inconclusive` that the owner has not accepted in the
README; the coverage table in Outcomes has a result or the words "not measured by any
harness" in every row; and the MasterPlan's Phase 1 gate box is checked with the manifest
path and the comparison's README path. `RELEASE_READY` is checked by the release cut at
its step 5, not here.

Guarantees this plan must not weaken, and the evidence for each. Generated bytes for
existing sources: the plan changes no emitter; the only new generated file is the
comparison module, which the scaffold ledger does not list.
`nix develop -c just conformance-corpus-policy` and `generated-name-policy` must pass
unchanged, and `git diff --stat` after M4 must show no modified file under
`keiro-dsl/test/conformance*/**/Generated/` other than the added one. Replay and identity
vectors: no library source under `keiro/src`, `keiro-core/src` or `keiro-dsl/src` changes,
so `CurrentEventReplaySpec`, `WorkflowContinuationSpec` and the fold fingerprints in
`keiro-dsl:tests` pass as before; `just verify` in M8 is the evidence. Capability gating,
solver exactness and snapshot admission are untouched. Migration safety: M1 adds tests
only; the migration files and `migrations.native.lock` do not change, and "matches the
manifest, directory membership, and every payload byte" continues to pass. Performance of
this plan's own changes: no per-event, per-step or per-request path changes; the only
library-adjacent code it adds is a benchmark group. What it adds to gate time is the
fifteen falsification proofs and M4's two modules in `_verify`, two read-only scripts in
`release-static`, and one guard family in the gate; M3, M5 and M7 bound or record each.
Performance of the initiative: the release gate at M8 shows that no guarded case is more
than 1.25 times its pinned reference, which is ADR-58's rule and not a statement about
this initiative; the paired comparison at M8 is the evidence that the candidate is not
slower than `7d410f36` where a harness exists, and the coverage table says where none
does. Neither replaces the other. The existing `outbox` guard in
`scripts/bench-regression.sh` measures enqueue, claim and publish from an empty table and
keeps its three cases and baseline untouched; `retained-sent` is added beside it and is
the only guard that measures a claim against retained rows. No guard measures timer
claim, awakeable signal or child completion, and this plan does not add one; the paired
comparison reads the unguarded `durable-tracing` group for timer firing and snapshot
resume, once, without giving it a baseline. The 1.25 ceiling, the producer guard's 1.10
ceiling, the two-confirmation rule, the 24-hour reuse rule, `REFERENCE_SOURCES` for the
six existing families and every existing baseline CSV stay as they are. M6 adds a
refusal (no rerun of a rejected source without an attribution) and a check (the
manifest's commit against `HEAD`) and relaxes nothing: an attribution permits a rerun, it
never turns a rejected manifest into an accepted one.


## Idempotence and Recovery

Every check script is read-only and can be rerun. The falsification proofs edit tracked
files and restore them on exit; if one is interrupted, `git checkout -- keiro-dsl/test`
restores the tree, and the recipe's clean-tree assertion will say which script left a
change. They and the benchmark guards take the workspace lock, so run nothing else that
uses `dist-newstyle` beside them. The baseline recording in M7 writes new files only; if a
sample is disturbed, discard all five and record again, keeping the discarded samples in
the README as rejected. The gate is resumable by design: receipts under 24 hours old for
the same inputs are reused, and after M6 a rerun following a failure needs the attribution
record. If any tracked source file changes after M8's gate, the manifest is void: repeat
M8 from the `candidateRevision` step, the paired comparison included, since its candidate
executable is then a different one. `run.sh` deletes and rebuilds
`dist-newstyle/initiative-base` each time and overwrites its CSVs, so move an attempt's
files aside before repeating it. If the owner chooses to remove the Codd import
instead of testing it, revert M1's commit and follow the alternative in the Decision Log.


## Interfaces and Dependencies

Added on 2026-12-09 when the parent MasterPlan gained a ninth child plan,
`docs/plans/365-prevent-two-workflow-identities-from-sharing-one-journal-stream.md`, which stops two accepted workflow identities from sharing one journal stream
(migration `0035`, a `stream_share` column, a `WorkflowStreamShared` start refusal, one new
preflight category). This plan's final milestone (M8) also waits on that plan being Complete, in addition to the child plans named elsewhere in this document: its changelog entries, its edge section and its performance evidence are inputs to M8 exactly as those of plans 357, 358, 361 and 362 are.

No library API changes. New command-line interfaces, all Python 3 standard library only:
`scripts/check-changelog-exports.py [--since TAG]`, exit 0 or 1 with one line per finding
prefixed by the package name; `scripts/check-corpus-document.py`, exit 0 or 1. New
recipes: `changelog-exports`, `corpus-document-policy`, `dsl-falsification-proofs`. New
evidence file shapes, both JSON under `keiro/bench/results/release-gates/`:

```json
{
  "schema": 1,
  "manifest": "keiro/bench/results/release-gates/<run>-manifest.json",
  "manifest_sha256": "<hex>",
  "stages": {
    "inbox": {
      "classification": "environmental",
      "statement": "<one sentence>",
      "evidence": ["keiro/bench/results/release-gates/<path>"]
    }
  }
}
```

for `<run>-attribution.json`, and `{"manifest": …, "manifest_sha256": …, "commit": …}` for
`0.28.0.0-candidate/accepted-gate.json`. The gate manifest gains an optional `supersedes`
list; manifests without it remain valid, so the 23 retained manifests are not rewritten.
M8 also writes `0.28.0.0-candidate/initiative-pair/`: `run.sh`, `identity.txt`,
`runs.txt`, two build logs, one CSV and one log per group, pair and role, `verdict.json`
(case name to `status`, `ratios`, `lower_bounds`, `above_1.05_in_both`) and `README.md`.
Nothing reads these files mechanically; they are evidence for the MasterPlan's statement
that the initiative caused no measured slowdown.

This plan adds changelog entries under `### Other Changes` in the Unreleased sections of
`CHANGELOG.md` (the rerun rule, the eighth guard, the changelog check),
`keiro-migrations/CHANGELOG.md` (Codd import and preflight tests restored),
`keiro/CHANGELOG.md` (the `retained-sent` benchmark) and `keiro-dsl/CHANGELOG.md` (the
compiled comparison check and the deleted scripts). It does not edit existing entries;
plan 363 reconciles the earlier `keiro-migrations` bullet that says the tests were
removed. User pages changed: `docs/user/migrations.md`,
`docs/user/mapped-consumer-adoption.md`, with entries in `docs/user/log.md` as the
`user-documentation-validate` recipe requires; also `keiro-migrations/README.md`,
`docs/corpus/keiro-dsl-corpus.md`, `keiro/bench/REGRESSION.md`,
`keiro/bench/results/release-gates/README.md`, `agents/skills/release/SKILL.md` and ADR-58.

Dependencies on other plans, by path. M1 to M7 need nothing. M8 requires
`docs/plans/357-validate-every-reference-and-safety-rule-in-reaction-processes.md`,
`docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md`,
`docs/plans/361-make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade.md`,
`docs/plans/362-close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock.md`
and
`docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md`
to be Complete. Plan 363 depends softly on M5 of this plan for its acceptance command.
Plan 362 fixes the racy `keiro-ops-http` test (F36); until it does, a correctness failure
from that test is a `flaky-test` attribution under M6, not a reason to rerun silently.
Plan 359 may delete `RmStrongInlineOnly` and the `consistency` parser branch; if it lands
first, drop M4's parser case. Plans 357 and 358 add negative fixtures to
`keiro-dsl/test/fixtures`; `scripts/check-corpus-document.py` checks only that listed
paths exist and that suites and scripts are listed, so new fixtures do not break it.
