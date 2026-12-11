---
id: 358
slug: make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact
title: "Make the Language 6 parser order-independent and its pretty-printer and diagnostics exact"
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
      note: "Pre-implementation round: parser unmeasured, F4 incomplete in Harness.hs, F5 de-duplication unbounded"
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      mode: "update"
      note: "Added M0 parser benchmark baseline, shared clock rule, performance acceptance"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-11T00:04:20Z
      mode: "implement"
      note: "M0 benchmark restored and baseline recorded; M1 bug reports BUG-21 to BUG-23 filed"
---

# Make the Language 6 parser order-independent and its pretty-printer and diagnostics exact

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

`keiro-dsl` is the command-line tool that reads a `.keiro` specification, validates it
(`check`), prints it in canonical form (`pretty`) and generates Haskell modules from it
(`scaffold`). Language 6 is the only language it executes. Review REV-21
(`docs/reviews/keiro-0-22-to-0-28-candidate-review.md`) found eight places, numbered F2 to
F9 there, where the tool gives a wrong answer for a source that is valid, or a misleading
answer for one that is not.

After this plan an author can rely on the following, and can see each one by running the
tool:

1. Top-level declarations parse in any order. Today a `target`, `rebuild-group`,
   `external-read` or `fragment` block written after an aggregate, or after a query
   operation, is a parse error. Afterwards `keiro-dsl check` accepts it, and a test proves
   that every rotation and several hundred shuffles of a source containing one of every
   declaration kind parse to the same specification.
2. `keiro-dsl pretty` never changes whether a source is valid. Today it turns one invalid
   source into a valid one by inserting `silent no-action`.
3. Four diagnostics say what is actually wrong: a command field called `now` is not
   reported as sampling the clock, a repeated state or aggregate name is reported by name
   instead of as an internal source-index failure, and a signal aimed at an await declared
   in a fragment is told that, instead of "the workflow will wait forever".
4. Generated code for an aggregate that declares `domain-outcomes` and has only accepted
   transitions compiles under `-Wall -Werror`.
5. Every coded source refusal writes `--report-out`, a byte-order mark and a leading-zero
   version are handled deliberately, and `keiro-dsl new readmodel` and `keiro-dsl new
   fragment` print starters.
6. `scaffold --topology-out` cannot overwrite the `--comparison-out` module, cannot leave
   a temporary file behind, and a service adding its first read-model query contract is
   no longer told its previous ledger is unusable.

The shortest demonstration, from the repository root after the work is done:

```bash
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-show-details=direct \
  --test-options='--match "declaration order"'
```

prints passing examples named "parses every ordered pair of declaration kinds" and "parses
every rotation and shuffle to the same specification".


## Progress

- [x] M0. The parser benchmark builds again against Language 6 sources and a baseline CSV
  is recorded at the commit before any behaviour change. (2026-12-10: stanza restored in
  `bb166046`; baseline recorded at that commit, 32 rows, `surface-source` 256/128 = 1.94;
  `keiro-dsl/bench/results/plan-358/`.)
- [x] M1. Bug reports for F2, F3 and F7 are filed as `confirmed` with evidence files, and
  `nix develop -c just bug-reports-validate` passes. (2026-12-10: BUG-21, BUG-22 and
  BUG-23 in `b6d85309`, reproduced with the binary built at `f84460d6`.)
- [x] M2. (F2) Declarations parse in any order: the pair, rotation and shuffle examples
  pass, and `language`, `fragment` and `extension` are still usable as identifiers. (2026-12-10, `2eac0d07`.)
- [x] M3. (F3) `pretty` prints `silent no-action` only when the source has it, and the
  round-trip example over every fixture under `keiro-dsl/test/fixtures` passes. (2026-12-10.)
- [x] M4. (F4, F5, F6) `ClockSampled`, duplicate names and fragment await signals are
  reported exactly; each has a negative fixture and an example. (2026-12-10.)
- [x] M5. (F7) An all-accepted `domain-outcomes` aggregate compiles in
  `keiro-dsl-conformance-initial-guarded-pair` under `-Wall -Werror`. (2026-12-10.)
- [x] M6. (F8) Every `SourceLanguageFailure` writes `--report-out`; byte-order mark,
  leading zero and unknown `--deny` names are pinned by examples; `new readmodel` and
  `new fragment` exist and their output compiles in the skeleton suite. (2026-12-11.)
- [x] M7. (F9) `--topology-out` refuses the `--comparison-out` path, no temporary file
  survives a failed run, and the first query contract is reported as an addition.
  (2026-12-11.)
- [x] M8. Changelogs, user documentation, the ADR and the three bug reports are updated,
  and `nix develop -c just verify` passes with no unexpected corpus change. The candidate
  benchmark run passes against the M0 baseline and both CSVs are committed. (2026-12-11.)


## Surprises & Discoveries

Found while drafting, by reading the code at commit `43edc0f6` and running the
`keiro-dsl` 0.28.0.0 binary built from it. Each differs from the wording of REV-21.

- F2 is wider and narrower than stated. Wider: the same failure happens after an
  aggregate that ends at its `states` line, because `pStateDecl` reads `target` and the
  block name as two more states; the transition fallback is not the only swallower. A
  later `language keiro-dsl 6` line after an aggregate or a query operation is a raw parse
  error instead of `DuplicateLanguagePreamble`. Narrower: `extension` is a workflow body
  item, never a top-level declaration, so it has no ordering defect; and `fragment` after
  a query operation already parses. Evidence, for a valid aggregate followed by a block:

  ```text
  t.keiro:19:8:
     |
  19 | rebuild-group things { }
     |        ^^
  unexpected "-g" expecting "--" or '_'
  ```

- Reserving the words is ruled out by two checked-in fixtures that exist to pin the
  opposite: `keiro-dsl/test/fixtures/language-identifier-language6.keiro` declares a
  register and a command field named `language`, and
  `keiro-dsl/test/fixtures/workflow-fragments/contextual-identifiers.keiro` uses
  `fragment` as a type name and `extension` as a field and a step label.

- F5 is wider. Two aggregates, or two processes, with one name produce the same internal
  message as a repeated state, and `keiro-dsl/test/fixtures/duplicate-names.keiro` hits
  it. The validator already has `AggregateDuplicateState` and `DuplicateNodeName`; neither
  can be reached from the command line.

- F6's limitation is already documented and decided.
  `docs/user/keiro-dsl-workflows-and-operations.md` says "A DSL `signal` operation targets
  an await declared by the host workflow", and ADR-66 says the composing executable owns
  fragment await signals. What is wrong is the message.

- F8: `--deny` already refuses an unknown code name (`parseDenyCodes` in
  `keiro-dsl/app/Main.hs`). The codes it accepts but that can never fire are ones with no
  emitter, which `docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`
  deletes. `--report-out` is also missing for `InvalidLanguageVersion`,
  `MisplacedLanguagePreamble` and `DuplicateLanguagePreamble`. `keiro-dsl new workqueue`
  already prints `target`, `rebuild-group`, `projection-owner` and `readmodel` blocks, so
  only the kind names are missing for those.

- F9, fragment-only topology: the code agrees with ADR-62 ("An `extends` edge links two
  nodes in one document. A fragment always carries the host's stable name"), with
  `docs/user/keiro-dsl-service-topology.md` and with the golden document
  `keiro-dsl/test/fixtures/topology/workflow-fragment-only.topology.golden.json`. It is
  not a defect and this plan changes nothing there.

- F9, query-contract baseline: the ledger row `query-contract-baseline v1` is written
  only when the service has a query contract, and the committed corpus ledgers rely on its
  absence, so "always write the row" would change their bytes. The row was introduced in
  0.12.0.0 and Language 6 in 0.17.0.0; `parseRecord` accepts only a ledger whose
  `semantic-contract` row equals the current Language 6 contract. So every ledger this
  release can read was written by a generator that knew the row, and its absence means
  "no query contracts", never "too old to know".

- F9's first two items and the compile failure in F7 were read, not run; the generated
  text for F7 was reproduced.

Found while implementing.

- M0: the three fixture generators needed only their preambles changed. Every fixture
  passed the program's own preflight (parse, validate, scaffold) as Language 6 with no
  other edit, and the program compiled against the current API unchanged.
- M0: validation is super-linear in source size before any change of this plan. In the
  baseline, `source-check` grows 2.35, 2.80 and 3.13 times per doubling (0.48, 1.14,
  3.19, 9.98 ms for 32 to 256 transitions), while parsing grows 1.91 to 1.97 times. The
  2.5 doubling check in M0 and M8 applies to `surface-source` only, as written, so this
  is not a failure; it is a pre-existing cost that M8's per-row ceiling keeps from
  growing, and it is reported to the MasterPlan for an owner decision on a follow-up.
- M0: `workspace` rows take about 566 ms for 128 transitions whatever the member count,
  against 10 ms to parse the same text as one source, so `loadWorkspace` spends almost
  all its time outside parsing. Also pre-existing and out of scope here; M4's lowering
  change is measured by this group, whose noise (2 stdev up to 3.3% of the mean) is well
  inside the 10% ceiling.

- M2: before the guard exactly 23 ordered pairs of the 30 declaration blocks failed to
  parse, the set predicted under M2: each of the five aggregate endings followed by
  `target`, `rebuild-group`, `external-read` or `fragment`, and the query operation
  without `consistency` followed by the first three. Rotations of the original block
  order all parsed before the fix (no swallowable block follows an aggregate in that
  order); the shuffle example and the later-preamble example failed.
- M2 cost. Unpaired against the M0 baseline, `surface-source` read 5% to 14% slower
  (load average 4 now against about 7 when the baseline was recorded). A paired
  back-to-back run of the M0 build (worktree at `bb166046`) and the M2 build, candidate
  first, two rounds, gives median ratios 0.990, 1.005, 1.014, 0.998 and 1.014, 1.008,
  1.023, 1.000 for 32 to 256 transitions: the guard costs at most about 2%. The unpaired
  figure was the load difference, as Decision Log's paired-acceptance entry anticipated.
- M3: the round-trip example over every fixture fails with the old printer on exactly
  `process-reactions-silent-missing.keiro` (`[(True, ProcessSilentArmMissing)]` before,
  `[]` after `pretty`) and on no other file.

- M4, F4: the rule moved to one exported function, `transitionClockSamples` in
  `Validate.hs`, applied once per aggregate and then per transition, and
  `specIsClockFree` in `Harness.hs` now calls it; Harness's private `exprNames` copy is
  gone. A `cmd.now` naming no field of the command is still refused, by
  `AggregateExpressionRootUnknown`, so narrowing the clock rule opened no hole. The
  pre-M4 binary refuses `clock-named-fields.keiro` with two `ClockSampled` errors.
- M4, F5: with the first index entry kept per subject, `duplicate-names.keiro` reports
  `DuplicateNodeName` for `Thing`, a source with two processes of one name reports
  `DuplicateNodeName` and `RuntimeIdentityDuplicate`, and `duplicate-state.keiro`
  reports only `AggregateDuplicateState` and writes it to `--report-out`. The pre-M4
  binary prints `error [SemanticSourceIndexInvalid DuplicateSourceSubject]` for it.
- M4, F6: the extension-point sentence is appended to the existing message only when
  the host declares an extension point, so the message of every existing fixture and
  example is unchanged.

- M5, F7 had a second warning. Before the generator change the regenerated suite fails
  with `-Wunused-matches` on `registers` and `command`, as planned, and also with
  `-Wunused-imports` on `import Keiki.Core qualified as K`, which only a silent arm's
  reason evaluation uses. The import is now emitted only when the aggregate has a silent
  outcome. Both changes leave every existing corpus byte unchanged (no fixture had an
  all-accepted `domain-outcomes` aggregate). After the change the suite prints `PASS` for
  all five `AllAccepted` rows.
- M5 found an unrelated defect, filed separately: the enums of M1's source,
  `{ Never=never }` and `{ Nothing=nothing }`, do not compile once generated, because
  `Nothing` collides with Prelude in `Nominals.hs` and `Never` with
  `Keiro.EventStream.Never` in `EventStream.hs`; `check` accepts both. The fixture uses
  `Refused` and `NoChange` so that it tests F7 alone. BUG-23's reproduction source has the
  same names, so its transcript shows the classifier text, not a compile.

- M6: the workspace path already writes a report for a member refused for any
  source-language reason, as `WorkspaceMemberParseFailed`, so only the single-source
  path changed. `ProcessReactionsRequired` and `ReadModelGroupRequired` are contextual
  parser refusals and reach the same report.
- M6: `corpus-regen` reads only tracked scaffold ledgers, and `keiro-dsl-ledger.*.txt` is
  ignored repository-wide, so a new skeleton row is seeded by hand (`keiro-dsl new <kind> |
  keiro-dsl scaffold /dev/stdin --out <dir> --module-root <root>`) and its ledger staged
  with `git add -f` before `just corpus-regen` accepts the row. The fragment-only unit
  regenerates and compiles; the `skeleton fragment` row was kept.
- M6: the read-model starter's generated `ProjectionCatalogHoles.hs` exports the replay
  event type without its constructor, which fails `-Wunused-top-binds` under the
  suite's `-Werror`. The module is hand-owned and created once; the committed workqueue
  skeleton had already been edited to export `(..)`, and the read-model row gets the same
  one-word edit. The generator is unchanged, as M6 requires; a fresh service sees the
  warning until its author fills the hole.

- M6: the example "reports canonical workspace members and writes nothing before parse
  success" used `language keiro-dsl 999999` with a garbage body to prove that a parse
  failure writes no report. Under M6 that source is an `UnsupportedLanguageVersion`
  refusal and does write one, so the example now uses a valid preamble with a garbage
  body, a `BodyGrammarFailure`, which still writes none.
- M7: both defects reproduced with the binary built before M2: with `--topology-out` equal
  to `--comparison-out` the scaffold exited 0 and the topology document replaced the
  comparison module; with an undecodable comparison target the run left
  `topology.json.keiro-dsl-tmp` behind and the second run refused with "its temporary
  file … already exists". The new examples are in `keiro-dsl/test/Keiro/Dsl/TopologySpec.hs`
  and cover the single-source path; the workspace path makes the same two calls in the
  same order and has no fixture with a mapped structural type to compare.
- The wall time of the main suite before M2 was not recorded. M8 measures it instead in
  the M0 baseline worktree (which predates M2) back to back with the candidate.

Found in the pre-implementation review round of 2026-12-09, by reading the tree at commit
`7d410f36`. Nothing was built or run in that round.

- Nothing can measure the parser today. `keiro-dsl/bench/parser-scaling/Main.hs`,
  `keiro-dsl/bench/process-scaling/Main.hs` and `keiro-dsl/bench/structural-codec/Main.hs`
  are still checked in, but commit `ab495156` ("test(dsl): retire superseded generated
  predecessor suites") deleted their three `benchmark` stanzas
  (`keiro-dsl-parser-bench`, `process-scaling`, `keiro-dsl-codec-bench`) from
  `keiro-dsl/keiro-dsl.cabal`, so no Cabal target builds them:

  ```text
  $ grep -i -c bench keiro-dsl/keiro-dsl.cabal
  0
  ```

  That commit is not an ancestor of the tag `keiro-dsl-0.27.0.0`, so 0.27.0.0 shipped
  with the benchmarks and the 0.28.0.0 candidate does not. The parser program's fixtures
  also declare `language keiro-dsl 4` (line 211) and `language keiro-dsl 5` (lines 284 and
  393), which the current front end refuses, so restoring the stanza alone is not enough.
  `docs/user/keiro-dsl-reference.md` (section "Parser scaling") still tells the reader to
  run `cabal bench keiro-dsl:keiro-dsl-parser-bench`. No `just` recipe, script or release
  gate ever ran these programs; `scripts/bench-regression.sh` covers only `keiro-bench`.
  The earlier Performance paragraph of this plan ("nothing measures it and the unit
  suite's duration is the only observation") is replaced by M0 and the comparison in M8.

- F4 has a second copy of the rule. `specIsClockFree` in
  `keiro-dsl/src/Keiro/Dsl/Harness.hs` (lines 970 to 976) keeps its own `clockAtoms` list
  and its own `exprNames`, and when it answers false the generated harness gets the row
  `("clock-free: spec samples no wall clock", False)` (line 837), a row that fails when
  the harness runs. Narrowing only the validator would let `cmd.now` pass `check` and then
  generate a harness that fails. No committed corpus has that row, because every such
  source is refused by `check` today.

- F5: `surfaceSourceEntries` yields entries only for aggregate states, aggregate
  transitions and process reactions (`SurfaceField` and `SurfaceExpression` yield none),
  and `checkedIndex` compares expected and actual subjects as sets, so dropping a repeated
  entry cannot produce `MissingSourceSubject`. The entry list still grows with the source
  (one entry per state, transition and reaction), so a quadratic de-duplication (`nub`,
  `nubBy`, `elem` on a list) would add a super-linear term that the old code did not
  have. The benchmark fixtures are too small to show it (the largest has 256 transitions
  and 264 states), so this is enforced by construction in M4, not by the measurement.
  `SourceSubject` derives `Ord`.

- The classifier changed by F7 is called only for a selected silent edge
  (`classifySilent` in `keiro/src/Keiro/Command.hs`); an aggregate with no silent
  transition never calls it. The repair has no cost on the command path.

- The MasterPlan's Dependency Graph already says this plan "makes declaration keywords
  contextual"; the rewording asked for in the first Decision Log entry is done.

- `keiro-dsl/test/conformance-corpus-manifest.txt` has no row for any fragment unit
  (`keiro-dsl/test/conformance-workflow-fragment` is maintained outside it), so whether a
  `skeleton fragment` row can generate a compilable directory is not established. M6 says
  what to do in either case.


## Decision Log

- Decision: Fix F2 by making the three body parsers stop at a complete top-level
  declaration header, and add no word to `reservedWords`.
  Rationale: reserving `target`, `fragment`, `extension` and `language` would reject
  sources that two fixtures pin as valid and that the reference documents as contextual
  words, and it would not help `rebuild-group` or `external-read`, whose first segments
  (`rebuild`, `external`) would have to be reserved instead. A header lookahead rejects
  nothing that parses today. The MasterPlan's Dependency Graph was reworded to say this
  plan "makes declaration keywords contextual". Ownership of `reservedWords` is unchanged
  and no word is removed.
  Date: 2026-12-10

- Decision: Report duplicate states and duplicate node names through the validator, by
  letting source lowering keep the first source position of a repeated subject.
  Rationale: the validator diagnostics already exist, name the aggregate and the state,
  carry a stable code and reach `--report-out`. The strict index constructor keeps
  refusing duplicates for other callers.
  Date: 2026-12-10

- Decision (owner may overturn): keep signal operations limited to awaits in the host
  workflow body and make the diagnostic say so; do not resolve fragment awaits.
  Rationale: ADR-66 assigns fragment await signals to the composing executable. Resolving
  them inside one unit would make a source valid or invalid depending on which file the
  fragment sits in, and the cross-unit case would need a new composition rule and a place
  for the operation to live. Operations generate no module, so nothing is lost at run
  time. If the owner prefers resolution, it is a new language capability and belongs in
  its own plan.
  Date: 2026-12-10

- Decision (owner may overturn): accept and ignore one UTF-8 byte-order mark at the very
  start of a source; refuse a version written with a leading zero.
  Rationale: the mark is invisible, added by some editors, and carries no meaning, while
  "missing declaration" sends the author to a migration tool for nothing. `06` is a
  second spelling of a value that scaffold ledgers and reports print as `6`; a frozen
  language should have one.
  Date: 2026-12-10

- Decision (owner may overturn): remove the "baseline unavailable" state from scaffold
  reports and compare query contracts against whatever the previous ledger recorded.
  Rationale: see Surprises; the state is unreachable for any ledger 0.28.0.0 can read and
  is wrong in the one case that reaches it. The ledger row itself stays, written under
  the same rule, so no ledger byte changes. Whether to retire the row is for
  `docs/plans/360-retire-predecessor-ledger-and-edition-migration-paths-and-set-the-keiro-dsl-1-0-library-boundary.md`.
  Date: 2026-12-10

- Decision: `ClockSampled` applies only to a bare clock name that resolves to nothing
  declared.
  Rationale: the rule exists to stop a guard reading the wall clock. `cmd.now`,
  `reg.today`, and a bare `now` that is a declared register or a field of the active
  command are stored or injected values, which is what the message asks for.
  Date: 2026-12-10

- Decision: No change for the fragment-only topology document.
  Rationale: ADR-62 decided it and a golden document pins it.
  Date: 2026-12-10

- Decision: Add M0, which restores the `keiro-dsl-parser-bench` stanza with Language 6
  fixtures and records a baseline before any behaviour change, and make a paired
  candidate run part of acceptance.
  Rationale: the owner requires evidence of no performance regression. M2 adds a
  lookahead at every state and transition, M4 adds a pass over lowering entries and
  changes two validator rules, and all three scale with source size; the only harness
  that ever measured them was unbuildable (see Surprises). If another plan under the
  MasterPlan has already restored the stanza when this plan starts, M0 reuses it and only
  records the baseline.
  Date: 2026-12-09

- Decision: Record the M0 baseline on a loaded machine and make M8's acceptance the
  paired comparison (the M0 commit rebuilt in a worktree and run back to back with the
  candidate), not only a run against the committed CSV. The stanza commit and the
  baseline commit are separate, so the README can name the exact commit measured.
  Rationale: other projects' containers kept the machine loaded (load average about 7)
  and keiro-runtime-kenshou does not cover `keiro-dsl`; the owner chose this option on
  2026-12-10. The 10% per-row ceiling is unchanged.
  Date: 2026-12-10

- Decision: The F5 de-duplication and the F4 name filter use `Set` or `Map`, never a
  list scan.
  Rationale: both run once per source over lists that grow with it; a quadratic pass
  would be a regression the old code did not have.
  Date: 2026-12-09

- Decision: `specIsClockFree` in `Harness.hs` uses the same clock rule as the validator.
  Rationale: `check` and the generated harness must agree on what samples the clock;
  see Surprises. Generated bytes change only for sources that `check` refuses today.
  Date: 2026-12-09


## Outcomes & Retrospective

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original purpose. Before marking the plan complete,
distill durable project context from the Decision Log, Surprises & Discoveries, and
this section into docs/adr/. Keep task-local execution details here.

Completed 2026-12-11. Every finding the plan took on (F2 to F9) is fixed and pinned
by an example that fails on the code before its milestone:

- F2: declarations parse in any order. Before the change 23 ordered pairs failed;
  `DeclarationOrderSpec` now checks every ordered pair, the rotations and 200 shuffles.
- F3: `pretty` prints `silent no-action` only where the source has it, and the round-trip
  example proves `pretty` keeps the diagnostics of every fixture.
- F4 to F6: `ClockSampled` ignores declared register and command fields, and the harness
  shares the rule; duplicate aggregate and state names reach `check` as
  `DuplicateNodeName` and `AggregateDuplicateState`; a signal naming a fragment await
  names the fragment.
- F7: the all-accepted classifier compiles under `-Wall -Werror` in the
  initial-guarded-pair suite. Its fixture could not use the plan's `Never` and `Nothing`
  constructors, which collide with imports; that defect is BUG-24 and is not planned.
- F8: every coded source refusal writes `--report-out`; the byte-order mark, the leading
  zero and unknown `--deny` names are pinned; five `new` kinds exist and the read-model
  and fragment starters compile in the skeleton suite.
- F9: `--topology-out` refuses the `--comparison-out` path, the comparison preflight runs
  before the temporary file exists, and the first query contract is an addition.

Gate: `nix develop -c just verify` passed, with one fix on the way: the
compatibility-retirement policy inventories the negative language literals embedded in
`keiro-dsl/test/Main.hs`, and the three new ones (`7`, `x`, `06`) had to be recorded
(commit `6c660943`). Main suite: 1006 examples, 0 failures.

Performance: no regression by this plan's rule. The paired comparison with the M0 commit
gave median ratios of 0.995 to 1.038; first-pair excursions to 1.23 under higher load did
not reproduce; parser scaling is 1.96 to 2.01. Details and every CSV are in
`keiro-dsl/bench/results/plan-358/README.md`. A small consistent `domain-outcomes` cost
(1 to 4%) is the price of the F7 and F4 changes.

Test-suite duration (information, not a gate): `cabal test keiro-dsl:test:keiro-dsl-test`
took 383 s wall (hspec 373.6 s, 1006 examples) at the candidate and 380 s (369.9 s, 968
examples) at the M0 commit, run back to back at load 1.6 to 1.9. The 38 added examples,
including the pairwise order checks and the round-trip over every fixture, cost about 1%.

Lessons: the review had read F9's first two items and F7 without running them; all three
reproduced exactly. Running the predicted failures first (23 pairs, one fixture, two
binaries) kept each fix narrow. The durable decisions are in
[ADR-69](../adr/0069-language-6-source-meaning-is-independent-of-declaration-order-and-formatting.md).


## Context and Orientation

This plan is EP-2 of the MasterPlan
`docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`.
It has no dependency and is in Phase 1, the work the 0.28.0.0 tag waits on.
`docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`
starts only after this plan is complete. The MasterPlan gives this plan ownership of
`reservedWords`, allows it to add a diagnostic code for duplicate states (none is needed),
forbids renaming an existing code, and says its F7 repair may change generated bytes only
for a shape no fixture has today.

Everything changed is in the package directory `keiro-dsl/`. The pieces, in the order a
source travels through them:

The parser is built on the `megaparsec` library. `keiro-dsl/src/Keiro/Dsl/Parser/Core.hs`
holds the shared pieces: `keyword` (matches a literal word not followed by an identifier
character or `-`), `ident` (an identifier, which fails on any word in `reservedWords`),
and `sc` (skips spaces and `#` comments).
`keiro-dsl/src/Keiro/Dsl/Parser/Preamble.hs` selects the language from the first line
(`selectSourceLanguage`, `pDeclaredPreamble`).
`keiro-dsl/src/Keiro/Dsl/Parser/Document.hs` parses the rest: `pTopItem` is a `choice`
over every top-level declaration (a *top-level declaration* is a block that starts in
column one: `id`, `enum`, `rule`, `mapped`, `router`, `process`, `contract`, `intake`,
`emit`, `publisher`, `workqueue`, `dispatch`, `readmodel`, `target`, `rebuild-group`,
`projection-revision`, `external-read`, `projection-owner`, `workflow`, `fragment`,
`operation`, `aggregate`). Most are delimited by braces or end at a fixed last word. Three
places read identifiers until they cannot: `pStatesLine` and the last alternative of
`pBodyItem` (`pTransition`) in `keiro-dsl/src/Keiro/Dsl/Parser/Aggregate.hs`, and
`pTypeExpr` inside `pOperation` in `keiro-dsl/src/Keiro/Dsl/Parser/Workflow.hs`. A word
that `ident` accepts is taken by them even when it begins the next declaration. `target`,
`fragment` and `language` are accepted by `ident`; `rebuild-group` and `external-read` are
read as `rebuild` and `external` and fail at the hyphen. `pTypeExpr` already guards
against one header, `fragment <name> name "<text>"`.

Lowering turns the parsed surface into the semantic `Spec`
(`keiro-dsl/src/Keiro/Dsl/Grammar.hs`) and a *source index*, a map from a semantic subject
(an aggregate's state, a transition, a process reaction) to its exact source span.
`lowerSurfaceDocument` in `keiro-dsl/src/Keiro/Dsl/Frontend/Internal.hs` builds it with
`exactSemanticSourceIndex` (`keiro-dsl/src/Keiro/Dsl/SourceIndex.hs`), which refuses two
entries for one subject. That refusal is the internal message of F5; it is a parse-stage
failure, so it has no diagnostic code and writes no report.

The validator is `keiro-dsl/src/Keiro/Dsl/Validate.hs`. `DiagnosticCode` is the closed
list of stable codes printed as `error[Code]` and written to the JSON check report.
Relevant here: `ClockSampled` (emitted in the aggregate rule `transitionClock` and in rule
bodies, both using `exprNames`, which returns the first segment of any path whatever its
root), `AggregateDuplicateState` and `DuplicateNodeName` (emitted, unreachable from the
command line), and `AwaitSignalMismatch` (emitted by `validateOperation`).

The pretty-printer is `keiro-dsl/src/Keiro/Dsl/PrettyPrint.hs`; `renderSource` is what
`keiro-dsl pretty` prints. The generator is `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`; the run
logic that compares against the previous output is `keiro-dsl/src/Keiro/Dsl/ScaffoldRun.hs`
(single source) and `keiro-dsl/src/Keiro/Dsl/WorkspaceScaffold.hs` (workspace). The
command-line program is `keiro-dsl/app/Main.hs`. Starters printed by `keiro-dsl new` are in
`keiro-dsl/src/Keiro/Dsl/Skeleton.hs`.

Terms used below:

- A *reaction process* is a `process` declaration whose body is `on <Input>` blocks; each
  block may `advance` a saga aggregate and then `dispatch` commands or `schedule` timers.
  After `advance … accepted` the author must also write `silent no-action`, stating that
  a rejected or no-op advance does nothing; `ProcessSilentArmMissing` reports its absence.
- `domain-outcomes` on an aggregate names two enums, one for rejections and one for
  no-ops. Each transition then carries `outcome accepted`, `outcome rejected <reason>` or
  `outcome no-op <reason>`. The last two are *silent* transitions: they emit nothing. The
  generator writes a classifier function, `<aggregate>SilentDecision`, that maps a silent
  edge to its reason (`outcomeHandlerLines`).
- A *workflow* is a durable function whose steps are journalled under labels. `await
  <label> -> <Type>` suspends it until a value is delivered; the waiting slot is an
  *awakeable*, whose id is derived from the workflow id and the label. A `signal`
  *operation* declares an application entry point that delivers that value.
- A *fragment* is a workflow body fragment declared by another package and attached to a
  named `extension` point of a host workflow. A *unit* is one source or workspace; a
  *composition file* lists a host unit and fragment units to check together
  (`keiro-dsl/src/Keiro/Dsl/Composition.hs`).
- The *scaffold ledger* is the file `keiro-dsl-ledger.context.<name>.txt` that `scaffold`
  writes beside the generated modules, recording what it generated so the next run can
  report what changed (`keiro-dsl/src/Keiro/Dsl/ScaffoldRecord.hs`). A *query contract*
  is the pair of types in a read model's `query input =` and `query result =` clauses.
- The *topology document* is the JSON description of a service's declarations and
  relations printed by `keiro-dsl topology` and optionally written by `scaffold
  --topology-out`. `--codec-comparison NAME --comparison-out FILE` writes one extra
  generated module used as migration evidence.
- *Capability gating* is the rule that a syntax or generated feature is available only
  when the declared language registers it (`keiro-dsl/src/Keiro/Dsl/LanguageVersion.hs`).
  This plan changes no gate.
- The *conformance corpus* is the set of directories `keiro-dsl/test/conformance*`, each
  the committed output of scaffolding a fixture, compiled as a test suite with warnings as
  errors (the `generated-output` stanza and the `werror-generated` flag in
  `keiro-dsl/keiro-dsl.cabal`, switched on by `cabal.project`).

Relevant ADRs.
`docs/adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md`
requires meaningful error paths to be preserved, which F5 and F8 are about.
`docs/adr/0062-the-service-topology-is-a-versioned-keiro-owned-contract-emitted-under-the-lowest-sufficient-schema-id.md`
makes any byte change to a golden topology document a contract change and decides the
fragment-only case. `docs/adr/0066-workflow-fragments-declare-separately-owned-journal-labels.md`
decides that the composing executable owns fragment await signals.
`docs/adr/0004-evolution-changes-are-gated-at-the-earliest-sound-boundary.md` is why a
refusal should be a coded diagnostic at `check` and not a later failure.
`docs/adr/0022-generated-sidecars-use-role-bearing-names-and-forward-compatible-ledgers.md`
describes the ledger rows. No cross-repository ADR applies.

Bug reports live in `docs/bug-reports/`, one Markdown file per report named
`<N>-<slug>.md` with YAML frontmatter, an `index.md` list and status table, a `log.md`,
and transcripts under `evidence/`. The newest, to copy the shape from, is
`docs/bug-reports/19-transducer-binds-the-command-payload-unused-for-a-register-only-transition.md`.
The profile is `mori/bug-reports-profile.dhall`.


## Plan of Work

### M0. A performance baseline before any behaviour change

The parser, lowering and validator run once per `keiro-dsl` invocation and once per
workspace member; their cost grows with the source. This milestone makes that cost
measurable and records it before M2 to M7 change anything. It changes no library module.

If `keiro-dsl/keiro-dsl.cabal` already has a `benchmark keiro-dsl-parser-bench` stanza
when this plan starts (another plan under the MasterPlan may have restored it), skip to
"Record the baseline". Otherwise:

1. Restore the stanza. Its last text is in the parent of commit `ab495156`:

   ```bash
   git show ab495156^:keiro-dsl/keiro-dsl.cabal | sed -n '/^benchmark keiro-dsl-parser-bench/,/^$/p'
   ```

   ```text
   benchmark keiro-dsl-parser-bench
     import: warnings, shared
     type: exitcode-stdio-1.0
     hs-source-dirs: bench/parser-scaling
     main-is: Main.hs
     build-depends:
       base >=4.21 && <5,
       containers >=0.6 && <0.8,
       deepseq >=1.5 && <1.6,
       keiro-dsl,
       tasty-bench >=0.5 && <0.6,
       text >=2.1 && <2.2,
   ```

   Restore only this stanza. `process-scaling` and `keiro-dsl-codec-bench` measure code
   this plan does not change.

2. In `keiro-dsl/bench/parser-scaling/Main.hs` change the three preambles (`language
   keiro-dsl 4` in `nestedSpecification`, `language keiro-dsl 5` in `outcomeSpecification`
   and `typeGraphSpecification`) to `language keiro-dsl 6`. The program's own
   `preflightFixtures` parses, validates and scaffolds every fixture before timing and
   stops with the diagnostic if one is not valid Language 6; repair the fixture text until
   it passes (for example, a Language 6 rule the old fixtures predate). Fix any compile
   error from API drift since the stanza was removed. Do not change fixture sizes or
   benchmark names beyond what that requires.

3. Add one group so the validator is measured on a guard-heavy source, which no existing
   row does (`domain-outcomes/check` has no guards): `bgroup "source-check"` with one row
   per `sourceFixtures` entry, labelled by `sourceLabel`, timing `whnf (length .
   validateService . checkedSource)` over a `ParsedSource` parsed and forced before
   `defaultMain`, as `TypeGraphFixture` does.

Record the baseline. On a quiet machine (no compiler, test suite or other benchmark
running), at the commit that contains only the steps above:

```bash
mkdir -p keiro-dsl/bench/results/plan-358
nix develop -c cabal bench keiro-dsl:keiro-dsl-parser-bench \
  --benchmark-options='-j1 --stdev 2 --csv bench/results/plan-358/baseline.csv'
```

Cabal runs the program from the package directory, so the CSV path is relative to
`keiro-dsl/`. Write `keiro-dsl/bench/results/plan-358/README.md` naming the machine, OS,
GHC version, optimisation level, the baseline commit and the command, and commit the
stanza, the fixture edits, the CSV and the README together.

Acceptance: the benchmark builds and exits 0; `baseline.csv` has one row for every
benchmark in the groups `surface-source`, `compatibility-source`, `workspace`,
`source-check`, `domain-outcomes` and `type-graph`; and within `surface-source` the mean
of the 256-transition row is at most 2.5 times the mean of the 128-transition row (the
source doubles; this is the linear-scaling check the candidate must also pass).

### M1. File the bug reports

Reproduce F2, F3 and F7 with a `keiro-dsl` built from the current tree and file one report
each, status `confirmed`, `affectedVersion: "0.27.0.0"` (the three defects are present in
the sources at the tag `keiro-dsl-0.27.0.0`), `origin: mori://shinzui/keiro`, `affects:
mori://shinzui/keiro/packages/keiro-dsl`. Allocate each handle with `okf id next`; do not
assume numbers, because
`docs/plans/357-validate-every-reference-and-safety-rule-in-reaction-processes.md` files
its own report. Put each transcript in `docs/bug-reports/evidence/BUG-<N>-master-<slug>.txt`,
add a line to the list and a row to the status table in `index.md` naming this plan, and
an **Addition** entry under today's date in `log.md`.

The reproductions. F2: `keiro-dsl new aggregate`, append the line `rebuild-group things {
}`, run `check`; the error is the transcript in Surprises. F3: copy
`keiro-dsl/test/fixtures/process-reactions-silent-missing.keiro`; `check` prints
`error[ProcessSilentArmMissing]` and exits 1; `pretty` it into a second file; `check` of
that file prints `OK`. F7: scaffold the source below and quote the generated
`thingSilentDecision`, whose head binds `registers` and `command` and whose body is `case
edgeSource of _ -> outcomeInvariant edgeSource edgeIndex`.

```keiro
language keiro-dsl 6
context all-accepted

enum ThingRejection { Never=never }
enum ThingNoOp { Nothing=nothing }

aggregate Thing
  domain-outcomes rejection=ThingRejection no-op=ThingNoOp
  regs
    note Text = "none"
  states Open Done

  command Finish { note:Text }
  event Finished = fields(Finish)

  Open -- Finish -->
    write note := cmd.note
    outcome accepted
    emit Finished
    goto Done
```

Acceptance: `nix develop -c just bug-reports-validate` passes.

### M2. Declarations parse in any order (F2)

In `keiro-dsl/src/Keiro/Dsl/Parser/Core.hs`, beside `reservedWords`, add a parser (call it
`atContextualDeclaration`) that succeeds without consuming input when the input is at a
complete header of a top-level declaration whose first word `ident` would accept or
partly accept. The headers are: `rebuild-group` and `external-read` as bare keywords
(no identifier can be spelled with a hyphen); `target <ident> {`; `fragment <ident> name
<string>` (the shape `pTypeExpr` already uses); and the full preamble `language keiro-dsl
<digits>`, for which `pDeclaredPreamble` must move from `Parser/Preamble.hs` into `Core.hs`
or be re-exported so the aggregate parser can use it. Document in a comment that the
header shapes, not the bare words, are tested, so that the words stay usable as
identifiers, and that a new top-level declaration whose first word is not reserved must be
added here.

Apply `notFollowedBy atContextualDeclaration` in three places: at the start of
`pStateDecl`, before the transition alternative in `pBodyItem`, and in `pTypeExpr` in
place of its private `fragmentHeader`. Add nothing to `reservedWords`.

Cost. The guard now runs once per state, once per transition and once per result-type
word, so it must be constant-time: a `choice` of `try`-wrapped alternatives, each of
which begins with its literal word, so that an ordinary identifier fails every
alternative within its first few characters. No alternative may call a recursive parser
(an expression, a type expression, a block body); the longest successful match is three
tokens, or a string literal on one line. Written this way the guard cannot backtrack over
more than one header and parsing stays linear in the source. M8's benchmark comparison is
the measurement.

Tests. Create `keiro-dsl/test/Keiro/Dsl/DeclarationOrderSpec.hs`, list it under
`other-modules` of the `keiro-dsl-test` suite in `keiro-dsl/keiro-dsl.cabal`, and call it
from `keiro-dsl/test/Main.hs` the way `workflowFragmentSpec` is. It holds a list of small
literal blocks with distinct names, one for every alternative of `pTopItem`, with these
variants because the defect depends on how a block ends: an aggregate ending in `wire`,
one ending in a transition, one ending at its `states` line, one with an empty `states`
line, one ending in an `event`; and the operation shapes `command` (with and without
`project [...]`), `query` (with and without `consistency`), `signal` and `run`. The blocks
need only parse; `keiro-dsl new <kind>` and
`keiro-dsl/test/fixtures/projection-catalog-language6.keiro` are sources for them. The
examples, under a `describe "declaration order"`:

- "parses every ordered pair of declaration kinds": for every ordered pair of distinct
  blocks, the source `preamble + A + B` parses and its `Spec`, with source lines zeroed by
  `relocateLocs (const 0)`, contains both declarations equal to their single-block parse.
  Before the fix exactly the pairs whose first block is an aggregate variant or the query
  operation and whose second is `target`, `rebuild-group`, `external-read` or (aggregates
  only) `fragment` fail.
- "parses every rotation and shuffle to the same specification": take one block per kind;
  for every rotation of the list, and for 200 QuickCheck shuffles, the parsed `Spec` with
  lines zeroed and each of `ids`, `enums`, `rules`, `mapped` and `nodes` sorted by a (kind,
  name) key equals that of the original order, and the sorted list of validator codes is
  equal too.
- "reports a later preamble as DuplicateLanguagePreamble after every declaration kind".
- "keeps declaration words usable as identifiers": the two fixtures named in Surprises
  still parse, and a new fixture
  `keiro-dsl/test/fixtures/contextual-declaration-words.keiro` with an aggregate whose
  states are `target` and `fragment`, a register `language`, a command field `target`,
  and a transition `target -- Move --> … goto fragment` passes `check`.

Acceptance: the four examples pass; `nix develop -c cabal test keiro-dsl:test:keiro-dsl-test`
passes.

### M3. `pretty` is exact (F3)

In `docAdvanceReaction` (`keiro-dsl/src/Keiro/Dsl/PrettyPrint.hs`) print the line `silent
no-action` only when `AdvanceReaction.silentNoAction` is true. `CanonicalEncoding.hs`
already encodes the flag and is not touched.

Test, in `keiro-dsl/test/Main.hs` beside the other round-trip examples: "pretty preserves
the diagnostics of every fixture". Enumerate every `*.keiro` file under
`keiro-dsl/test/fixtures` recursively. For each file that `parseSourceDocument` accepts:
`renderSource` must parse; the rendered parse must give the same sorted list of (severity,
code) from `validateService . checkedSource` as the original; and rendering the reparse
must give the same text (idempotence). Files that do not parse are skipped, and the
example asserts that at least 300 files were compared and that
`process-reactions-silent-missing.keiro` was one of them, so it cannot pass by skipping.
Any other fixture the example exposes is a defect of the same class: fix it in this
milestone and record it in Surprises.

Acceptance: the example fails before the printer change (one file) and passes after.

### M4. Exact diagnostics (F4, F5, F6)

F4. In `Validate.hs` add a helper that returns only names written without a root (the head
of an `EPath` whose root is `UnqualifiedRoot`, and `EAtom (AName …)`), and use it in
`transitionClock` and in the rule-body clock check. In `transitionClock` also drop any
name that is a register of the aggregate or a field of the transition's command; test
membership against a `Set` (the aggregate rule already has `registerNames`), not a list.
Export the resulting per-transition predicate from `Validate.hs`, or put it in a module
both can import, and make `specIsClockFree` in `keiro-dsl/src/Keiro/Dsl/Harness.hs` use it
in place of its private `clockAtoms` and `exprNames` copy (see Surprises): the generated
harness must not emit the row `("clock-free: spec samples no wall clock", False)` for a
source `check` accepts. Add an example that scaffolds `clock-named-fields.keiro` and
asserts the harness text contains `-- clock-free: spec samples no wall clock` and not the
`False` row. Leave the validator's `exprNames` and its other callers alone;
`docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`
rewrites that walk when it removes `EAtom`. Fixture
`keiro-dsl/test/fixtures/clock-named-fields.keiro`: a command `Close { now:Time }`, a
register `deadline Time`, and guards `cmd.now > reg.deadline` and bare `now > deadline`;
it must pass `check`. The existing example "rejects a wall-clock guard atom as
ClockSampled" and `keiro-dsl/test/fixtures/reservation-clock.keiro` must still report the
code.

F5. In `lowerSurfaceDocument` drop, before calling `exactSemanticSourceIndex`, every
entry of `surfaceSourceEntries` whose subject already appeared, keeping the first. Do it
in one pass with a `Set SourceSubject` of subjects seen (or `Map.fromListWith` keeping
the first span); never with `nub`, `nubBy` or `elem` on the list, which is quadratic in
the number of states and transitions.
`exactSemanticSourceIndex` and `checkedIndexWithPositions` stay strict, so the example
"refuses incomplete and duplicate semantic source indices" in
`keiro-dsl/test/Keiro/Dsl/FrontendSurface.hs` is unchanged. This is sound only because
every repeated subject is also a validator error, so nothing is generated from the index:
a repeated state gives `AggregateDuplicateState`, and a repeated aggregate or process name
gives `DuplicateNodeName`. Confirm both fire for Language 6; if one does not, make it. The
existing example "rejects duplicate aggregate source subjects before semantic
duplicate-name validation" in `keiro-dsl/test/Main.hs` pins the old order on purpose; it
was a guard against an ambiguous index, not a language rule. Rewrite it to assert that
`duplicate-names.keiro` lowers, and that `check` reports `DuplicateNodeName` for `Thing`.
Add `keiro-dsl/test/fixtures/duplicate-state.keiro` (`states Pending Done! Pending`) and a
command-line example: exit 1, stderr contains `error[AggregateDuplicateState]: aggregate
'T' declares state 'Pending' more than once`, and `--report-out` is written with that
code.

F6. In the `SignalOp` arm of `validateOperation`, when no await in the host body matches,
look for the label among the awaits of fragments in the same `Spec` whose `host` equals
the workflow's stable name. If found, report `AwaitSignalMismatch` with: "signal '<label>'
of <Workflow> names an await declared by fragment '<Fragment>'; a signal operation can
target only an await in the host workflow body, and the composing executable signals
fragment awaits in application code". Otherwise keep the current text, and when the
workflow declares an extension point append the sentence about fragments so the
cross-unit case is explained too. The code is unchanged. Fixture
`keiro-dsl/test/fixtures/workflow-fragments/signal-fragment-await.keiro` and an example in
`keiro-dsl/test/Keiro/Dsl/WorkflowFragmentSpec.hs`.

Acceptance: the three fixtures behave as stated through `keiro-dsl check`.

### M5. All-accepted `domain-outcomes` compiles (F7)

In `outcomeHandlerLines` (`keiro-dsl/src/Keiro/Dsl/Scaffold.hs`), when `silentOutcomes` is
empty, emit the classifier as one equation that binds neither name and has no `case`:

```haskell
thingSilentDecision (SilentCommandContext _ _ _ (EdgeRef edgeSource edgeIndex)) =
  outcomeInvariant edgeSource edgeIndex
```

keeping the `where` clause. When it is not empty the emitted text must be byte-identical
to today's; every silent arm uses both names through `renderOutcomeReasonEvaluation`. If
`Validate.hs` plans names for this function, keep the planner in step.

Add an aggregate `AllAccepted` with the shape of M1's source (and the two enums) to
`keiro-dsl/test/fixtures/initial-guarded-pair.keiro`, the fixture that already collects
generator-warning regressions, regenerate that corpus directory, add the new modules to
the `keiro-dsl-conformance-initial-guarded-pair` stanza in `keiro-dsl/keiro-dsl.cabal`
and its harness to `keiro-dsl/test/conformance-initial-guarded-pair/Main.hs`. Compiling
the suite is the assertion. Add a unit example beside the `domain-command-outcomes`
examples in `keiro-dsl/test/Main.hs` that pins both spellings of the head.

Acceptance: before the generator change the regenerated suite fails to compile with
`-Wunused-matches`; after it, the suite prints `PASS` for every `AllAccepted` row.

### M6. Command-line refusals (F8)

Reports. In `run (Check …)` in `keiro-dsl/app/Main.hs` write
`CheckReport.sourceRefusalReport` for every `SourceLanguageFailure`, not only
`MissingLanguageDeclaration` and `RetiredLanguageVersion`. A `BodyGrammarFailure` (a plain
syntax error) still writes none, because it has no code; say so in the CLI page. Check
that the workspace path (`writeWorkspaceRefusalReport`) already covers a member refused
for the same reasons, and extend it if not.

Byte-order mark. Add to `Core.hs` a source-start parser that skips one optional U+FEFF and
then `sc`, and use it at the three places a parse begins: `pInitialLanguageClause` in
`Preamble.hs`, and the main parser and `misplacedPreamble` in
`Parser/Document.hs`. The mark stays in the input, so offsets and member digests are
unchanged.

Leading zero. In `parsePreamble` (`Preamble.hs`) treat a version token longer than one
character that starts with `0` as `InvalidLanguageVersion`; do the same in
`parseMinimumLanguage` for `--min-language`.

`--deny`. Behaviour is already correct for an unknown name; add an example that pins exit
1 and the text "unknown diagnostic code `NoSuchCode`". Codes that exist but cannot fire
are removed by the plan named in Surprises; do not special-case them here.

Starters. In `Skeleton.hs` add kinds `readmodel`, `target`, `rebuild-group` and
`projection-owner`, all printing one coupled starter (two-line header, one `target`, one
`rebuild-group`, one `projection-owner`, one `readmodel` with `group` and `targets`), and
`fragment`, printing a fragment-only unit like
`keiro-dsl/test/fixtures/topology/workflow-fragment-only.keiro`. The read model's `shape`
must be the hash `check` computes; `RmShapeHashDrift` prints the expected value. The
existing examples over `skeletonKinds` then check and scaffold them. Add `skeleton
readmodel Skel6Readmodel …/readmodel` and `skeleton fragment Skel6Fragment …/fragment` rows
to `keiro-dsl/test/conformance-corpus-manifest.txt`, regenerate, and add the directories
and modules to the `keiro-dsl-conformance-skeletons-language6` stanza. The manifest has no
fragment unit today (see Surprises). If `corpus-regen` cannot produce a compilable
directory from a fragment-only unit, omit the `skeleton fragment` row, keep the
`skeletonKinds` examples (parse, validate, plan a scaffold) as the evidence for that
kind, and record the reason in Surprises; do not change the generator to make the row
work.

Examples, in `keiro-dsl/test/Main.hs` with `runKeiroDsl`: one per source-refusal code
(`UnsupportedLanguageVersion` for version 7, `InvalidLanguageVersion` for `x` and for
`06`, `MisplacedLanguagePreamble`, `DuplicateLanguagePreamble`, `ProcessReactionsRequired`,
`ReadModelGroupRequired`) asserting the report file exists and holds the code; a source
with a leading mark checks `OK`; `new readmodel` and `new fragment` exit 0.

### M7. Scaffold and topology outputs (F9)

Write the failing examples first; none of these was executed during the review.

Collision. `prepareTopologyOut` protects scaffold inputs and planned modules but not the
comparison module, which is planned separately. Pass it the requested `--comparison-out`
path and refuse when the two canonical paths are equal, with the existing "nothing was
written" message extended to name `--comparison-out`. Do it in `run (Scaffold …)` and in
`runWorkspaceScaffold`.

Leaked temporary file. In both functions `preflightComparison` runs after
`prepareTopologyOut` has written `<target>.keiro-dsl-tmp` and outside
`discardTopologyOutOnFailure`; it reads an existing file and can throw. Run
`preflightComparison` first, since it writes nothing, and make the discard wrapper cover
everything after the temporary file exists. Example: a comparison target that exists and
is not valid UTF-8; after the failed run no `.keiro-dsl-tmp` file exists and a second run
does not print "its temporary file … already exists". The existing `--codec-comparison`
examples in `keiro-dsl/test/Main.hs` show how to set one up.

Query-contract baseline. In `ScaffoldRun.hs` and `WorkspaceScaffold.hs` compute the drift
as `queryContractDrift current previous.queryContracts` whenever a previous record
exists, and delete the field `queryContractBaselineUnavailable` from `ScaffoldReport` and
the workspace report together with the "baseline unavailable" line in
`renderScaffoldReport`. Keep `queryContractBaseline` in the record types and keep writing
the ledger row under today's rule. The example "reports a retained legacy query hole
until the application adopts the generated aliases" asserts the removed field and text;
change it to assert two drift entries with an absent previous value, and keep its
assertions about `queryContractMigrations`, which do not depend on the baseline. Add an
example: scaffold a service whose read model has no `query` clauses, add them, scaffold
again; the report lists the two positions as "previous: (absent)" and the word "baseline"
does not appear.

Fragment-only topology. No change; see Surprises.

### M8. Records and full verification

Add changelog entries, update the documentation named in Interfaces and Dependencies,
write the ADR, set the three bug reports to `fixed` with `fixedVersion: "unreleased"` and
a `resolution` naming this plan, and run the full gate.

Then compare performance with the M0 baseline, on the same machine, in the same shell
and under the same quiet conditions, at the commit that contains M2 to M7:

```bash
nix develop -c cabal bench keiro-dsl:keiro-dsl-parser-bench \
  --benchmark-options='-j1 --stdev 2 --csv bench/results/plan-358/candidate.csv --baseline bench/results/plan-358/baseline.csv --fail-if-slower 10'
```

`--baseline` and `--fail-if-slower` are `tasty-bench` options: the run exits non-zero if
any row's mean is more than 10% above its baseline row. Benchmark names embed the source
size and the generated byte count, so a missing or renamed row also means a fixture or a
generated byte changed and must be explained. If a row fails, rebuild the baseline
commit in a separate worktree (`git worktree add ../keiro-358-baseline <M0 commit>`),
rerun baseline and candidate back to back, candidate first, and compare again; a row that
is over 10% in both pairs is a regression to fix before this plan is complete, not a
number to re-record. Commit `candidate.csv` and add the candidate commit, the largest
observed ratio and the 256-to-128 scaling ratio to the README. Replace the measured
figures in the "Parser scaling" section of `docs/user/keiro-dsl-reference.md` only if the
section is otherwise edited; the command it names is valid again after M0.


## Concrete Steps

All commands run from the repository root, through the Nix development shell; the shell
provides GHC, Cabal, PostgreSQL and the Z3 solver the DSL tests need, and a host
toolchain is not a substitute. Enter the shell from the root, not from `keiro-dsl/`.

```bash
nix develop -c z3 --version
nix develop -c cabal bench keiro-dsl:keiro-dsl-parser-bench \
  --benchmark-options='-j1 --stdev 2 --csv bench/results/plan-358/baseline.csv'
okf id next docs/bug-reports BUG --profile mori/bug-reports-profile.dhall
nix develop -c just bug-reports-validate
nix develop -c cabal build exe:keiro-dsl
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-show-details=direct \
  --test-options='--match "declaration order"'
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-show-details=direct
nix develop -c just corpus-regen
git status --short keiro-dsl/test
nix develop -c cabal test keiro-dsl:test:keiro-dsl-conformance-initial-guarded-pair --test-show-details=direct
nix develop -c cabal test keiro-dsl:test:keiro-dsl-conformance-skeletons-language6 --test-show-details=direct
nix develop -c just conformance-corpus-policy generated-name-policy topology-schema-validate
nix develop -c cabal test keiro-dsl:tests --test-show-details=direct
nix develop -c just verify
nix develop -c cabal bench keiro-dsl:keiro-dsl-parser-bench \
  --benchmark-options='-j1 --stdev 2 --csv bench/results/plan-358/candidate.csv --baseline bench/results/plan-358/baseline.csv --fail-if-slower 10'
```

The first `cabal bench` line belongs to M0 and runs before any behaviour change; the last
belongs to M8. Run neither while a build, a test suite or `just release-gate` is running.

If `okf id next` rejects the argument form, `okf id next --help` prints it. After
`corpus-regen`, `git status --short keiro-dsl/test` must list changes only under
`keiro-dsl/test/conformance-initial-guarded-pair/` (M5) and
`keiro-dsl/test/conformance-skeletons-language6/` (M6), plus the files this plan adds.
Anything else is a regression to fix, not a diff to commit.

To check behaviour by hand, write scratch sources outside the repository and run the
built tool, for example:

```bash
nix develop -c cabal run -v0 keiro-dsl -- check /tmp/after-aggregate.keiro
```

```text
OK
```

Commit at each milestone. Messages follow Conventional Commits (for example
`fix(keiro-dsl): parse declarations in any order`) and every commit carries these
trailers:

```text
MasterPlan: docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md
ExecPlan: docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md
Intention: intention_01m9enj4v5e5z8ek8vm51j02wy
```


## Validation and Acceptance

Required behaviour, each checked by a named example and visible by hand:

- A valid aggregate, or a query operation, followed by `target things { … }`,
  `rebuild-group …`, `external-read …` or `fragment …` passes `check` when the whole
  source is valid. The pair, rotation and shuffle examples pass.
- `check` of `process-reactions-silent-missing.keiro` and `check` of its `pretty` output
  print the same `error[ProcessSilentArmMissing]`. The fixture round-trip example passes
  over at least 300 files.
- `clock-named-fields.keiro` prints `OK`; `reservation-clock.keiro` still prints
  `error[ClockSampled]`.
- `duplicate-state.keiro` prints `error[AggregateDuplicateState]` naming aggregate and
  state, exits 1 and writes the report.
- `signal-fragment-await.keiro` prints the new `AwaitSignalMismatch` text naming the
  fragment.
- `keiro-dsl-conformance-initial-guarded-pair` compiles and passes with `AllAccepted`.
- Each source-refusal code writes `--report-out`; a marked source checks `OK`; `language
  keiro-dsl 06` is refused with `InvalidLanguageVersion`; `--deny NoSuchCode` exits 1;
  `new readmodel` and `new fragment` print sources that check `OK`.
- `scaffold` with equal `--topology-out` and `--comparison-out` writes nothing and exits
  1; no `.keiro-dsl-tmp` file survives any failed run; the first query contract is
  reported as an addition.

Guarantees this plan must not weaken, and the evidence for each:

- Generated bytes for existing sources. `nix develop -c just conformance-corpus-policy`
  and `nix develop -c just generated-name-policy` pass, and after `corpus-regen` the only
  changed corpus directories are the two named in Concrete Steps. Within
  `conformance-initial-guarded-pair`, the modules of the five existing aggregates are
  unchanged; only the service-wide files (source map, inspection, replay audit, ledger,
  Cabal fragment) gain rows for `AllAccepted`. The classifier of every aggregate that has
  a silent transition is byte-identical; the unit example in M5 pins that.
- Fold identity and replay. No fold input changes: `CanonicalEncoding.hs`,
  `FoldFingerprint.hs` and the runtime profile identifier are untouched. The goldens
  `keiro-dsl/test/fixtures/fold-identity-baseline.golden` and
  `fold-identity-diff-replay.golden` and their examples pass unchanged, as do the
  replay suites under `keiro-dsl:tests`.
- Wire bytes and snapshots. No codec, event-stream or snapshot generator is edited; the
  corpus policy gate is the measurement, since every committed `Codec` module is compared.
- Scaffold ledgers. `query-contract-baseline v1` is written under the same condition, so
  every committed ledger is byte-identical (same gate), and the example asserting a
  workspace ledger without the row still passes.
- Topology. No golden under `keiro-dsl/test/fixtures/topology/` changes;
  `nix develop -c just topology-schema-validate` and `Keiro.Dsl.TopologySpec` pass.
- Capability gating. No `LanguageFeature` or `RuntimeCapability` test is added, removed
  or changed; the contextual-identifier examples in `FrontendProfiles.hs` pass unchanged.
- Exactness of refusals. Nothing that `check` refused is now accepted except the sources
  this plan names as valid: declarations in another order, rooted or declared clock-named
  fields, and a source with a leading byte-order mark. The duplicate-state and
  duplicate-name sources are still refused, by a validator error, before any write;
  `scaffold`, `topology` and `behavior-obligations` all stop on a validator error.
- Check report contract. `keiro-dsl/check-report/1` gains no key; more refusals produce a
  document of the existing shape. The fixtures under
  `keiro-dsl/test/fixtures/check-report/` pass unchanged.
- Performance. No regression is accepted, and each changed path has a stated measure.
  - No runtime package is edited. The seven guards in `scripts/bench-regression.sh`
    (`producer-identity`, `outbox`, `inbox`, `command`, `projection`, `read-model`,
    `workflow`) measure `keiro-bench` only and are neither affected nor evidence here;
    the release gate still runs them at the tag commit under
    `docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md`.
  - Generated run-time code. Only the classifier of an aggregate with `domain-outcomes`
    and no silent transition changes (two unused binders and a one-arm `case` are
    removed). The runtime calls a classifier only for a selected silent edge, so that
    function is never called for such an aggregate. Every other generated byte is
    unchanged; the corpus policy gate is the evidence.
  - Parsing (once per invocation and per workspace member; grows with the source): the
    declaration-header guard at each state, transition and result-type word, and the
    one-character source-start skip. Measured by the `surface-source`,
    `compatibility-source` and `workspace` groups.
  - Lowering (same frequency): the F5 de-duplication, one `Set` pass over state,
    transition and reaction entries. Measured by the `workspace` group, whose
    `loadWorkspace` builds the source index.
  - Validation (same frequency): the narrowed clock rule. Measured by the `source-check`
    group added in M0 and by `domain-outcomes/check` and `type-graph/service-check`. The
    F6 search of fragment awaits runs only when a signal already fails to resolve.
  - Generation (once per `scaffold`): the F7 branch and the harness clock predicate.
    Measured by `domain-outcomes/generate` and `type-graph/service-scaffold-plan`.
  - Refusal and report paths (F8, F9) do constant work per invocation and are not
    measured.
  - Acceptance: the M8 command exits 0, that is, every row of `candidate.csv` is within
    10% of the same row of `baseline.csv` recorded in M0 on the same machine; the
    256-transition `surface-source` row is at most 2.5 times the 128-transition row in the
    candidate; and both CSVs and the README are committed under
    `keiro-dsl/bench/results/plan-358/`.
  - Test-suite duration. The round-trip example parses, validates and prints about 400
    fixtures twice and the order examples parse a few hundred small sources. Record the
    wall time of `cabal test keiro-dsl:test:keiro-dsl-test` before M2 and after M7 in
    Outcomes; this is information for `just verify`, not a gate.

Proposals, not required: resolving fragment awaits for signal operations; retiring the
ledger baseline row.


## Idempotence and Recovery

Every step can be repeated. `corpus-regen` rewrites the corpus from the fixtures and is
safe to rerun; if it changes a directory this plan does not name, revert that directory
with `git checkout -- <dir>` and fix the generator change that caused it. The parser guard
and the lowering change are refused or reported at `check`, before any file is written, so
a mistake cannot produce generated output. If the F5 change exposes a repeated subject
with no validator error, restore the strict path for that subject kind and add the
validator rule first. `okf id next` only prints; a handle is taken when the file is
committed, so re-run it if another plan files a report in between. The milestones are
independent after M1; M2 to M7 can land in any order and each leaves the suite passing.
M0 must land first, because a baseline recorded after a behaviour change measures
nothing. Rerunning either benchmark command overwrites its CSV; keep the committed
`baseline.csv` unless the fixtures or the machine change, and if they do, re-record
baseline and candidate as a pair.


## Interfaces and Dependencies

No library is added. The parser keeps using `megaparsec`; the property example uses the
QuickCheck dependency the test suite already has.

Prerequisites: none. The MasterPlan
`docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`
declares no hard or soft dependency for this plan. This plan must be Complete before
`docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`
starts and before the final milestones of
`docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md`
and `docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md`.

Interfaces at the end of the plan:

- `Keiro.Dsl.Parser.Core`: `reservedWords` unchanged; a new exported parser for a
  contextual declaration header and one for the start of a source.
- `Keiro.Dsl.Validate`: `DiagnosticCode` unchanged, no constructor added, renamed or
  removed. `AggregateDuplicateState` and `DuplicateNodeName` become reachable from the
  command line. `ClockSampled` fires in fewer cases. One `AwaitSignalMismatch` message
  changes.
- `Keiro.Dsl.ScaffoldRun.ScaffoldReport` and the workspace report in
  `Keiro.Dsl.WorkspaceScaffold` lose `queryContractBaselineUnavailable`. This is a
  breaking change to the library API.
- `Keiro.Dsl.Skeleton.skeletonKinds` gains `readmodel`, `target`, `rebuild-group`,
  `projection-owner` and `fragment`.
- `keiro-dsl/keiro-dsl.cabal`: the `benchmark keiro-dsl-parser-bench` stanza exists
  again (M0), with a `source-check` group added to its program. It is run by hand; this
  plan wires it into no recipe or gate.
- `Keiro.Dsl.Harness.specIsClockFree` follows the validator's clock rule.
- Command line: `check --report-out` is written for every coded source refusal;
  `language keiro-dsl 06` and `--min-language 06` are refused; `scaffold` refuses equal
  `--topology-out` and `--comparison-out`.

Changelog entries, in the `Unreleased` section of both `CHANGELOG.md` and
`keiro-dsl/CHANGELOG.md`, under exactly these headings. Breaking Changes: the removed
report field and line; the leading-zero refusal. New Features: the five `new` kinds. Bug
Fixes: declaration order (with the bug handle), `pretty` and `silent no-action` (handle),
the all-accepted classifier (handle), `ClockSampled` on declared fields, duplicate state
and node names reported by the validator, the fragment-await message, `--report-out` for
every source refusal, the byte-order mark, the `--topology-out` collision and temporary
file, the first query contract. Other Changes: none expected.
`docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md`
owns the final reconciliation and is the only plan that rewrites existing entries.

User documentation to update in the same commits as the behaviour:
`docs/user/keiro-dsl-reference.md` (the outer-form section already says declarations
"follow in any order"; add that `target`, `fragment`, `extension`, `language`,
`rebuild-group` and `external-read` are contextual words, that one leading byte-order
mark is ignored, and that the version has no leading zero);
`docs/user/keiro-dsl-cli.md` (which refusals write `--report-out`, the new `new` kinds,
the `--topology-out` and `--comparison-out` rule);
`docs/user/keiro-dsl-validation-and-evolution.md` (when `ClockSampled` fires; duplicate
state and node names); `docs/user/keiro-dsl-workflows-and-operations.md` (the signal
diagnostic for a fragment await);
`docs/user/keiro-dsl-workspaces-and-generated-code.md` if it quotes the "baseline
unavailable" line; `agents/skills/keiro-dsl-authoring/NOTATION.md` (the `keiro-dsl new`
kinds and the contextual words); and `docs/user/log.md`, which the
`user-documentation-validate` recipe requires for any change to that bundle.

ADR. Before marking the plan complete, add one ADR under `docs/adr/` (allocate its handle
as the existing ADRs do and run `nix develop -c just adr-validate`) recording: top-level
declaration words are contextual and declaration order never affects parsing; `pretty`
never changes validity; repeated names are validator diagnostics, not lowering failures;
a parseable ledger without the baseline row means "no query contracts". Add one sentence
to `docs/adr/0066-workflow-fragments-declare-separately-owned-journal-labels.md` only if
the owner overturns the F6 decision.
