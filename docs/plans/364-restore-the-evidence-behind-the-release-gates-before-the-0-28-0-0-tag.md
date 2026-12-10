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
a quiet machine at the commit to be tagged, with the accepted manifest committed.


## Progress

- [ ] M1. The Codd preflight, history import and poisoned-ledger recovery cases run in
  `keiro-migrations-test` and pass.
- [ ] M2. The retirement check accepts only named tests in run components; the manifest's
  21 failing mappings are repaired; the conformance baseline no longer lists Languages 4
  and 5 or the word "candidate".
- [ ] M3. Fifteen unrun shell proofs run under `just verify`, two are deleted as
  superseded, and `docs/corpus/keiro-dsl-corpus.md` is checked mechanically.
- [ ] M4. `scaffold --codec-comparison` output is compiled and run by a suite, and
  `RmProjectionWithoutNode` and `ProcessInputChanged` each have a test.
- [ ] M5. `just changelog-exports` exists with unit tests and reports today's known gaps.
- [ ] M6. The rerun and commit-binding policy is enforced by `scripts/release_workflow.py`
  and written into the release skill, `REGRESSION.md`, the evidence README and ADR-58.
- [ ] M7. The `retained-sent` guard exists, its baseline is recorded from five samples, and
  it is the eighth guard of the release gate.
- [ ] M8. After plans 357, 358, 361, 362 and 363 are Complete: `changelog-exports` is wired
  into `release-static`, and one `just verify` and one `just release-gate` pass at the
  commit to be tagged with the manifest committed.


## Surprises & Discoveries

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
  extracts documentation examples is not known. M8 handles both cases.


## Decision Log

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


## Outcomes & Retrospective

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
empty; make the recipe assert that after each one. Record the added wall time in Outcomes.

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
page until it passes.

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
TAG` (default: the highest `keiro-X.Y.Z.W` tag below the current cabal version, computed as
`blueprint_preflight` does), it reads each package's cabal file and exposed modules at the
tag with `git show` and at the working tree, with no build.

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
a passing case. Plan 363 uses this recipe as the acceptance of its reconciliation.

### M6. Rerun policy and commit binding

In `scripts/release_workflow.py`: when `gate` starts and the newest manifest with the same
`identity` has `accepted: false`, require a file `<rejected-run-id>-attribution.json`
beside it, or stop before any stage with a message naming the file to write. The record
names the rejected manifest and its SHA-256 and, for each failed stage, the guard or
"correctness", a classification (`environmental`, `harness-defect`, `flaky-test`), a
one-sentence statement, and at least one evidence path that exists under the evidence
directory. A stage whose guard result was `regression` (both confirmations over the
ceiling) may be classified `environmental` only if the evidence includes a same-source
control: the guard run with candidate and reference built from the same commit. A changed
candidate has a new identity and needs no attribution; that is a fix, not a rerun. The new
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
the bound is exceeded. The name must not contain another family's name, because
`-p outbox` matches by substring; confirm with `--list-tests` that `-p retained-sent`
selects exactly the two cases.

Register the family: add `"retained-sent"` to `REFERENCE_SOURCES` in
`scripts/bench_guard.py` pinned to the commit that adds the workload, to `GUARDS` in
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

Start only when plans 357, 358, 361, 362 and 363 are Complete in the MasterPlan registry.
Add `changelog-exports` to the dependency list of `release-static` and confirm it passes.
If plan 363 produced a script that extracts and checks documentation examples, add it to
the `user-documentation-validate` recipe; if it did not, record that in Outcomes and
change nothing. In `docs/maintenance/pre-1.0-compatibility-retirement.json` set
`candidateRevision` to the full hash of the current `HEAD` and add
`releases.removal.gateEvidence` with the fixed path
`keiro/bench/results/release-gates/0.28.0.0-candidate/accepted-gate.json`; commit. This
commit is the candidate. The manifest file is an input to the gate, so it cannot be edited
afterwards, which is why the pointer has a fixed path inside the evidence directory, which
the gate's source identity excludes. Remove the stale files in `0.28.0.0-candidate/` in
the same commit. Then, on a quiet machine with no compiler, test or other benchmark
running, run the two commands in Concrete Steps. Write `accepted-gate.json` with the
manifest path, its SHA-256 and its `commit`, and commit it with the manifest and every
receipt and log it references. The tag goes on that evidence commit.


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
and eight guard stages plus correctness, `nix develop -c just release-ready <manifest>`
prints `RELEASE_READY` at the evidence commit, and the MasterPlan's Phase 1 gate box is
checked with the manifest path.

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
manifest, directory membership, and every payload byte" continues to pass. Performance: no
per-event, per-step or per-request path changes. The existing `outbox` guard in
`scripts/bench-regression.sh` measures enqueue, claim and publish from an empty table and
keeps its three cases and baseline untouched; `retained-sent` is added beside it and is
the only guard that measures a claim against retained rows. No guard measures timer
claim, awakeable signal or child completion, and this plan does not add one. The 1.25
ceiling, the producer guard's 1.10 ceiling and every existing baseline CSV stay as they
are.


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
M8 from the `candidateRevision` step. If the owner chooses to remove the Codd import
instead of testing it, revert M1's commit and follow the alternative in the Decision Log.


## Interfaces and Dependencies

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
