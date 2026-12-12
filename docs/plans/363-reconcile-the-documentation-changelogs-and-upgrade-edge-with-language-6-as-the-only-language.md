---
id: 363
slug: reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language
title: "Reconcile the documentation, changelogs and upgrade edge with Language 6 as the only language"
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
      verdict: "comments"
      note: "Pre-implementation round: inventories match; command and gate-wiring defects"
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      mode: "update"
      note: "Applied review corrections; checker cannot mask rejections; cost statements required"
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T03:15:36Z
      mode: "update"
      note: "Added dependency on new child plan 365 (EP-9)"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-12T04:14:40Z
      mode: "implement"
      note: "M1-M6 implemented; plan complete"
---

# Reconcile the documentation, changelogs and upgrade edge with Language 6 as the only language

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Keiro 0.28.0.0 executes one DSL language, Language 6, and removes a set of runtime APIs and
stored-data formats. The prose that ships with it describes an earlier release: about forty
files call Language 6 a "candidate", name Language 5 as the stable contract, show examples
the parser refuses, present APIs that no longer exist, quote the 0.22.0.0 version, and the
changelogs name one of 45 removed `keiro-dsl` exports.

After this plan a reader of `README.md`, the user reference, the guides, the authoring skill,
the eight package changelogs, the root changelog and the 0.27.0.0 to 0.28.0.0 upgrade edge is
told what the code does. It is visible four ways. Every fenced `keiro` example in the
documentation passes the `keiro-dsl` binary, shown by one script that prints `0 failed`. A
set of greps for retired wording and removed API names prints nothing. The documentation
gates (`user-documentation-validate`, `terminology-validate`, `bug-reports-validate`) pass.
And `docs/user/keiro-dsl-reference.md` describes every top-level declaration of the one
language with a checked example, instead of indexing what Language 6 added to Language 5.


## Progress

- [x] M1 Wording and versions: no page outside changelogs, ADRs, plans, reviews, logs and
  older upgrade edges calls Language 6 a candidate, names Language 5 as current, says
  predecessor source still executes, says positional managers retire, or quotes 0.22.0.0 as
  the current release; the M1 greps print nothing and the documentation gate passes.
  Completed 2026-12-12. The `keiro-dsl` grep and the version grep print nothing. The
  prose grep prints two lines. `docs/guides/evolution-and-replayability.md:949` links
  plan 216, whose file name contains `candidate-language-5`; a plan file name is
  historical. `docs/guides/index.md:24` repeats the migration guide's description
  ("during deprecation"), which changes with the guide in M6. All three documentation gates pass, and `keiro-dsl-test` passes.
- [x] M2 Examples: `scripts/check-doc-keiro-examples.py` exists with its unit test, every
  fenced `keiro` block is complete or marked, and the script reports `0 failed`, with its block
  count and elapsed time recorded in Surprises. Completed 2026-12-12: 84 blocks (30
  complete, 27 fragment, 27 clause, 0 rejected), 0 failed, 1.4 s with 57 processes; the 16
  unit tests pass.
- [x] M3 Removed APIs: no user page or guide presents an export removed since the
  `keiro-0.27.0.0` tag; the M3 grep prints nothing. Completed 2026-12-12 in `1ea2afbc`.
  The grep prints nothing. The 71 names that `check-changelog-exports.py` reports removed
  were each grepped across the documentation; the only hits are the common words `rebuild`
  and `promote` in other senses.
- [x] M4 Reference: `docs/user/keiro-dsl-reference.md` describes Language 6 directly, with a
  passing example for every top-level keyword the parser accepts; `NOTATION.md` covers the
  four missing constructs.
  Completed 2026-12-12. The reference has 22 declaration subsections, each with a checked
  example (13 complete, 9 fragment), and `grep -c 'Language 6 addition'` prints 0.
  `NOTATION.md` adds `discriminator from envelope`, extension points and fragments, the
  `.keiro-composition` manifest, and `topology` / `behavior-obligations` in the CLI list.
  The whole-documentation run with
  `--require-top-level docs/user/keiro-dsl-reference.md` prints `107 blocks: 44 complete,
  36 fragment, 27 clause, 0 rejected, 0 failed` and `elapsed: 1.9 s (81 processes)`.
- [x] M5 Tracking: BUG-14 to BUG-19, IR-34, IR-40, IR-5, plans 267, 296, 299, 303, 345, 348,
  MasterPlan 45 and `docs/backlog.md` agree with the code; `bug-reports-validate` passes.
  Completed 2026-12-12:
  - BUG-14 to BUG-19 are `fixedVersion: "0.27.0.0"` after an ancestry check.
  - IR-40 and IR-34 are `completed`. IR-5 and plan 296 are superseded by ADR-49.
  - Plan 303 and MasterPlan 45's EP-7 are closed on the plan 326 consumer evidence.
  - Plan 345's Release item is checked.
  - Plans 299 and 348 say to use the next unused migration number.
  - `docs/backlog.md` carries a snapshot header.
  - `production-status.md` lists the eight open bugs under Known Issues.
  - The bug-report and improvement-request validations pass.
- [x] M6 Final reconciliation (blocked until plans 357, 358, 361 and 362 are Complete): each
  Unreleased changelog section names every removed, changed and added export under the four
  headings, the edge and migration guide carry the preflight and operator actions with
  their operational cost as plans 361 and 362 state it, and the performance-wording check
  has been worked through.
  Completed 2026-12-12:
  - `python3 scripts/check-changelog-exports.py` prints `ok: changelogs name every public
    API change`.
  - The heading check prints nothing for all nine changelogs.
  - `keiro/CHANGELOG.md`'s `## 0.27.0.0` section is byte-identical to the tag again: the
    IR-71 bullet moved to Unreleased Bug Fixes.
  - The edge has a Preflight section quoting plan 361's and plan 365's SQL verbatim, plus
    an operator-scripts section. The guide is in the past tense, and its
    `--deny DeprecatedLanguageVersion` is marked as a 0.27.0.0 command.
  - The performance-wording check prints only the edge's `0035` lines, which quote plan
    365's measurement, as this plan's plan-365 paragraph requires. Three sentences were
    reworded to describe the code.
  - `just verify` exits 0 at 8a5265d6 plus these edits.


## Surprises & Discoveries

- M6 (2026-12-12):
  - Inventory 5 named `ResumeRetiredIdentity`, which exists neither at the tag nor at HEAD.
    Plan 361 replaced it with `ResumeWorkflowParked` on `ResumeLogEvent`. The root and
    keiro changelogs had called that type `ResumeEvent`; both now say `ResumeLogEvent`.
  - Inventory 5 also named `deleteWorkflow` returning `Bool`. That is true, but
    `Keiro.Workflow.Gc` does not export it, so no consumer is affected and no entry was
    written.
  - `docs/user/operations.md` and `keiro-ops/CHANGELOG.md` documented a `--output json`
    flag that `keiro-ops` does not have. The flag is `--json` (`Keiro.Ops.Env`). Both
    now name it.
  - M1's comment edit in `Keiro.Dsl.Topology` shifted line numbers that
    `keiro-dsl/record-field-migration-0.15.md` records. `just verify` failed at
    `record-migration-policy` until the manifest was regenerated (commit 8a5265d6, line
    numbers only). Any edit above a record in keiro-dsl needs this regeneration; M1's
    gates were the documentation validators and the keiro-dsl tests, and neither runs
    the manifest check.
  - `abandonRebuild`'s replacement, `abandonGroupRebuild`, was inferred from the API: the
    tag's deprecation pragmas name replacements only for `startRebuild` and
    `finishRebuild`.

- M4 (2026-12-12):
  - The old "Parser scaling" section quoted millisecond timings from one machine, for a
    parser and a `parseSource` compatibility route that no longer exist. The rewrite keeps
    the design description and the benchmark command and drops the numbers. The M6 rule
    forbids a timing without retained evidence, and those timings were not re-measured.
  - The queues page has no heading for external reads, so the reference's `external-read`
    subsection links `#projection-catalogs`.
  - Final example-check numbers, for plan 364's gate: 107 blocks, 27 of them clause; use
    `--max-clause 27` with `--require-top-level docs/user/keiro-dsl-reference.md`. The run
    takes 1.9 s and starts 81 processes.

- M2 and M3 (2026-12-12):
  - `keiro-dsl` comments start with `#` (`Parser/Core.hs`, `skipLineComment "#"`), not
    `--`. The script first skipped `--` lines when looking for the preamble. It now skips
    `#` lines, and the unit-test fixture uses `#`. Two `NOTATION.md` examples wrote
    comments as `--`; they now use `#`.
  - `NOTATION.md` also wrote emit, publisher and contract-event bodies on one line with
    `;`, which the parser refuses, as it does the one-line `decode`. They are split onto
    separate lines.
  - The plan expected 23 top-level keywords in the parser's `expecting` list. It now
    names 25: the 22 declaration keywords plus the preamble words `language`, `module`
    and `layout`. `--require-top-level` excludes all three, not only `language`, because
    they belong to the preamble section of the reference rather than to keyword
    subsections.
  - `skills/keiro-dsl-authoring/SKILL.md` said `readmodel` has no starter.
    `keiro-dsl new readmodel` (also `target`, `rebuild-group`, `projection-owner`,
    `fragment`) prints one; corrected.
  - Running the script while the M2 editors worked showed that a pre-commit stash in the
    same tree hides their edits for a moment. No edit was lost: the final run over every
    file gives the counts above. Commits now wait until every editor has finished.
  - Final invocation for plan 364:

    ```bash
    python3 scripts/check-doc-keiro-examples.py --keiro-dsl "$(cabal list-bin exe:keiro-dsl)" --max-clause 27
    ```

    It prints `84 blocks: 30 complete, 27 fragment, 27 clause, 0 rejected, 0 failed` and
    `elapsed: 1.4 s (57 processes)`. M4 will add reference examples and change these
    numbers.

- M1 (2026-12-12). Five parallel editors rewrote the pages, each on a disjoint file
  group from one brief; the coordinator then rechecked the greps and gates. Findings:
  - The prose grep cannot see a bare "Language 6" qualifier in a heading. For example,
    `docs/guides/process-managers-and-timers.md` "## Generated Language 6 Reactions" and
    `docs/guides/routers-and-effectful-fan-out.md` "## Declarative selection in Language
    6" stay, because renaming them would move inbound anchors. The link from
    `docs/user/keiro-dsl-processes-and-routers.md` to the second heading still pointed at
    a `-language-5` anchor that no longer existed; it now uses `-language-6`.
  - Some code paths may no longer be reachable now that the DSL has no positional process
    body. They belong to plan 359:
    - `ProcessDispatchIdentityModelChanged`, which the evolution guide and
      `deploy-ordering.md` still describe;
    - the `LanguageFeatureRequiresVersion` rendering in `LanguageVersion.hs`;
    - `minimumLanguageDiagnostics`, whose comment still speaks of a "legacy source with
      no preamble".
  - `docs/user/keiro-dsl-service-topology.md` describes `legacy-hole` machines in the
    present tense; `Topology.hs` now emits only `generated`. Its `ownership` row was
    corrected, and the later paragraph is left for M4.
  - `docs/user/process-managers-and-timers.md` already matched the decision and needed
    no edit.
  - `checked-mapping-adoption.md` said checked mappings first shipped in 0.22.0.0. They
    shipped in 0.18.0.0, so the sentence now gives no date.

- From plan 364 M5 (2026-12-11): `just changelog-exports` (`scripts/check-changelog-exports.py`)
  now exists and is this plan's acceptance for M3. Run against `keiro-0.27.0.0` it reports
  104 failures: 99 removed or changed exports not named in an open section, across `keiro`,
  `keiro-test-support` and `keiro-dsl`; four package changelogs (`keiro`, `keiro-migrations`,
  `keiro-ops`, `keiro-ops-http`) with entries before the first `###` heading in Unreleased;
  and one edit to a published section: an IR-71 bullet ("Ordered outbox groups enqueued in
  one transaction now reach a serial publisher in enqueue order across claim batches") was
  added under `## 0.27.0.0` of `keiro/CHANGELOG.md` after the tag. That entry belongs in
  Unreleased. The 143 "wildcards not expanded" lines it prints are types re-exported from
  another module, checked against the sources; they do not fail.

Found while drafting, by running the `keiro-dsl` 0.28.0.0 binary built from `43edc0f6` and
by `git diff keiro-0.27.0.0..HEAD`. None reverses a REV-21 finding; each changes the work.

- The stale wording is self-contradictory, not uniformly stale. `README.md:169` already says
  "stable Language 6" while `README.md:195` says candidate; `docs/user/keiro-dsl-reference.md`
  already says Language 6 is "the source contract accepted by the current frontend"; and
  `keiro-dsl inspect` on a `new aggregate` starter prints `"languageSupport":"stable"`. The
  earlier documentation pass (log entry 2026-12-07) edited sentences without sweeping pages.
- Running the 67 fenced `keiro` blocks found rejected examples REV-21 does not list. Five
  blocks that begin with the preamble fail `check`: `docs/user/keiro-dsl-processes-and-routers.md:26`
  (`ProcessBindingTypeMismatch`: `IncidentId`, `Severity` and the target aggregate are not
  declared), `docs/user/keiro-dsl-queues-and-read-models.md:218` (`GeneratedOccurrenceCollision`
  between `orderSummary` and `order_summary`, and `CatalogSourceUnresolved` for `Orders`),
  `docs/user/keiro-dsl-types-and-mappings.md:407` and `:461` (preamble but no `context`), and
  `docs/user/keiro-dsl-reference.md:27` (preamble only). `NOTATION.md:510` writes the intake
  clause as `decode { envelope … ; body … }` on one line; the parser refuses the `;`.
- `NOTATION.md` fences its `.keiro` examples as `text`, so a check keyed on the `keiro` tag
  would miss all 19 of its blocks, including the read model without `group =` at line 632.
- REV-21 F28 counts version statements in `README.md` and eight user pages. Nine guides carry
  the same frozen 0.22.0.0 statement (inventory 4).
- F28 says user pages present the raw `WorkflowId` constructor. The only occurrence is in a
  guide, `docs/guides/durable-workflows.md:159`. `unmanagedInlineProjections` and
  `unmanagedAsyncProjection` are still exported by `Keiro.Projection.Catalog`; only
  `unmanagedReadModel` was removed, and two pages present the three as one family.
- `docs/plans/361-make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade.md`
  was an unfilled skeleton when this plan was drafted, so the preflight queries M6 must quote
  did not exist yet. M6 reads them from that plan when it is Complete.
- Plan 345 (path in inventory 7) leaves "Release" unchecked, but `discriminator from
  envelope` is in the `## 0.26.0.0` section of `keiro-dsl/CHANGELOG.md` (line 131).

Found by the pre-implementation review round on 2026-12-09, at commit `7d410f36` (no file
this plan names changed between `43edc0f6` and that commit). The inventories were
spot-checked against the tree and matched except as follows.

- Only one of the two message strings has an assertion. `keiro-dsl/test/Main.hs:5083`
  asserts the text of the message built at `Validate.hs` 1120. `grep -rn 'nominal leaves
  require' keiro-dsl jitsurei` finds only `Validate.hs:1413`, so the second message has no
  assertion to update. M1 and Validation said "two assertions".
- The M3 grep alternative `WorkflowId \(` also matches `mkWorkflowId (`, the replacement M3
  itself prescribes for `docs/guides/durable-workflows.md:159`, so the grep as drafted
  could not print nothing after a correct edit. No page uses `mkWorkflowId (` today
  (`grep -rnE 'mkWorkflow(Id|Name) \(' README.md docs/user docs/guides` prints nothing).
  The pattern now requires a non-letter before `WorkflowId`.
- `keiro-dsl/test/conformance-baseline.json` has 16 `"reason"` strings that begin
  "candidate Language 6 …" (`grep -c -i candidate` prints 16). The file is outside the M1
  greps and inventory 1. Plan 364 (M2) edits the same file's `primaryLanguageVersions`, so
  the reasons are listed in inventory 1 with a coordination rule.
- This plan contradicted itself about where the example script may run: Validation proposed
  `release-static`, Interfaces said "not in `release-static`". `justfile` lines 17-28 show
  why Interfaces is right: `release-static` runs before compilation ("need no build") and
  `user-documentation-validate` is one of its dependencies. Plan 364 (M8, lines 523-524)
  currently says to add the script to the `user-documentation-validate` recipe, which
  would put a step needing a built executable into the no-build stage. Plan 364 must
  choose a post-build recipe; this plan now states the constraint consistently.
- No gate discovers the new unit test. `release-static` runs `unittest discover` only with
  the patterns `test_release*.py` and `test_bench_guard.py` (`justfile` 30-31), so
  `scripts/tests/test_doc_keiro_examples.py` runs only when invoked by hand until plan 364
  adds a line for it.
- The note above that plan 361 was an unfilled skeleton is out of date: its M3 now defines
  `runStoredDataPreflight`, numbered SQL statements whose comments state their cost (for
  example "One-off sequential scan of keiro_workflows; no index can serve a text-shape
  test"), and a read-only `keiro-ops` command. M6 still reads them when plan 361 is
  Complete, because implementation may change them.
- No sentence about performance exists today in any Unreleased changelog section, the edge
  or the migration guide (a grep for perform, faster, slower, overhead, bench, latency and
  throughput prints nothing), so the M6 performance-wording check starts clean.
- The per-block cost of the example check was not measured in the review round: no built
  `keiro-dsl` executable was available without a build, so M2 measures it.


## Decision Log

- Decision: In M5, set `fixedVersion` to 0.27.0.0 only for BUG-14 to BUG-19. Keep
  `"unreleased"` for BUG-5, BUG-20 to BUG-23 and BUG-25 until the 0.28.0.0 tag, so the
  acceptance grep for `fixedVersion: "unreleased"` still prints those six.
  Rationale: the acceptance was written when only BUG-14 to BUG-19 carried the value.
  The other six were fixed during this initiative and are not released yet, so
  "unreleased" is the true value. The release step that tags 0.28.0.0 must set them to
  0.28.0.0. The release skill does not do this today; MasterPlan 49 notes the step.
  Date: 2026-12-12
- Decision: Close plan 303 and MasterPlan 45's EP-7 on existing evidence rather than leave
  them open.
  Rationale: plan 326 records the exact-version published-consumer proof, IR-26 to IR-31
  are `completed`, and `keiro-ops-http` has been tagged from 0.22.0.0 to 0.27.0.0. No
  further ADR distillation was done, because ADR-53, ADR-57 and ADR-58 already carry the
  initiative's durable context.
  Date: 2026-12-12

- Decision: Rewrite `docs/user/keiro-dsl-reference.md` in place (same `docId: DOC-23`) as the
  direct description of Language 6, and keep the nine topic pages as guides it links to.
  Rationale: one language needs one reference; keeping the handle keeps every inbound link
  and the OKF graph valid. The topic pages hold the long explanations and stay.
  Date: 2026-12-10
- Decision: A fenced `keiro` block is a complete source that must pass `check`, unless the
  line above the fence is an HTML comment `<!-- keiro-example: fragment -->`,
  `<!-- keiro-example: clause -->` or `<!-- keiro-example: rejected CODE -->`.
  Rationale: 31 of the 67 blocks are clauses that cannot parse alone, so "run everything"
  has to say what a partial block is. A marker beside the block is visible to the editor of
  the page; a side list keyed by line number would rot. Owner may overturn in favour of a
  side manifest if a renderer shows the comment.
  Date: 2026-12-10
- Decision: This plan adds `scripts/check-doc-keiro-examples.py` and its unit test and does
  not add a `just` recipe or wire it into `verify`.
  Rationale: `docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md`
  owns the gates; this plan only has to prove its own acceptance with the script.
  Date: 2026-12-10
- Decision: Follow ADR-49 on positional process managers: hand-written positional managers
  remain supported; what 0.28.0.0 retired is the DSL's positional process generator and the
  pre-UTF-8 identity probes. The three user pages, `README.md` and one guide that say
  positional managers "retire" are corrected.
  Rationale: ADR-49 and the upgrade edge say so and `runProcessManagerOnce` and
  `runProcessManagerWorker` are still exported. The API names that say "legacy"
  (`ReadLegacyProvenance`, `legacy-positional-v1`) belong to plan 361 (F16); the prose says
  "positional" and notes the spelling.
  Date: 2026-12-10
- Decision: Edit two user-visible message strings in `keiro-dsl/src/Keiro/Dsl/Validate.hs`
  that say "candidate Language 6", with their assertions in `keiro-dsl/test/Main.hs`, and
  the stale comments listed in inventory 1. Leave the two "Language 5" messages in dead
  parser branches to plan 359. Recommended default; the owner may move all of it to plan 359.
  Rationale: a diagnostic that calls the only language a candidate is the F28 defect in
  program output, and plan 359 may land after the tag. The message text is not a
  `DiagnosticCode`, so no report schema changes.
  Date: 2026-12-10
- Decision: Replace frozen version literals with the current release, 0.28.0.0, in the two
  places a reader copies from (`README.md` package list, `docs/user/getting-started.md`
  bounds) and in `docs/user/production-status.md`, and remove the literal elsewhere
  ("the current release", "since 0.22.0.0" where it is a true introduction date).
  Rationale: seventeen pages restating the version is why they froze; three is what the
  release skill can keep current.
  Date: 2026-12-10
- Decision: List open bugs as known issues in `docs/user/production-status.md` and link that
  section from the edge, not in the changelogs.
  Rationale: changelog sections admit exactly four headings and record changes; a known
  issue is a state.
  Date: 2026-12-10
- Decision: Mark `docs/backlog.md` as a dated historical snapshot instead of re-auditing it.
  Recommended default; the owner may ask for a full re-audit as separate work.
  Rationale: it indexes 47 plans audited on 2026-09-15 for the release after 0.16.0.0; an
  honest header costs one edit, a re-audit is a project.
  Date: 2026-12-10


- Decision: The example check has a stated cost and no silent skips. The script runs one
  `keiro-dsl` process per runnable block, prints the block counts and the elapsed seconds,
  treats malformed markers as failures, and with `--max-clause N` fails when more than N
  blocks are marked `clause`. M2 records the measured count and time; plan 364 uses them
  to place the script after the Haskell build.
  Rationale: the owner asked in the 2026-12-09 review round that the initiative cause no
  performance regression; for this plan the only added cost is gate time. A `clause` block
  is the one class the script does not execute, so it is the one place a rejected example
  could hide.
  Date: 2026-12-09
- Decision: No performance statement is written into a page, changelog or the edge without
  naming its evidence, and the edge states the operational cost of the preflight and of
  migration `0034` in the words of plans 361 and 362.
  Rationale: same owner request. A changelog line such as "no overhead" that no guard
  measures is an unsupported claim of the kind REV-21 F34 records for gates. The guards in
  `scripts/bench-regression.sh` are `producer-identity`, `outbox`, `inbox`, `command`,
  `projection`, `read-model` and `workflow`; none measures `keiro-dsl`, HTTP inspection,
  resume discovery, collection or timers.
  Date: 2026-12-09
- Decision: Update one test assertion, not two, for the reworded diagnostics, and reword
  the 16 `reason` strings in `keiro-dsl/test/conformance-baseline.json` in whichever of
  this plan and plan 364 edits that file second.
  Rationale: see the 2026-12-09 entries in Surprises. Two plans rewriting one JSON file in
  parallel is a merge conflict with no benefit.
  Date: 2026-12-09


## Outcomes & Retrospective

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original purpose. Before marking the plan complete,
distill durable project context from the Decision Log, Surprises & Discoveries, and
this section into docs/adr/. Keep task-local execution details here.

2026-12-12: complete. Every REV-21 documentation finding this plan owned (F30 to F33)
is closed.

- The documentation describes Language 6 as the only language. The DSL reference has
  one checked subsection per top-level declaration.
- Every `keiro` fence in the documentation is executed by
  `scripts/check-doc-keiro-examples.py`: 107 blocks, 0 failed, 1.9 s. Plan 364 makes it
  a `just verify` stage.
- Tracking records agree with the code: BUG-14 to BUG-19 are released in 0.27.0.0,
  IR-34 and IR-40 are completed, and IR-5 and plans 296 and 299 are superseded.
- The nine changelogs name every public API change under the four headings, and the
  checker passes.
- The 0.27 to 0.28 edge and the migration guide carry the stored-data preflight in the
  plans' own SQL, the `0034` and `0035` lock instructions, and the operator-script
  changes.

Gaps left to later steps:

- BUG-5, BUG-20 to BUG-23 and BUG-25 keep `fixedVersion: "unreleased"` until the
  0.28.0.0 tag. MasterPlan 49 records that the tag commit must set them.
- The example checker becomes a gate only with plan 364 (EP-8).
- The candidate-language findings noted for plan 359 (EP-3) remain with that plan.

Lessons:

- A one-line comment edit in keiro-dsl can fail the record-field manifest check. Run
  `just verify` after any source edit, even in a documentation milestone.
- Export inventories go stale within days during an active initiative. M6 used the
  checker's live output rather than inventory 5; two inventory items no longer existed.

No new ADR. The durable decisions are already in ADR-49 (one language) and ADR-70
(stored data in a retired format). The release-time `fixedVersion` step belongs in the
release skill, which MasterPlan 49 tracks.


## Context and Orientation

Keiro is a Haskell event-sourcing framework published as eight packages that share one
version: `keiro`, `keiro-core`, `keiro-dsl`, `keiro-migrations`, `keiro-ops`,
`keiro-ops-http`, `keiro-pgmq` and `keiro-test-support`. Each has `<package>/CHANGELOG.md`;
the repository root has a `CHANGELOG.md` that summarizes all of them. Every changelog has an
`## [Unreleased]` section whose entries must sit under exactly four headings: `### Breaking
Changes`, `### New Features`, `### Bug Fixes`, `### Other Changes`. All eight cabal files
say 0.28.0.0; the last published release is 0.27.0.0, tagged `keiro-0.27.0.0` and
`<package>-0.27.0.0`.

`keiro-dsl` is a command-line tool and library that reads a `.keiro` specification and
generates Haskell. A source starts with a preamble, `language keiro-dsl 6`, then `context
<name>`, then declarations. "Language 6" is the only version the tool executes: versions 1
to 5 report `RetiredLanguageVersion` and a source without a preamble reports
`MissingLanguageDeclaration`. A "process" declaration describes a process manager, a
component that reacts to events by sending commands; Language 6 requires the "reaction
form" (`reactions version N` with `on <Input>` blocks) and refuses the older one-input
"positional" form, named for deriving command ids from the position of an emitted command. A
"read model" (`readmodel`) is a query table; Language 6 requires it to name a `group =`
(a `rebuild-group` declaration) and `targets =`, together called a projection catalog. A
"fragment" is a part of a workflow declared in another package and attached at a named
"extension point" of the host workflow. `.keiro-workspace` is a manifest that lists several
`.keiro` members of one service; `.keiro-composition` is a manifest read by
`keiro-dsl/src/Keiro/Dsl/Composition.hs` that composes services. The top-level grammar is
the `Node` type in `keiro-dsl/src/Keiro/Dsl/Grammar.hs` (18 constructors) plus the shared
`id`, `enum`, `rule` and `mapped` declarations; the parsers are under
`keiro-dsl/src/Keiro/Dsl/Parser/`. The CLI commands are `parse`, `pretty`, `check`,
`inspect`, `topology`, `behavior-obligations`, `scaffold`, `diff` and `new`.

The documentation lives in several places with different rules. `docs/user/` (reference
pages) and `docs/guides/` (long-form guides) are OKF bundles: directories of Markdown files
whose YAML frontmatter is validated by the `okf` tool against
`mori/user-documentation-profile.dhall`, which imports `documentation.userDocumentation`
from okf-profiles v0.13.0. Each page carries `type`, `title`, `description`, a stable handle
`docId: DOC-N` (the two bundles number independently), `tags`, `generated` (who first wrote
it and when) and `timestamp` (last change). Each bundle has `index.md`, which repeats every
page's title and description, a `README.md`, and `log.md`, a dated change log the gate
enforces (`--log-enforce`). `agents/skills/keiro-dsl-authoring/` (`SKILL.md`, `NOTATION.md`,
`LOOP.md`, `WALKTHROUGH.md`, `TAXONOMY.md`) is the instruction set an AI agent follows to
write `.keiro` sources; it is not an OKF bundle. `blueprints/keiro-upgrade/migrations/` holds
one "upgrade edge" per release pair, a file an upgrade agent follows;
`0.27.0.0-to-0.28.0.0.md` is the edge this plan owns, with
`docs/guides/migrating-keiro-pre-1.0-compatibility.md` (DOC-33), the human guide it links.
`docs/bug-reports/` (handles `BUG-N`) and `docs/improvement-requests/` (handles `IR-N`) are
OKF bundles for tracking. Historical statements stay as written in changelog sections for
published versions, `docs/adr/`, `docs/plans/`, `docs/masterplans/`, `docs/reviews/`, every
`log.md`, the older edges under `blueprints/keiro-upgrade/migrations/` and the per-version
paragraphs of `blueprints/keiro-upgrade/files/keiro-cohort-versions.md`.

This plan is EP-7 of `docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`
and addresses findings F28, F29, F30, F31 and F35 of the review record
`docs/reviews/keiro-0-22-to-0-28-candidate-review.md` (REV-21). The MasterPlan makes this
plan the only one that rewrites existing changelog entries and the owner of the final state
of the edge and the migration guide; code plans add their own entries as they land. M1 to
M5 depend on no other plan. M6 hard-depends on four plans being Complete:
`docs/plans/357-validate-every-reference-and-safety-rule-in-reaction-processes.md`,
`docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md`,
`docs/plans/361-make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade.md`
(which defines the stored-data preflight this plan must quote, not restate) and
`docs/plans/362-close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock.md`.
It soft-depends on
`docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`
and
`docs/plans/360-retire-predecessor-ledger-and-edition-migration-paths-and-set-the-keiro-dsl-1-0-library-boundary.md`
(if they land first the reference and changelogs describe the reduced surface) and on
`docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md` for
a mechanical changelog check. Elsewhere in this document "plan NNN" means the file
`docs/plans/NNN-*.md` named here or in inventory 7.

Relevant ADRs. `docs/adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md`
names 0.27.0.0 the deprecation release "D" and 0.28.0.0 the removal release "R", says R
executes only Language 6, and says "Hand-written positional managers still write UTF-8
positional identities and retain their bounded inspection provenance".
`docs/adr/0055-legacy-reaction-provenance-is-bounded-explicit-opt-in-metadata.md` is why the
inspector API has a provenance mode. `docs/adr/0065-integration-contracts-admit-optional-scalar-fields-and-envelope-discriminated-payloads.md`
defines `discriminator from envelope` and `docs/adr/0066-workflow-fragments-declare-separately-owned-journal-labels.md`
defines fragments and extension points, two constructs the reference must add.
`docs/adr/0068-outbox-publication-follows-enqueue-sequence.md` is the source for the outbox
wording in the edge. No cross-repository ADR applies.

### Inventory 1: wording that contradicts one executable language

Regenerate with the M1 grep before editing; line numbers are at commit `43edc0f6`.

- `README.md`: 195-198 (candidate; Languages 1-4 deprecated; positional managers retire).
- `docs/user/`: `getting-started.md` 46-47; `production-status.md` 168-169; `roadmap.md` 35,
  43, 93, 102-103; `core-concepts.md` 154-155; `process-managers-and-timers.md` 469-470;
  `api-reference.md` 767, 1177, 1199, 1208, 1220, 1243-1244; `deploy-ordering.md` 143;
  `codecs-and-event-evolution.md` 65; `work-queues.md` 562, 579-581; `index.md` 21;
  `mapped-consumer-adoption.md` 4, 18, 89, 128, 131, 149, 151; `keiro-dsl-aggregates.md` 19,
  50, 99; `keiro-dsl-cli.md` 70 ("in the deprecation release"), 153-154;
  `keiro-dsl-integration.md` 51, 54, 55, 63, 90, 130, 177, 302;
  `keiro-dsl-processes-and-routers.md` 20-21, 206, 227, 240, 264;
  `keiro-dsl-queues-and-read-models.md` 22, 85-86; `keiro-dsl-reference.md` 46, 47;
  `keiro-dsl-service-topology.md` 220; `keiro-dsl-types-and-mappings.md` 58, 60, 186, 213,
  220, 295, 303, 308, 403, 458, 501, 558, 564, 633, 635, 640, 644, 718;
  `keiro-dsl-validation-and-evolution.md` 186; `keiro-dsl-workflows-and-operations.md` 64.
- `docs/guides/`: `choosing-keiro-dsl.md` 85, 86, 189, 253-266; `checked-mapping-adoption.md`
  4, 17-18, 193; `brownfield-migration-and-transducer-modeling.md` 265-269, 426;
  `evolution-and-replayability.md` 104, 200, 563, 583, 586, 625, 779, 900, 941-944;
  `integration-events-with-kafka.md` 161; `choosing-a-projection.md` 155;
  `project-read-models.md` 64, 110; `index.md` 15, 24; `README.md` 76;
  `migrating-keiro-pre-1.0-compatibility.md` 15-19 (true of D; recast in the past tense).
- `agents/skills/keiro-dsl-authoring/`: `SKILL.md` 26-31; `NOTATION.md` 13-18, 433-438, 474,
  806-807; `LOOP.md` 12-17, 36-37, 41-43; `WALKTHROUGH.md` 32.
- `keiro-dsl/src/Keiro/Dsl/` comments: `Grammar.hs` 758, 983, 1270, 1470;
  `Parser/Coordination.hs` 423; `Parser/Workflow.hs` 167; `Validate.hs` 842-843, 4118;
  `Topology.hs` 193 ("the frozen Language 1 form"). Message strings: `Validate.hs` 1120 and 1413. Cabal comments:
  `keiro-dsl/keiro-dsl.cabal` 708, 1459. Left to other plans: the "Language 5" messages at
  `Parser/Aggregate.hs` 272 and `Parser/ProjectionCatalog.hs` 157 (dead branches, plan 359)
  and the `-Wno-deprecations` comment at `keiro-dsl.cabal` 78-82 (F15, plan 360). "candidate
  language" in `Diff.hs` 1856 and `DiffReport.hs` 287 means the language of the revision
  being compared and stays. Test data: the 16 `"reason"` strings in
  `keiro-dsl/test/conformance-baseline.json` that begin "candidate Language 6". Whether a
  gate compares them with other text was not established in the review round. Drop the
  word "candidate" in M1 if plan 364's M2 has not started editing the file, otherwise
  after it lands, and confirm with `nix develop -c just conformance-corpus-policy`. If
  that gate fails on the reworded reasons, revert them and record why in Surprises.
- Stays (correct or historical): `docs/user/keiro-dsl-cli.md` 104,
  `keiro-dsl-reference.md` 51-53, `keiro-dsl-validation-and-evolution.md` 53-55,
  `keiro-dsl-workspaces-and-generated-code.md` 152-154, `keiro-dsl-service-topology.md` 70,
  the `candidate` binary/revision/generation uses in rebuild and deploy pages, and every
  file class listed as historical above. `docs/why-keiro.md`, `mori/`, `keiro/README.md`,
  `keiro-migrations/README.md` and the blueprint prompts have no hit.

### Inventory 2: examples and sentences presenting rejected syntax

`docs/user/keiro-dsl-queues-and-read-models.md` 142-167 and `NOTATION.md` 629-647 present a
"standalone" read model without `group =` (`ReadModelGroupRequired`); the same pages say at
204-205 and 629 that standalone models "remain valid". `NOTATION.md` 435-437 says the older
process form "is still accepted" and 806-807 that `new` prints a Language 5 starter to be
edited; `NOTATION.md` 510 uses the one-line `decode { … ; … }`. The five failing complete
blocks are listed under Surprises. Until plan 358 lands, a `target`, `rebuild-group`,
`external-read` or `fragment` block after an aggregate or a query operation does not parse
(reproduced: `unexpected "-g" expecting "--" or '_'`), so examples written in M2 put those
blocks before aggregates.

### Inventory 3: pages presenting removed API

Removed since `keiro-0.27.0.0` and still presented: `Keiro.Workflow.Awakeable.Compatibility`
at `docs/user/api-reference.md` 819-822; `unmanagedReadModel` at `api-reference.md` 376-378
and `docs/user/read-models-and-projections.md` 130-132; the single-read-model lifecycle
(`startRebuild`, `finishRebuild`, `abandonRebuild`, `rebuild`, `promote`) at
`read-models-and-projections.md` 1108-1133 (section "Legacy Rebuild Lifecycle"),
`docs/guides/offline-projection-rebuilds.md` 254-272 and `api-reference.md` 539-541; the raw
constructor `WorkflowId (…)` at `docs/guides/durable-workflows.md` 159. No page names the
other removed exports (see inventory 5). `consistency Strong` in
`docs/user/keiro-dsl-workflows-and-operations.md` 137-141 and `NOTATION.md` 740 is still
accepted syntax whose fate plan 359 decides; leave it.

### Inventory 4: frozen version statements

`README.md` 109; `docs/user/`: `README.md` 20, `getting-started.md` 33, 38-40, 43, 46,
`production-status.md` 15, 22, `roadmap.md` 15, `deploy-ordering.md` 40, `work-queues.md` 33
(also restates upstream bounds; read the current ones from `keiro-pgmq/keiro-pgmq.cabal`),
`keiro-dsl-types-and-mappings.md` 717, `migrations.md` 68 and 79 (a per-release section;
keep, and check that 45-55 covers 0.28.0.0); `docs/guides/`: `README.md` 19,
`serve-keiro-ops-over-http.md` 18, `choosing-keiro-dsl.md` 264, `checked-mapping-adoption.md`
17, `adopting-keiro-dsl-idiomatic-v2.md` 16, `migrating-keiro-dsl-record-api-0.15.md` 18,
`guarded-catalog-commands.md` 30, `compose-runtime-inspection-surfaces.md` 47,
`migrating-to-validated-event-stream.md` 24.

### Inventory 5: changelog gaps at `43edc0f6`

Derived by comparing the `exposed-modules` and export lists at `keiro-0.27.0.0` and HEAD.
The comparison sees names in export lists; it does not see constructors or fields behind
`T (..)` or signature changes, which were read from the diff.

- `keiro` Unreleased names `mintIntegrationEvent`, `recordProjectionLag`, `EnqueueSeq` and
  the workflow smart constructors. Unnamed removals: module
  `Keiro.Workflow.Awakeable.Compatibility`; `Keiro.DeterministicId` `deterministicIdProbes`,
  `legacySeedBytes`, `seedMovedAcrossEncodings`; `Keiro.ProcessManager`
  `deterministicCommandIdProbes`, `firstExistingEventId`, `legacyDeterministicCommandId`;
  `Keiro.Projection.Catalog` `UnmanagedReadModel`, `getUnmanagedReadModel`,
  `unmanagedReadModel`; `Keiro.ReadModel` `ConsistencyMode (..)`, `StrongScope (..)`,
  `defaultStrongWaitOptions`, `runQueryWith`, and `ReadModel (..)` made abstract;
  `Keiro.ReadModel.Rebuild` `RebuildError (..)`, `abandonRebuild`, `finishRebuild`,
  `promote`, `rebuild`, `startRebuild`; `Keiro.ReadModel.Schema` `markAbandoned`, `markLive`,
  `markRebuilding`, `registerReadModel`, `transitionReadModelTx`; `Keiro.Telemetry`
  `keiroProjectionLagName`; `Keiro.Workflow.Sleep` `matchSleepTimerGeneration`. Unnamed
  additions: `readModelBlueprint`, `readModelName`, `readModelShapeHash`, `readModelVersion`,
  `mkWorkflowIdentity`, `unWorkflowId`, `unWorkflowName`, and the constructor
  `ResumeRetiredIdentity` of `ResumeLogEvent` (breaks exhaustive matches). Unnamed signature
  changes: `parseSleepPayload :: Value -> Either Text (Maybe (Text, Int))` (was `Value ->
  Maybe (Text, Maybe Int)`); `dispatchDeduplicatedCommand` takes one event id where it took
  a probe list; `deleteWorkflow` returns `Bool`. Two bullets (lines 9-14) sit above any
  heading. Line 40 records IR-71 under `## 0.27.0.0`, but commit `374c2f5e` is not an
  ancestor of the tag.
- `keiro-dsl` Unreleased names `LanguageBodyParser`. Unnamed removals:
  `ConformancePackage.parseLegacyConformancePackageRecord`; `Coverage.coverageReport`;
  `Diff.mappedSemanticImpact`; `ExplainBindings.bindingHoles`, `bindingObligations`;
  `Grammar` `AdvanceNode (..)`, `HandleNode (..)`, `ReadModelSupply (..)`, `TimerNode (..)`,
  `legacyReadModelConsistency`, `legacyReadModelFeed`, `legacyReadModelScope`,
  `legacyReadModelSubscription`; `Harness` `harnessFor`, `harnessForWithGoldens`,
  `harnessReadModel`; `Manifest` `manifestDependencies`, `renderManifest`;
  `MappedConsumer.consumerPlan`; `PrettyPrint` `renderHandleSurface`,
  `renderTimerPayloadSurface`; `ReadModelQueryContract.queryContractIdentities`;
  `ReadModelShape.subscriptionNameFor`; `Scaffold` `bindingSkeletonModules`,
  `bindingSkeletonOwners`, `planNominalGeneration`, `resolveAgg`, `scaffoldAggregate`,
  `scaffoldProcess`, `scaffoldReadModel`, `scaffoldStructural`, `scaffoldStructuralOwners`;
  `ScaffoldRun` `executeScaffold`, `executeScaffoldWithLanguage`, `scaffoldModules`,
  `scaffoldModulesWithGoldens`; `SemanticContract` `languageContractNotice`,
  `languageDeprecationNotice`, `legacyCheckedService`, and `EffectiveLanguageContract` made
  abstract; `Validate` `deprecatedLanguageDiagnostics`, `validateSpec`; `Workspace`
  `deprecatedWorkspaceLanguageDiagnostics`, `oneMemberWorkspace`. Unnamed additions:
  `CheckReport.sourceRefusalReport`, `SemanticContract.contractLanguageVersion`,
  `runtimeProfile`. All module names are under `Keiro.Dsl.`.
- `keiro-test-support` Unreleased is empty; module `Keiro.Test.ReplayCompatibility` was
  removed and `Keiro.Test.Normalization` added.
- `keiro-ops` (lines 9-12), `keiro-ops-http` (5-6) and `keiro-migrations` (9-17) have bullets
  under no heading. `keiro-ops` does not name the new `Keiro.Ops.Workflow.validateWorkflowRef`
  or say that `seq` is inserted as the second `outbox list` column.
- `keiro-core` and `keiro-pgmq` changed only version and bounds; each needs one "Other
  Changes" line so the section is not empty at release.
- Root `CHANGELOG.md` lacks: the `keiro-test-support` module removal, the `keiro-ops` column
  and identity changes, the `keiro-ops-http` 400 `invalid_workflow_identity`, the removed
  `keiro-migrations-legacy-test` suite, the three removed module families above, and any
  heading other than Breaking Changes.

### Inventory 6: edge and migration-guide omissions

Neither `blueprints/keiro-upgrade/migrations/0.27.0.0-to-0.28.0.0.md` nor the migration guide
has: a stored-data preflight (workflow ids containing `:` or `#`, names 0.28.0.0 refuses,
sleep payloads without `gen`, raw child results, generation-zero awakeables without the
`awkid:` step, retired dedupe ids, unmanaged read-model registrations); the removal of the
`keiro.projection.lag` gauge (`keiroProjectionLagName` is gone; the replacement is
`keiro.projection.global_position_distance`, named only in the root changelog); the
`keiro-ops outbox list` header change to `id, seq, source, …` and JSON field `enqueue_seq`,
which shifts every column a script reads by position; the signature and constructor changes
in inventory 5; that migration `0034` blocks every outbox writer, not only publishers (text
owned by plan 362). The guide's `--deny DeprecatedLanguageVersion` command is valid only on
0.27.0.0 and must say so.

### Inventory 7: tracking that contradicts the code

Each was checked at `43edc0f6`.

- The six reports `docs/bug-reports/14-*.md` to `docs/bug-reports/19-*.md` say
  `fixedVersion: "unreleased"`. Their fix commits (`10c80324`, `fbbcfcde`, `287c2ed4` and
  the BUG-15 fix) are ancestors of `keiro-dsl-0.27.0.0`, and the 0.27.0.0 changelog
  sections describe all six.
- Open and in no changelog: BUG-3, BUG-4, BUG-5, BUG-6, BUG-7, BUG-8, BUG-9 (`status:
  reported`) and BUG-13 (`confirmed`).
- IR-40 (`docs/improvement-requests/support-nominal-ids-inside-structural-mapped-types.md`)
  is `in-progress`; its plans 287 and 288 have no unchecked item and the feature is
  documented as shipped.
- IR-34 (`docs/improvement-requests/let-a-guarded-transition-write-a-mapped-register.md`)
  is `in-progress`;
  `docs/plans/267-add-safe-mapped-register-construction-to-declared-transitions.md` has one
  unchecked item (line 79), which waits on request-metadata errors that commit `43edc0f6`
  may have cleared.
- IR-5
  (`docs/improvement-requests/add-version-aware-keiro-dsl-upgrade-and-fleet-rewrite-tooling.md`)
  is `accepted` and
  `docs/plans/296-add-checked-dsl-source-upgrades-and-mori-fleet-planning.md` is wholly
  unchecked; its first milestone documents "moving a source to the next language", which
  has no meaning while one language exists.
- `docs/plans/303-release-the-keiro-inspection-surface-cohort-and-complete-the-keiro-ui-requests.md`
  has M1 to M3 unchecked and MasterPlan 45
  (`docs/masterplans/45-expose-the-keiro-inspection-surface-for-the-keiro-runtime-ui.md`,
  registry line 194) shows EP-7 "In Progress", but `keiro-ops-http` has been released since
  0.22.0.0 and IR-26 to IR-31 are `completed`.
- `docs/plans/345-let-integration-contracts-declare-optional-fields-and-an-envelope-discriminator.md`
  leaves "Release" unchecked; the feature shipped in 0.26.0.0.
- `docs/plans/299-fence-outbox-finalization-by-claim-generation-to-fix-bug-5.md` reserves
  migration `0033` and
  `docs/plans/348-bound-versioned-cutover-lock-waits-without-leaking-transaction-timeouts-to-fix-bug-13-and-ir-47.md`
  reserves `0034`; `0033.sql` shipped as timer trace context and `0034.sql` as the outbox
  enqueue sequence. Plan 299's bug, BUG-5, is now fixed by plan 362.
- `docs/backlog.md` line 3 says "Audited and reconciled 2026-09-15" for the release after
  0.16.0.0.


## Plan of Work

### M1: wording and versions

Edit every location in inventories 1 and 4. The rule for each sentence: Language 6 is the
language, so drop "candidate", "Language 6" as a qualifier of a feature, and "refused below
Language 6 with `LanguageFeatureRequiresVersion`"; where a sentence compares with Language 5
describe the construct directly; where a page tells the reader what predecessor source does,
say it is refused with `RetiredLanguageVersion` or `MissingLanguageDeclaration` and migrated
with 0.27.0.0. `keiro-dsl new` prints a Language 6 starter. `languageSupport` is `"stable"`.
Positional managers: state that hand-written managers run by `runProcessManagerOnce` and
`runProcessManagerWorker` remain supported with the UTF-8 positional identity, that the DSL
generates only reaction processes, and that moving a manager between the two identity
families needs a drained cutover. Three headings carry `candidate-language-6` in their
anchor (`keiro-dsl-aggregates.md` 19, `keiro-dsl-types-and-mappings.md` 58 and 644); rename
them and update the seven inbound links (`keiro-dsl-reference.md` 46-47,
`mapped-consumer-adoption.md` 131 and 151, `keiro-dsl-types-and-mappings.md` 564 and 640,
`docs/guides/checked-mapping-adoption.md` 193). Apply the version decision to inventory 4.
In `keiro-dsl/src` change the listed comments and the two message strings (drop the word
"candidate"), and update the one assertion on those strings, at `keiro-dsl/test/Main.hs`
5083 (the message built at `Validate.hs` 1120; the message at 1413 has no assertion). Also
change the two cabal comments, which no grep below covers; read them after editing.

OKF duties for every edited page under `docs/user` or `docs/guides`: keep `docId`, `type` and
`generated`; set `timestamp` to the UTC time of the edit; if `title` or `description` changes
(`mapped-consumer-adoption.md`, `checked-mapping-adoption.md`, `keiro-dsl-reference.md`,
the migration guide) change the same text in the bundle's `index.md`; add one `* **Update**:
…` line under a `## <date>` heading at the top of the bundle's `log.md` naming the DOC
handles touched. The profile is a remote Dhall import that was not read while drafting; the
gate is the authority on anything further it requires.

Acceptance: the three M1 greps in Concrete Steps print nothing, `user-documentation-validate`
and `terminology-validate` pass, and `keiro-dsl-test` passes.

### M2: examples

Create `scripts/check-doc-keiro-examples.py` (Python 3 standard library only, like the other
scripts in `scripts/`). Arguments: `--keiro-dsl PATH` (the binary) and any number of
Markdown files or directories, defaulting to `README.md`, `docs/user`, `docs/guides` and
`agents/skills/keiro-dsl-authoring`. For each fence opened by ```` ```keiro ```` it strips
the fence's indentation, writes the body to a fresh temporary directory, and classifies it
by the line above the fence. With no marker the block must begin (after comments) with
`language keiro-dsl 6` and `keiro-dsl check` must exit 0. With `<!-- keiro-example: fragment
-->` it is one or more whole top-level declarations: the script prepends the preamble and
`context doc-example` and `keiro-dsl parse` must exit 0. With `<!-- keiro-example: clause
-->` it is part of a declaration and is counted, not run. With `<!-- keiro-example: rejected
CODE -->` `check` must exit non-zero and print `CODE`. The script prints one line per
failure as `path:line: <first diagnostic line>`, then `N blocks: a complete, b fragment, c
clause, d rejected, F failed`, then `elapsed: S.S s (P processes)`, and exits 1 when F is
not 0. It starts one `keiro-dsl` process per complete, fragment and rejected block and none
per clause block, sequentially, so its cost is linear in the number of runnable blocks. A
marker it does not recognise, a marker not followed by a `keiro` fence, and a fence that is
never closed are failures, not skips; `--max-clause N` makes more than N clause blocks a
failure. With `--require-top-level FILE`
it also asks the parser for its top-level keywords (it parses a `new aggregate` starter with
the word `zzz` appended and reads the `expecting` list of the parse error, which today names
23 keywords; if plan 358 changes that message, read the list from a constant in the script
that a unit test compares with the error text) and fails unless FILE holds a passing unmarked or fragment block that starts with
each keyword other than `language`. Add `scripts/tests/test_doc_keiro_examples.py` with a
stub binary and fixtures under `scripts/tests/fixtures/doc-keiro-examples/`: a passing
complete block, an unmarked block without a preamble (fails), a fragment, a clause, a
rejected block whose code matches, one whose code differs (fails), an indented fence, an
unknown marker (fails), a marker with no fence after it (fails), an unclosed fence (fails)
and a file over `--max-clause` (fails). The test also asserts that the stub was started
once per runnable block and never for a clause block.

Then fix the documentation. Retag the 17 `text` fences in `NOTATION.md` that hold `.keiro`
source as `keiro` (lines 770 and 789 are a CLI synopsis and a workspace manifest and stay
`text`). Replace both standalone read models with the catalog form (`target`,
`rebuild-group`, `projection-owner`, `readmodel … group = … targets = …`) and delete the
sentences that say the standalone form remains valid. Delete the "still accepted" paragraph
at `NOTATION.md` 435-437 and correct 806-807. Rewrite `NOTATION.md` 510 in the multi-line
`decode` form `keiro-dsl new intake` prints. Make the five failing complete blocks complete
(declare the ids, enums and aggregates they use; rename one of `orderSummary` and
`order_summary`) or mark them `fragment`. Mark the remaining clause-level blocks. Prefer
making an example complete over marking it.

Record in Surprises the summary line and the `elapsed` line of the final run (expect about
84 blocks after the retag, 67 plus 17, before M4 adds roughly 22 reference examples), and
put `--max-clause` with the final clause count in the invocation reported to plan 364, so
a later edit cannot turn a failing example into an unexecuted clause without changing that
number. If the elapsed time exceeds 60 seconds, say so in that report: the comment above
`release-static` in `justfile` says its checks "take under a minute".

Acceptance: the script prints `0 failed`; the unit test passes; the documentation gate
passes (which also shows OKF accepts the HTML comments; if it does not, switch to a manifest
`scripts/doc-keiro-examples.markers` keyed by file and block ordinal and record the change).
Report the script path, the invocation, the block counts, the elapsed time and the name of
the unit test (which no gate discovers today) to plan 364 through the MasterPlan's
Surprises.

### M3: removed APIs

Apply inventory 3. Delete the `Awakeable.Compatibility` bullet. Delete the "Legacy Rebuild
Lifecycle" section and its twin in the offline-rebuild guide, leaving the catalog and group
lifecycle (`registerProjectionCatalog`, `beginGroupRebuild`, `finishGroupRebuild`) as the
only one, with one sentence that the single-model functions were removed in 0.28.0.0 and a
link to the migration guide. Reword the `unmanaged*` paragraphs to name only the two
wrappers that remain. Replace the raw constructor in the durable-workflows guide with
`mkWorkflowId`. Regenerate the removed-export list at execution time (commands below) and
grep the documentation for every name, since code plans may have removed more.

Acceptance: the M3 grep prints nothing; the documentation gate passes.

### M4: the Language 6 reference

Rewrite `docs/user/keiro-dsl-reference.md` with these sections, in order: what the tool is
and the quick start (keep); file kinds (`.keiro`, `.keiro-workspace`, `.keiro-composition`,
each with its manifest grammar or a link); preamble, `context`, `module`, `layout` (keep);
lexical rules (keep); the declaration-order rule; then one subsection per top-level keyword,
in the order `id`, `enum`, `rule`, `mapped`, `aggregate`, `process`, `router`, `contract`,
`intake`, `emit`, `publisher`, `workqueue`, `dispatch`, `readmodel`, `target`,
`rebuild-group`, `projection-revision`, `projection-owner`, `external-read`, `workflow`,
`fragment`, `operation`. Each subsection has one sentence of purpose, the clauses in the
order the parser reads them with "required" or "optional" and the default, one example that
passes the M2 script, and a link to the topic page that explains the semantics. Read the
clause list from the parser for that declaration (`Parser/Aggregate.hs`,
`Parser/Coordination.hs`, `Parser/Integration.hs`, `Parser/ProjectionCatalog.hs`,
`Parser/Workflow.hs` and siblings) and the record in `Grammar.hs`, not from the old prose.
Remove the "Language 6 addition" table; its links move into the subsections. End with the
CLI command list including `behavior-obligations`, and one paragraph on retired versions
with the link to the migration guide. The declaration-order rule is written as it is when M4
lands: if plan 358 is Complete, "top-level declarations may appear in any order"; if not,
state the restriction from inventory 2 and add an item to M6 to replace it.

In `NOTATION.md` add `discriminator from envelope` to the contract section, a fragment and
extension-point example to the workflow section, a `.keiro-composition` paragraph beside the
workspace manifest, and `behavior-obligations` to the CLI list. In the nine topic pages
replace any "see the reference for the gates" sentence with a link to the matching
subsection. Update `description` in the frontmatter and in `docs/user/index.md`.

Acceptance: the script with `--require-top-level docs/user/keiro-dsl-reference.md` prints
`0 failed`; `grep -c 'Language 6 addition' docs/user/keiro-dsl-reference.md` prints 0; the
documentation gate (including `okf graph docs/user`) passes.

### M5: tracking

Set `fixedVersion: "0.27.0.0"` in BUG-14 to BUG-19 after confirming each fix commit with
`git merge-base --is-ancestor <commit> keiro-dsl-0.27.0.0`, and log it in
`docs/bug-reports/log.md`. Add a "Known issues" section to `docs/user/production-status.md`
listing each open bug with one line of consequence and a link; omit BUG-5 if plan 362 is
Complete. Close IR-40 as `completed`. For IR-34, run the improvement-request validation the
unchecked item of plan 267 names; if it is clean, check the item and close IR-34, otherwise
record what remains. Check plan 345's "Release" item with the 0.26.0.0 evidence. In plans
299 and 348 replace the reserved numbers with "the next unused migration number", and in
plan 299 note that plan 362 fixes BUG-5. Give `docs/backlog.md` the snapshot header. Three
items are the owner's and proceed on a default: plan 296 and IR-5 are marked superseded by
ADR-49 (one language leaves nothing to upgrade between), unless the owner wants the tooling
kept for a future Language 7; plan 303's release milestones are checked with the 0.22.0.0 to
0.24.0.0 release evidence and MasterPlan 45's EP-7 row set Complete only if its remaining
"clean-consumer proof" item has evidence, otherwise the row keeps its status with a dated
note of what is outstanding. Status values in use are `proposed`, `accepted`, `in-progress`,
`completed`, `superseded`. Each bundle edit needs its `log.md` line.

Acceptance: `bug-reports-validate` passes; `grep -l 'fixedVersion: "unreleased"'
docs/bug-reports/*.md` prints nothing; `okf validate docs/improvement-requests --strict
--profile mori/improvement-requests-profile.dhall --profile-enforce --log-enforce` reports
no error in the files this milestone edited.

### M6: final changelog, edge and guide reconciliation

Start only when the MasterPlan registry shows plans 357, 358, 361 and 362 Complete. Recompute
inventory 5 at that commit. In each package's Unreleased section move every bullet under one
of the four headings, name every removed and added export (grouped by module, each removal
with its replacement or "no replacement"), every changed signature with old and new type,
and every new constructor of an exported sum type. Move the IR-71 line from `## 0.27.0.0` to
Unreleased "Bug Fixes" in `keiro/CHANGELOG.md`. Give `keiro-test-support`, `keiro-core` and
`keiro-pgmq` their entries. Make the root changelog a summary of all eight under the same
four headings. If plan 364's changelog check exists, run it and fix what it reports;
otherwise use the commands below.

In the edge, add a "Preflight" section before "Runtime and data" that quotes the queries
and the `keiro-ops` command exactly as plan 361 defines them (copy the fenced blocks; do not
paraphrase SQL), says what each non-empty result means and what to do on 0.27.0.0, and add
the items of inventory 6 plus plan 362's migration-lock text. Mirror the operator-facing
part in the migration guide, recast its opening in the past tense, and mark the
`--deny DeprecatedLanguageVersion` command as a 0.27.0.0 command. Link the known-issues
section. If M4 documented an order restriction, replace it now and rerun the M2 script.

Operational cost and performance wording. The edge and the guide tell an operator what the
upgrade costs to run, taken from the two plans that define it and from nowhere else. For
the preflight, copy from plan 361 what each statement scans (its SQL comments say, for
example, that the workflow-identity statement is a one-off sequential scan of
`keiro.keiro_workflows` that no index can serve) and that the command is read-only. For
migration `0034`, copy from plan 362 that it takes an exclusive lock on
`keiro.keiro_outbox`, holds it while every retained row is rewritten and three indexes are
rebuilt, that every transaction that enqueues waits for that time, that `keiro-ops outbox
gc-sent --force` beforehand shrinks the table, and that the migration waits at most five
seconds for the lock and then fails with `55P03` having changed nothing. Do not add a
duration, row rate or size threshold that neither plan measured; where an operator needs
one and it does not exist, write that it must be measured on a copy of their data and
record the gap in Outcomes. Then apply one rule to every Unreleased section, the edge, the
guide and the pages edited in M1 to M4: a sentence that says a path is faster, slower,
unchanged in cost, cheap, bounded or free of overhead either names the guard in
`scripts/bench-regression.sh` or the retained measurement that shows it, or is reworded to
say what the code does (for example "adds no statement on the supported branch") with no
claim about time. A code plan's changelog entry that makes such a claim without evidence
is reworded here and the change reported in the MasterPlan's Surprises.

Acceptance: for every name in the regenerated removed and added lists, `grep -c` in the
package's Unreleased section is at least 1; no bullet in any Unreleased section precedes a
heading; every statement in the edge's Preflight section appears verbatim in plan 361; the
edge names the scan each preflight statement performs and the lock, wait bound and failure
code of migration `0034`, each traceable to a sentence in plan 361 or 362; every line the
M6 performance-wording check prints has been read and either cites its evidence or was
reworded, with the surviving lines listed in Outcomes; the M1 greps, the M2 script and all
three documentation gates pass again.


## Concrete Steps

Run everything from the repository root, `/Users/shinzui/Keikaku/bokuno/keiro`, through the
Nix development shell. Commit at each milestone with a Conventional Commits subject (for
example `docs(user): describe Language 6 as the only language`) and these trailers:

```text
MasterPlan: docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md
ExecPlan: docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md
Intention: intention_01m9enj4v5e5z8ek8vm51j02wy
```

M1 greps. The first finds candidate and predecessor wording in prose, the second the same
in `keiro-dsl/src`, the third frozen versions. All must print nothing. The exclusions are
the files inventory 1 leaves to other plans or keeps on purpose; the migration guide is
excluded because it describes 0.27.0.0 and is read by hand in M6.

```bash
nix develop -c grep -rnE 'andidate[ -]+(Keiro DSL )?[Ll]anguage|[Ll]anguage[ -]6[^.|]{0,60}candidate|candidate-language-6|Language [1-5]\b|Languages 1(–| to | through )4|deprecation release|during deprecation|LanguageFeatureRequiresVersion|still accepted so existing processes|retire(s)? (with|alongside) Languages' \
  README.md docs/why-keiro.md docs/user docs/guides agents/skills/keiro-dsl-authoring keiro*/README.md \
  | grep -vE '/log\.md:|migrating-keiro-pre-1\.0-compatibility\.md:'
nix develop -c grep -rnE '[Cc]andidate[ -]+[Ll]anguage|Language [1-5]\b' keiro-dsl/src \
  | grep -vE 'Parser/(Aggregate|ProjectionCatalog)\.hs:|Dsl/Diff(Report)?\.hs:'
nix develop -c grep -rnE '0\.22\.0\.0|0\.22 release' README.md docs/user docs/guides \
  | grep -vE '/log\.md:|migrations\.md:|0\.21\.0\.0-to-0\.22\.0\.0|since 0\.22\.0\.0'
```

Documentation gates, after every milestone:

```bash
nix develop -c just user-documentation-validate
nix develop -c just terminology-validate
nix develop -c just bug-reports-validate
```

M1 code edit check and M2 script:

```bash
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-show-details=direct
nix develop -c python3 -m unittest discover -s scripts/tests -p test_doc_keiro_examples.py
nix develop -c bash -c 'python3 scripts/check-doc-keiro-examples.py --keiro-dsl "$(cabal list-bin exe:keiro-dsl)"'
```

Expected last line, where the letters are counts (at `43edc0f6` there are 67 `keiro` blocks
before `NOTATION.md` is retagged, and 36 of them fail when run unmarked):

```text
N blocks: a complete, b fragment, c clause, d rejected, 0 failed
elapsed: S.S s (P processes)
```

M3 and M6 removed-export derivation, per package (shown for `keiro`); compare the export
list of each module in the `exposed-modules` of both cabal files:

```bash
nix develop -c git diff keiro-0.27.0.0..HEAD -- keiro/keiro.cabal
nix develop -c git diff keiro-0.27.0.0..HEAD --stat -- keiro/src
nix develop -c git diff keiro-0.27.0.0..HEAD -- keiro/src | grep -E "^[-+][a-z][A-Za-z0-9_']* ::"
```

M3 grep, with the names of inventory 3 (extend with any newly removed name):

```bash
nix develop -c grep -rnE 'Awakeable\.Compatibility|unmanagedReadModel|startRebuild|finishRebuild|abandonRebuild|Legacy Rebuild Lifecycle|(^|[^A-Za-z])WorkflowId \(|runQueryWith\b|recordProjectionLag|mintIntegrationEvent|keiro\.projection\.lag' \
  README.md docs/user docs/guides agents/skills/keiro-dsl-authoring \
  | grep -vE '/log\.md:|migrating-keiro-pre-1\.0-compatibility\.md:|read-models-and-projections\.md:10[0-9][0-9]:'
```

The last exclusion keeps the "former default to current freshness" translation table, which
names old constructors on purpose; tighten it to that table's lines after editing.

M6 performance-wording check. It prints sentences for a person to read against the rule in
M6; it is a worklist, not a pass or fail. At `7d410f36` it prints nothing.

```bash
nix develop -c grep -nEi 'perform|faster|slower|overhead|bench|latency|throughput|cheap|no cost' \
  blueprints/keiro-upgrade/migrations/0.27.0.0-to-0.28.0.0.md \
  docs/guides/migrating-keiro-pre-1.0-compatibility.md
nix develop -c bash -c 'for f in CHANGELOG.md keiro*/CHANGELOG.md; do awk -v f="$f" "/^## \[Unreleased\]/{u=1;next} /^## /{u=0} u&&tolower(\$0)~/perform|faster|slower|overhead|bench|latency|throughput|cheap|no cost/{print f\":\"NR\": \"\$0}" "$f"; done'
```

M6 heading check (prints the first offending line of each file, or nothing):

```bash
nix develop -c bash -c 'for f in CHANGELOG.md keiro*/CHANGELOG.md; do awk -v f="$f" "/^## \[Unreleased\]/{u=1;next} /^## /{u=0} u&&/^### /{h=1} u&&/^- /&&!h{print f\":\"NR\": bullet before a heading\"; exit}" "$f"; done'
```

Before the final commit:

```bash
nix develop -c just verify
```


## Validation and Acceptance

Required acceptance is the conjunction of the per-milestone conditions above: the three M1
greps and the M3 grep print nothing; the example script prints `0 failed`, also with
`--require-top-level docs/user/keiro-dsl-reference.md`; the three documentation gates pass;
`grep -l 'fixedVersion: "unreleased"' docs/bug-reports/*.md` prints nothing; after M6 every
removed or added export is named in its package's Unreleased section, no bullet precedes a
heading, and the edge quotes plan 361's preflight. A person can also confirm by reading:
`README.md` Status, `docs/guides/choosing-keiro-dsl.md` and `NOTATION.md` no longer advise
staying on Language 5, and copying any unmarked example from the reference into a file and
running `keiro-dsl check` prints `OK`.

Guarantees this change must not weaken, and the evidence. The plan changes no generator,
parser or runtime path: the only edits under `keiro-dsl/src` are comments and the text of
two diagnostics whose `DiagnosticCode` constructors are unchanged. Generated bytes for existing sources are therefore unchanged, shown
by `nix develop -c just conformance-corpus-policy` and `nix develop -c just
generated-name-policy`, both inside `just verify`. Capability gating, solver exactness, fold
identity, wire bytes, snapshot admission and the replay and identity vectors are untouched;
`just verify` running the unchanged suites is the evidence, and no assertion other than the
one assertion on a reworded message (`keiro-dsl/test/Main.hs` 5083) may be edited to make
it pass. The example script cannot hide a rejection by skipping: unknown markers, orphan
markers and unclosed fences fail, `rejected` blocks must fail with the named code, and
`clause` blocks, the only class not executed, are counted and capped by `--max-clause`.
The JSON check report keeps its schema; consumers that match on message
text rather than code see the two changed strings, which M6 records under `keiro-dsl` "Other
Changes".

Performance. Required acceptance, in four checkable parts.

1. No runtime path changes. `git diff --stat <commit before M1>..HEAD -- keiro keiro-core
   keiro-ops keiro-ops-http keiro-pgmq keiro-migrations keiro-test-support`, restricted to
   this plan's commits, lists only `CHANGELOG.md` files, and for `keiro-dsl/src` only the
   files of inventory 1, with comment and string-literal lines changed. No per-event,
   per-step, per-request or per-generation path is touched, so no guard in
   `scripts/bench-regression.sh` (`producer-identity`, `outbox`, `inbox`, `command`,
   `projection`, `read-model`, `workflow`) measures this plan and none is run for it. The
   Phase 1 release gate that plan 364 runs at the commit to be tagged covers the tree as a
   whole.
2. Gate time. The final run of the example script prints its `elapsed` line, the process
   count equals the count of runnable blocks, and both are recorded in Surprises and
   handed to plan 364. The script is not added to `release-static` or to a recipe it
   depends on (`user-documentation-validate` is one), because it needs a built executable
   and that stage runs before compilation.
3. Operational cost is stated, not invented. The edge names what each preflight statement
   scans and the lock, wait bound and failure code of migration `0034`, each traceable to
   plan 361 or plan 362, and contains no duration or size figure absent from those plans.
4. No unsupported claim. Every line printed by the M6 performance-wording check cites a
   guard or a retained measurement, or was reworded to describe the code without a claim
   about time.

Proposed, not required: plan 364 wiring the example script and its unit test into a recipe
that runs after the Haskell build (see Interfaces); renaming
the "legacy" API spellings (plan 361); deleting the vacuous `languageSupport` field (plan
359).


## Idempotence and Recovery

Every step is a text edit and can be repeated; the greps and the script are read-only apart
from a temporary directory the script creates and removes. The script never writes into the
repository. If a documentation gate fails after an edit, the usual causes are a missing
`log.md` line, an `index.md` description that no longer matches the page, or a link to a
renamed heading; fix and rerun. M5 edits other plans' Progress sections: change only the
items named here and add a dated note saying this plan made the change, so the plans'
owners can see why. M6 rewrites changelog entries written by other plans; do it in one
commit per package so a disputed rewording can be reverted alone. If one of the four
prerequisite plans is cancelled or rescoped, do not start M6 on a guess: record the change
in the Decision Log and the MasterPlan, then reconcile against what actually landed.


## Interfaces and Dependencies

Added on 2026-12-09 when the parent MasterPlan gained a ninth child plan,
`docs/plans/365-prevent-two-workflow-identities-from-sharing-one-journal-stream.md`, which stops two accepted workflow identities from sharing one journal stream
(migration `0035`, a `stream_share` column, a `WorkflowStreamShared` start refusal, one new
preflight category). This plan's final milestone (M6) also waits on that plan being Complete, in addition to the child plans named elsewhere in this document: its changelog entries, its edge section and its performance evidence are inputs to M6 exactly as those of plans 357, 358, 361 and 362 are.
When reconciling, check three things that plan adds against the code: a breaking-change
entry for the start refusal (`WorkflowStreamShared`) of an identity 0.27.0.0 accepted; a
breaking-change entry saying stored identities that share a stream are marked and stopped
by migration `0035`, including pairs whose step names never overlapped; and an instruction
in the edge to stop workflow workers before the migration, because its table lock blocks
every step append for its duration. Quote that plan's measured lock duration; do not
estimate one.

New file `scripts/check-doc-keiro-examples.py` with the command line `[--keiro-dsl PATH]
[--require-top-level FILE] [--max-clause N] [PATH…]`, exit status 0 or 1, and the summary
and `elapsed` lines shown above;
new test `scripts/tests/test_doc_keiro_examples.py`; the marker comment `<!-- keiro-example:
fragment|clause|rejected CODE -->`. Plan 364 may wrap the script in a `just` recipe; it
needs a built `keiro-dsl` executable (`cabal list-bin exe:keiro-dsl`), so it belongs after
the Haskell build, not in `release-static` and not in `user-documentation-validate`, which
`release-static` depends on. The unit test needs no build and can join the
`unittest discover` lines of `release-static`.

Consumed: the `keiro-dsl` CLI (`check`, `parse`, `new`, `inspect`); `okf` and `mori` through
the `just` recipes `user-documentation-validate`, `terminology-validate` and
`bug-reports-validate`; the tags `keiro-0.27.0.0` and `<package>-0.27.0.0`.

Prerequisites declared by the parent MasterPlan: M1 to M5 have none. M6 requires plans 357,
358, 361 and 362 to be Complete, takes the preflight definition (SQL and `keiro-ops`
command) from plan 361 verbatim and the migration `0034` lock wording from plan 362, and
should use plan 364's changelog check if it exists. Plans 359 and 360, when they land after
this plan, update the reference subsections and changelog entries for what they remove.
