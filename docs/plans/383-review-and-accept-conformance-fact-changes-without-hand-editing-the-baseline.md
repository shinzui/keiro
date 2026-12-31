---
id: 383
slug: review-and-accept-conformance-fact-changes-without-hand-editing-the-baseline
title: "Review and accept conformance fact changes without hand-editing the baseline"
kind: exec-plan
created_at: 2026-12-31T05:29:55Z
intention: "intention_01mb593e3pe2j87kv02x1arbwt"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-31T05:29:55Z
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-31T05:51:40Z
      mode: "implement"
      note: "Implement grouped diagnostics, reviewed literal edits and the service upgrade proof."
---

# Review and accept conformance fact changes without hand-editing the baseline

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).
Implement this plan from its first milestone to its last without stopping for confirmation
between milestones. Pause only for something that needs the user's judgment, such as a
material deviation from this plan.


## Purpose / Big Picture

When one more aggregate uses a shared type, a service owner should see which
consequences and paths changed for that declaration in one place. After reviewing
the failing conformance test, the owner can run one explicit
`keiro-dsl accept-conformance` command, inspect a focused diff of the existing
Haskell file, and rerun the test. A second acceptance does no work. Scaffolding
and running tests always leave an existing baseline alone.

This implements [IR-79](../improvement-requests/accept-reviewed-conformance-fact-changes-without-hand-editing-the-baseline.md).
The request is valid against Keiro at `b79aaec0`. Its problem is the volume of
repeated evidence a reviewer must read and edit. Keep every existing comparison
and make the report and the edit manageable.


## Progress

- [x] 2026-12-31 UTC. M1. A compiled generated runner shows one precise change per mapped declaration and still fails on every unequal fact. The focused test compiled the emitted Main with only base and ran the differential cases (1 example, 0 failures). Corpus regeneration changed only Main, the historical blob stayed identical and the default workspace target passed before and after.
- [x] 2026-12-31 UTC. M2. A separate command updates just the reviewed literal facts in an existing application module and refuses unsafe edits without writing. All five focused examples passed, including CLI byte comparisons, unchanged timestamps and refusal cases. Help lists the input, output root, overrides and ownership limit.
- [x] 2026-12-31 UTC. M3. The locked proof passed all five criteria, including both release inputs, both runner modes and the restored service. All 36 DSL suites passed (1,076 examples in the main suite, zero failures). The corpus, API boundary, ADR, user documentation and strict request checks passed. The guides, changelog, ADR-20 and IR-79 record the workflow and evidence.


## Surprises & Discoveries

2026-12-31 UTC. Recounting the unique key/value pairs from the history behind
`mori://shinzui/daidokoro/okf/friction-log/concepts/FRIC-4` confirmed all three
reported changes. The additions, modifications and removals were 4/24/0,
72/344/0 and 44/72/0. The final 1,524,465-byte file contains 704 keys and 85
distinct values. Eight paths contain escaped quotes and the list uses trailing
commas between rows. A parser tied to the generator's leading commas or to
unescaped quotes would miss real data. A second consumer needed to retain a
review header in `mori://shinzui/mori/okf/friction-log/concepts/FRIC-81`.

For the Producer change, six declarations account for the 344 modified rows.
Running the checked-in 0.29.0.0 fixture runner in the Nix shell with the two
historical lists as expected and actual and empty check actions reproduced
the following. This isolated the comparator, without building the downstream
application.

```text
exit 1    FAIL 416    PASS 244    stdout 2070212 bytes    longest line 6944 bytes
```

The local tags `keiro-dsl-0.28.0.0` and `keiro-dsl-0.29.0.0` and the planning
revision have identical definitions of `mappedSurfaceFactValues` and
`renderExpectations`. They also share the workspace proof's Expectations blob
`485810c3fb821ab5a87cece28d9c77a035c70af3`. One frozen input can cover both
releases. Comparing source alone does not establish that an upgrade passes.


## Decision Log

2026-12-31 UTC. Keep the existing per-path list and group only diagnostics.
The list already records every association and works with both releases.
A new persisted representation would force a broad first diff. Changes to a
shared set will still touch all affected values in Git, but unrelated rows
must stay byte-identical.

2026-12-31 UTC. Keep the generated test read-only. Put the single write operation
in the DSL executable, where service validation, package identity and file
operations already live. Accept all differences for one service together.
Use the same checked facts as the first scaffold and require up-to-date generated
fact sources. Never infer intent by scraping console output.

2026-12-31 UTC. Support edits to the literal list form, including the two observed
comma styles. Applications can still implement the Haskell binding with arbitrary
code and run conformance normally. If an edit cannot preserve the owner's text,
the command must explain why it refused. There is no destructive fallback.


## Outcomes & Retrospective


The generated runner now reports one declaration change while the test still
compares each path and its exact value. The locked service proof ran against
193 external units matching the active plan. The historical module passed
unchanged and explicit acceptance left it untouched. The original workflow
diagnostic survived. Wrong consumer, stale key and operation-only mutations
failed at runtime.

Adding Gamma to 17 paths produced one group with two new consequences and
eight paths under both scaffold modes. Full mode retained its independent
witness failures. Acceptance produced the exact expected Git diff, changing
17 values and adding eight rows. The rebuilt service passed and a second
acceptance preserved the modification time. Reversing the change reported
both removals and all eight retired paths. Reverse acceptance recovered the
original bytes and the restored fixture passed. This implements IR-79 in the
working repository. No release or downstream migration was performed.

[FRIC-1](../friction-log/1-existing-request-diagnostics-obscure-the-native-validation-result.md)
remains logged. Native Mori validation reported the same missing
`supersededBy` on IR-5 and unresolved origin on IR-41 before and after the
IR-79 update. Repair those records separately. Strict OKF validation passed
for all 79 requests.
[FRIC-2](../friction-log/2-the-remote-friction-profile-failed-to-load-at-bootstrap.md)
was resolved by pinning the published profile using the verified tag after
the remote registry failed to load. Strict validation passed for both entries.

## Context and Orientation

A fact is a pair of strings with a unique key and an exact value. The baseline
is the application's list of expected pairs. A mapped declaration names an
application type in the service specification. A consumer is a component such
as an aggregate that uses the type. A path records one such use, including any
nested fields. A consequence records what that use affects, for example which
aggregate must build or read stored snapshots.

[Plan 227](227-extend-semantic-impact-conformance-and-evolution-reporting-to-every-mapped-surface.md)
established the evidence in `keiro-dsl/src/Keiro/Dsl/SemanticImpact.hs`.
`mappedSurfaceFactValues` produces a key of the form
`mapped-surface/<surface>/<consumer>/<declaration>/<complete path>`.
Each value repeats the declaration's comma-separated consequence identities in
their established order. Some paths also carry `;projection-operation:` followed
by information about that specific projection. In
`keiro-dsl/src/Keiro/Dsl/TypeGraph.hs`, `projectionOperationalIdentities`
includes semicolons and comma-separated targets and readers inside that suffix.
Losing the suffix, the consumer or part of the path loses evidence.

[Plan 188](188-generate-one-runnable-conformance-package-per-keiro-dsl-service.md)
established one test package for a configured service.
`keiro-dsl/src/Keiro/Dsl/ServiceHarness.hs` supplies
`serviceConformanceFactValues` for initial expectations and generates the
runtime facade, the single module that gives the runner its actual facts and
check actions. The facade embeds mapped facts and reads process, router and
workflow facts from generated modules. Executable assertions and the extra
behavior checks from [Plan 337](337-gate-all-behavior-witnesses-through-generated-service-conformance.md)
are separate from these facts.

In `keiro-dsl/src/Keiro/Dsl/ConformancePackage.hs`, `planConformancePackage`
sorts initial facts and marks `src/KeiroConformance/Expectations.hs` within the
package as `HoleStub`, meaning create only when absent. `writeConformanceFile`
skips an existing stub even when a caller forces generated files to be
overwritten. `compareConformanceFacts` is the library comparison. The compiled
test runs its own `compareFacts` emitted by `renderMain`. Today `renderFact`
prints both full strings for every mismatch. Changing the library comparison
alone would have no effect on users.

[ADR-20](../adr/0020-service-conformance-packages-import-one-runtime-owned-facade.md)
preserves the single runtime facade, application ownership and separate behavior
gate. [ADR-15](../adr/0015-workspace-scaffold-history-is-workspace-keyed-with-attributable-adoption.md)
keeps workspace and standalone output identities distinct and requires checking
ownership before writes. [ADR-72](../adr/0072-the-keiro-dsl-library-is-a-named-module-list-and-scaffold-ledgers-are-a-frozen-row-contract.md)
keeps generation behind the CLI and fixes the ledger format. No new ledger rows
or public library modules are needed. [ADR-19](../adr/0019-generated-haskell-has-an-explicit-edition-and-local-extension-contract.md)
requires generated Haskell to compile with its declared defaults.
[ADR-67](../adr/0067-conformance-build-state-lives-in-locked-configuration-keyed-workspaces-and-buck2-stays-an-optional-pilot.md)
places the repository integration test in a locked disposable copy with reusable
build state. Rerun the assertions on every invocation.


## Plan of Work

### M1. Show the change once and keep the exact verdict

Change the Haskell emitted by `renderMain` in
`keiro-dsl/src/Keiro/Dsl/ConformancePackage.hs`. Leave duplicate detection,
the union of keys, literal value equality and `factFailed` in charge of the
exit code. Derive diagnostics from both validated inventories and the resulting
matches, mismatches, missing and unexpected rows. A missing actual is a removal.
An unexpected actual is an addition. Retain existing output for ordinary facts,
including the exact workflow failure required by
`scripts/check-service-package-mutation.py`. Keep successful runs and the
order of checks in both runner modes stable.

For a failing mapped declaration, collect all its rows on each side, including
matches. Split only the first four slashes of the key and split off the first
operation marker before decoding consequences. Group by declaration identity.
On each side require one consistent consequence sequence across that declaration's
paths. Show the added and removed consequences once, then added and removed
paths with surface and typed consumer. Retain operations for added and removed
paths and show old and new operations for a retained path whose suffix changed.
Handle entirely new and retired declarations using an empty opposite side.
Use deterministic ordering. Suppress unchanged paths and repeated values in
the affected group. A count can account for retained paths whose sole change
is the shared set.

A wrong path owner must appear as distinct removal and addition even when
the consequence sets are equal. If a row is malformed, a shared set is
inconsistent, tokens repeat, or sequence differences cannot be explained by
the displayed changes, include exact failing keys and old/new evidence for
the unexplained rows. Never collapse a nonempty failure into an empty report.
Prefer a single exact exception for a damaged row when its peers agree.
Keep the runner compatible with just `base` and its configured runtime.

Exercise the emitted code early in `keiro-dsl/test/Main.hs` under a new
`IR-79` group. Use a temporary generated package with a small facade supplying
controlled facts and successful checks. Compile and run its actual Main with
the declared language defaults, reusing the no-aggregate runner test pattern.
Compare its verdict to `compareConformanceFacts`. Cover repeated paths, different
declarations with identical values, shuffled input, path-only and operation-only
changes, bad associations, inconsistent values, duplicate keys on either side,
a stale ordinary key and order-only drift. Confirm the focused command below
runs these cases. Regenerate the tracked runner with the corpus tool. The
unchanged workspace target must still pass.


### M2. Accept a reviewed change without replacing the module

Add `accept-conformance` to `Command`, `commands` and `run` in
`keiro-dsl/app/Main.hs`. Reuse the standalone and workspace scaffold input
paths for parsing, validation and context, including `--module-root`,
`--collocate` and `--runtime-package` overrides. Resolve the same service
key and runtime package as `keiro-dsl/src/Keiro/Dsl/ScaffoldRun.hs` and
`keiro-dsl/src/Keiro/Dsl/WorkspaceScaffold.hs`. Reuse their pure plans and
`planConformancePackage`. Never call either scaffold writer. Reject composition
files, invalid input, missing effective runtime configuration and scaffold-only
overwrite flags.

Resolve the package under the supplied `--out` via `conformancePackageDirectory`.
Require an existing `keiro-dsl-conformance-ledger.txt` parsed by
`parseConformancePackageRecord` with matching service key, runtime package,
facade and create-once expectations entry. Derive the fixed module path from
the plan. Refuse missing files, a symlink target or a path escaping the
selected output tree. Compare the on-disk generated facade and its generated
fact-producing modules with the planned output. If stale, tell the caller
to scaffold and review the test again. Neither generating a new baseline nor
fixing stale output is part of this command.

Put the edit logic in a private library module
`keiro-dsl/src/Keiro/Dsl/ConformanceExpectations.hs`, listed under the library's
`other-modules` in `keiro-dsl/keiro-dsl.cabal`. Expose the operation to the
executable through the existing internal `Keiro.Dsl.ConformancePackage` module.
Read the file strictly as UTF-8. Locate exactly one top-level
`expectedServiceConformanceFacts` definition in the expected module. Recognize
the generated empty list and lists of literal Haskell string pairs with leading
or trailing separators. Use a lexical scan that respects comments and string
escapes and retains source spans. Decode Haskell literals with the language's
string reader and emit new ones with the same `show` convention as
`renderExpectations`. Do not evaluate application code. Refuse ambiguous
bindings, computed expressions, partial parses and duplicate keys. A comment
that resembles a binding is never a target.

Compare the decoded pairs with `serviceConformanceFactValues` using
`compareConformanceFacts`. Preserve the header, signature, other declarations,
comments, line endings, unchanged literals and relative order of surviving rows.
Replace only changed value tokens. Delete retired pairs and insert additions in
key order into sorted lists, keeping existing order and appending sorted additions
for unsorted lists. Use the local separator style and change only necessary
punctuation, including first, last and empty list transitions. Preserve comments
or refuse a splice that would discard or misattach one. Reparse the candidate
and require exact equality to the unique intended map before replacing anything.

On equality report `unchanged` and return before opening for write. Otherwise
prepare a sibling temporary file, retain permissions, close it, check the original
bytes are still the ones read, then atomically rename it into place. Clean up
on failure. Report the path and separate counts for added, changed and removed
facts. Test through the CLI in `keiro-dsl/test/Main.hs` with temporary standalone
and workspace outputs. Include quoted union arms, Unicode, backslashes, commas
inside values, CRLF, application comments, a footer, empty lists, noncanonical
row order and both separator layouts. Assert exact resulting bytes, an unchanged
second-run modification time and no other tree changes. Include negative tests
for unsafe input, stale generation, ambiguous ownership and duplicate facts.
The focused test command must pass before the full service proof.


### M3. Prove the upgrade and review cycle on a built service

Extend `scripts/check-service-package-mutation.py` in its existing locked
workspace. Keep the original workflow-name mutation, exact failure line,
external-unit check and final restored pass. Use `Proof.restore` between cases
and in cleanup. Keep extra generated files in a proof-owned copy and reconcile
its module list from the generated Cabal fragment, including new private modules.
Do not rely on synchronizing a manifest to delete files it never owned.

For AC-5, retain the following file as the shared historical input. Assert
the frozen bytes before starting, scaffold the unchanged workspace with
the candidate, compile and run the default target, then require an explicit
acceptance to report unchanged. The test must run from the checkout without
fetching tags or producing expectations from the candidate.

```text
keiro-dsl/test/conformance-service-package/runtime/src/keiro-dsl-conformance.workspace.workspace-proof/src/KeiroConformance/Expectations.hs
```

For the shared-type case, copy `keiro-dsl/test/conformance-service-package/`
including its hand-owned runtime support. In the copy add eight register
lines under the empty `regs` in each of
`keiro-dsl/test/conformance-service-package/domain/alpha.keiro` and
`keiro-dsl/test/conformance-service-package/domain/beta.keiro`. Use
`    slot1 PropertyValues = initial` through `slot8`.
`keiro-dsl/test/conformance-service-package/domain/assignment.keiro` already
declares this type and uses it in one register. Establish the initial
17-path list by first scaffolding to a fresh temporary output and copying
only that initial module into the test copy. Add a distinctive review header
and footer and require a passing default run before the mutation.

Copy the modified Beta source to `domain/gamma.keiro` in that workspace,
substitute Gamma for Beta throughout and append `spec domain/gamma.keiro` to
`keiro-dsl/test/conformance-service-package/service.keiro-workspace` in
the copy. Scaffolding to two fresh outputs during planning confirmed 17 and
25 mapped rows respectively. For this proof, scaffold over the accepted
copy normally and then with `--force-generated-overwrite`. Add the Gamma
modules listed by `keiro-dsl-cabal-fragment.workspace.workspace-proof.txt`
under `other-modules` in the copy of
`keiro-dsl/test/conformance-service-package/runtime/keiro-dsl-conformance-service-runtime.cabal`.
Keep its hand-owned support modules. Run the generated test after each scaffold
and verify the failures and file contents below. Run acceptance, test, and
accept again. Run the reverse mutation as a removal test. A compilation error
never counts as a successful negative case.

Document the review, command, diff, rerun and manual fallback in
`docs/user/keiro-dsl-workspaces-and-generated-code.md` and
`agents/skills/keiro-dsl-authoring/LOOP.md`. Add an unreleased entry to
`keiro-dsl/CHANGELOG.md`. Amend ADR-20 at the linked path to include mapped
facts and explain the explicit, narrowly scoped exception to ownership.
Preserve its handle. Check `mori show --full` and read and type-check
`docs/adr/profile.dhall` before editing. Update timestamps and the respective
`docs/adr/log.md` and `docs/user/log.md` with `okf log add`.
After verifying all five criteria, record the resolution and plan link in
IR-79 and `docs/improvement-requests/log.md`, following the local profile
`mori/improvement-requests-profile.dhall`. Preserve the original evidence and
distinguish implementation from release.


## Concrete Steps

Run all commands from the Keiro repository root. Before changing code confirm
Z3 reports its version and the original default package passes. The last
command prints the same blob ID noted above for each local release tag.

```bash
nix develop -c z3 --version
nix develop -c cabal test keiro-workspace-proof-conformance --test-show-details=direct
baseline=keiro-dsl/test/conformance-service-package/runtime/src/keiro-dsl-conformance.workspace.workspace-proof/src/KeiroConformance/Expectations.hs
git rev-parse "keiro-dsl-0.28.0.0:$baseline" "keiro-dsl-0.29.0.0:$baseline"
```

For M1 run corpus regeneration after changing the emitter. Inspect the diff
for the generated Main and confirm the historical module has no diff. Run
the focused tests after M1 and again after M2. Require a nonempty selection
with zero failures. The help command after M2 must name the input, output
root and ownership limits.

```bash
nix develop -c just corpus-regen
git diff --stat -- keiro-dsl/test
git diff --exit-code HEAD -- "$baseline"
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-show-details=direct --test-options='--match IR-79'
nix develop -c cabal test keiro-workspace-proof-conformance --test-show-details=direct
nix develop -c cabal run -v0 keiro-dsl:exe:keiro-dsl -- accept-conformance --help
```

The M3 proof must exercise the following user sequence. These are the commands
from the root of the disposable service copy in the Nix shell, with `dsl`
set to the absolute executable resolved by `resolve_dsl_executable` and
`project` and `build` set to the proof's absolute project file and build
directory. The proof prepares Gamma and the runtime inventory as described
above. The first test is expected to fail. Review the complete report before
running the command that writes. In an application, repeat the review if
any inputs change.

```bash
"$dsl" scaffold service.keiro-workspace --out runtime/src
cabal test --project-file="$project" --builddir="$build" --test-show-details=direct keiro-workspace-proof-conformance
"$dsl" accept-conformance service.keiro-workspace --out runtime/src
cabal test --project-file="$project" --builddir="$build" --test-show-details=direct keiro-workspace-proof-conformance
"$dsl" accept-conformance service.keiro-workspace --out runtime/src
```

Run the repository proof and final checks back at the Keiro root. The proof
must report the expected runtime failures, accepted pass, no-op and restored
pass. The suites and policy checks must exit zero. Check the Z3 version
again if entering a different shell.

```bash
nix develop -c just service-package-proof
nix develop -c cabal test keiro-dsl:tests --test-show-details=direct
nix develop -c just conformance-corpus-policy dsl-api-boundaries adr-validate user-documentation-validate
nix develop -c okf validate docs/improvement-requests --strict --profile mori/improvement-requests-profile.dhall --profile-enforce --log-enforce
nix develop -c mori improvement-requests validate --path .
nix develop -c git diff --check
```

At planning time strict OKF validation passed for 79 requests. Native Mori
validation reported an absent `supersededBy` on IR-5 and an unresolved origin
on IR-41. Record any remaining unrelated diagnostics separately. Require no
IR-79 errors or new failures and leave other requests untouched.


## Validation and Acceptance

For AC-1 the shared-type run must exit nonzero with one group like the
following excerpt. Assert both consequences appear once, every Gamma path
appears once, and unchanged consequences such as `consumer-build:Alpha`
are absent. The excerpt shows the first of eight paths.

```text
FAIL  mapped-surface/PropertyValues
  + consequence consumer-build:Gamma
  + consequence snapshot-hydration:Gamma
  + path snapshot-register/Gamma/Gamma register slot1 : PropertyValues
```

For AC-2 compare the module before and after acceptance by key and by source
bytes. Require 8 additions, 17 changed values, no removals and no unrelated
diff. Compare a saved copy with the result using `git diff --no-index` in
the proof workspace, where exit 1 means differences. The owner header,
footer, unrelated rows, witnesses, generated files and ledgers survive.
The rebuilt default test exits zero. A second acceptance exits zero with
`unchanged`, identical bytes and unchanged modification time.

For AC-3 check the baseline bytes after each ordinary scaffold, forced scaffold
and failed test. Neither runner mode can accept. The committed fixture's
full mode already reports missing or stale Alpha witnesses and a pending Beta
witness. Preserve those failures and require the expected fact diagnostics
independently of behavior results.

For AC-4 reverse the addition and require the two removed consequences and
eight removed paths. In independent copies change only the consumer component
of one key, retain an obsolete key, and change only a projection operation.
Each test must fail and identify the affected key or full path. A duplicate
on either side and a single corrupted shared value must still fail. For AC-5
the unchanged historical input passes without a write, conversion or review.
Keep the proof local to Keiro. No downstream checkout is required.


## Idempotence and Recovery

Run mutations only in test-owned copies. Restore the fixture in a finally
block, including after interrupted acceptance, and verify the original pass
on the next invocation. Reuse compiled state only. If generated sources
are stale, scaffold again, reconcile the runtime module inventory and review
the new failure before retrying. If an application uses an unsupported
definition, preserve it and point to manual review. Never remove the
baseline to obtain a passing test. To undo a mistaken acceptance restore
only the affected changes from the saved pre-acceptance file or selected
version-control hunks, keeping any prior application edits.


## Interfaces and Dependencies

The new public interface is the following standalone or workspace command.
It accepts the complete current service fact delta, with no separate output
file, interactive prompt or implicit invocation.

```text
keiro-dsl accept-conformance FILE --out DIR [--runtime-package PACKAGE] [--module-root PREFIX] [--collocate]
```

Return success for an applied update or an exact no-op and nonzero with a
specific diagnostic on refusal. Keep `serviceConformanceFactValues` at
`CheckedService -> [(Text, Text)]` and both generated bindings at
`[(String, String)]`. Use the existing DSL library dependencies for parsing
and file operations. The generated package retains its existing Cabal
dependencies and the runtime library still exposes only the facade for
conformance. No new package pins, language changes, database work or
cross-repository implementation are required.
