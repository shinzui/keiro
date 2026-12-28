---
id: 346
slug: evaluate-adopting-heni-for-keiro-dsl-mutation-testing
title: "Evaluate adopting heni for keiro-dsl mutation testing"
kind: exec-plan
created_at: 2026-11-18T17:46:25Z
intention: "intention_01m7qw8mereb084cd8yhvnz7zg"
provenance:
  created_by:
    model: "claude-opus-5-5"
    harness: "claude-code"
    at: 2026-11-18T17:46:25Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:47:57Z
      verdict: "changes-requested"
      note: "Original plan misstates gate coverage, stale-run status and control support, drops compound witnesses and risks overwriting local changes."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:47:57Z
      mode: "update"
      note: "Refresh the released CLI, proof inventory, exact evidence, focused workflow, cost gates, Heni gaps and safe recovery."
---

# Evaluate adopting heni for keiro-dsl mutation testing


This is a deferred evaluation. Keep Progress, Surprises & Discoveries, Decision Log
and Outcomes & Retrospective current. No dependency or gate change has been approved.


## Purpose / Big Picture


A contributor should be able to find a deliberate fault by name, check that the edit
still applies, rerun just that fault and see why it failed. A release reviewer needs
the complete set of proofs, including the checks that are supposed to stay green.
Evaluate Heni for both jobs without weakening either verification gate.

[Plan 337](337-gate-all-behavior-witnesses-through-generated-service-conformance.md)
found that a generator refactor had made an edit silently change nothing. A successful
substitution command alone says nothing about whether the test saw the fault. Keep
the existing scripts authoritative until a side-by-side comparison proves equivalent
or stronger evidence at acceptable cost. If Heni falls short, close the same stale-edit
gap in the retained scripts.


## Progress


- [ ] Milestone 0. A reproducible development-shell route and separate timing budgets for verification and release are recorded, or a stop decision is documented.
- [ ] Milestone 1. The release-only behavior proof and a normal verification proof establish evidence parity, isolation, focused feedback and measured cost, or document why the trial stopped.
- [ ] Milestone 2. Each adopted pilot runs in its original gate with full coverage, reproducible reports and passing regression checks.
- [ ] Milestone 3. Equivalent replacements or checked, retained proofs cover all 19 original scripts. Both gate inventories and any retained proofs have been exercised.


## Surprises & Discoveries


On 2026-12-27 at Keiro `42db3394`, all 19 tracked mutation scripts were reachable
from verification or release. [Plan 364](364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md)
records historical warm runs of 708 seconds for mapped-surface and 270 seconds for
behavior-complete. The owner deliberately reserved both for release. These times
explain the split and are too old to serve as paired measurements.

Hackage lists both packages at `0.1.0.0`. The annotated upstream tag `v0.1.0.0`
peels to `3a7978d2e67bf78a8137658f8c27bac93ffc5eaf`. The local README and Mori
registration still say unreleased. Keiro's Nix shell saw the Cabal index entry
but supplied no `heni` executable. An offline build of the tag in a temporary
directory succeeded in that shell. With a private copy of the actual
`keiro-dsl/src/Keiro/Dsl/Scaffold.hs` and deliberately successful stand-in commands,
the released CLI gave these results. They exercise classification only.

```text
current edge-index anchor     check 0   applicable
unchallenged edit             run   1   Survived
obsolete layoutOutgoingIndex  check 2   replacement anchor count did not match
obsolete layoutOutgoingIndex  run   1   InvalidMutation
control with an edit          check 2   controls must explicitly leave source unchanged
```

In a separate applicability-only probe, replaying the original sed and Perl edits
against archived inputs produced 14 literal replacements with identical byte diffs.
One serial `heni check` took 26.369 seconds on `cabal.project` plus its package
trees (8,008 files including the temporary manifest), versus 0.066 seconds with
`sourcePolicy.includes` restricted to the four edited files. Both found all 14
applicable. These are single observations with placeholder commands, no Keiro
compilation or test execution. A narrow check can shorten the editing loop.
It cannot establish build completeness or justify a gate change.


## Decision Log


2026-11-18 — Start with behavior-complete because it covers hand-written witnesses,
generated modules and generator source, including the stale edit found in Plan 337.
Keep a guarded shell fallback. At the time, Heni's release and rebuild cost were unknown.

2026-12-27 — Also sample the eight initial-hole cases before deciding on ordinary
verification. A release-only workload cannot establish the cost or witness requirements
of the normal gate. Keep both pilots additive and retain each original proof until
its own evidence and budget pass. A failed prerequisite goes directly to Milestone 3.

2026-12-27 — Separate local selection from gate execution. A developer may request
one case. Gate recipes always invoke the whole family and its companion checks.
Prefer a small Keiro evidence reader and existing build tools. A new build cache or
weaker witness to make adoption affordable would invalidate the comparison.


## Outcomes & Retrospective


The review confirmed CLI behavior and edit applicability. Full Keiro execution
under Heni, timing budgets, the dependency route and adoption remain open.


## Context and Orientation


A *mutation* is an intentional change to source bytes. The *baseline* is the same
build and test against unchanged inputs. A *witness* is the specific evidence that
the intended fault caused the observed failure. A Heni *manifest* is a versioned JSON
file declaring commands, edits and expectations. A *campaign* executes selected cases.
A semantic case is `caught` only after a green baseline, a checked edit, a successful
candidate build and the required test failure. A passing candidate `survived`.
An inapplicable edit is an `invalid-mutation`. Neither a broken build nor a failed
baseline proves a test detected a semantic fault.

### Current proof inventory


`Justfile` runs `just verify` under the workspace lock in `scripts/release_workflow.py`.
The release correctness stage runs `_release-verify`, which includes `_verify` and
`release-falsification-proofs`. Preserve these boundaries and the existing lock.
The following counts cover only `keiro-dsl/test/*-mutation-test.sh`.

| Entry point | Mutation scripts | Other work to preserve |
| --- | ---: | --- |
| `dsl-falsification-proofs` in `_verify` | 12 | `keiro-dsl/test/diff-test.sh`, timing and clean-tree checks in `scripts/run-falsification-proofs.sh` |
| `initial-hole-proof`, `process-reaction-proof`, `mapped-register-construction-proof`, `mapped-structural-enum-equality-proof`, `natural-wrapper-writes-proof` in `_verify` | 5 | `keiro-dsl/test/process-hydration-test.sh` in the reaction recipe |
| `release-falsification-proofs` | 2 | Mapped-surface and behavior-complete run only at release, with the same timing and cleanliness checks |

Keep unrelated proofs such as `service-package-proof` and `consumer-enum-literal-proof`
intact. Inventory by original path, recipe, case, expected stage, evidence and postconditions
before changing any caller. Some scripts already check counts or digests, and
`keiro-dsl/test/natural-wrapper-writes-mutation-test.sh` already tests private copies
using Cabal's selected package IDs. Preserve stronger existing protections.

[ADR-17](../adr/0017-aggregate-transitions-have-explicit-generated-or-hole-behavior-ownership.md)
requires finite behavior evidence, ownership boundaries and current source positions.
[ADR-67](../adr/0067-conformance-build-state-lives-in-locked-configuration-keyed-workspaces-and-buck2-stays-an-optional-pilot.md)
permits reusing compilation in locked, configuration-specific workspaces while rerunning
assertions. Cabal remains authoritative. Coordinate shared case definitions with
[Plan 381](381-reuse-buck2-builds-for-dsl-conformance-and-mutation-proofs.md) if it
lands. Buck2 remains optional.

### Heni features and gaps


The released CLI already provides exact replacement counts, ordered edits, isolated
copies, `list`, `check`, `run --case`, `run --tag`, `--jobs`, machine-readable reports and
structured named-test evidence. The requests below are ranked by impact on Keiro.
At each trial, check which features the chosen release actually exposes. Keep the
fallback for each gap until its replacement passes the same negative controls.

1. **Incremental Cabal builds per worker.** The manifest cannot retain compiled
   products. The Haskell build-reuse API covers candidates with a consumer verifier,
   while baselines use fresh copies. Campaign-local `baselineReuse` compares the
   expectation and selector as well as the commands and snapshot. Distinct witnesses
   can therefore require distinct baselines. See
   `mori://shinzui/heni/okf/improvement-requests/concepts/IR-1` and
   `mori://shinzui/heni/plans/10-reuse-incremental-cabal-builds-across-worker-baselines-and-candidates`.
   Both exist in the producer checkout but the local registry could not resolve them
   at review. The proposed provider targets at most one cold build per worker
   under a stable build configuration, restoring inputs and testing every selector.
   Recheck delivery before use. A successful build receipt alone cannot prove correct
   incremental invalidation.
2. **Compound diagnostic evidence.** Version 1 `diagnostic` accepts one literal
   `outputContains` and an exact exit code. A portable way to require several rows
   together or match fields in the same JSON failure would remove most Keiro glue.
   It must reject an unrelated failure that happens to mention the code. Until then
   use the checked reader in Milestone 1 or retain the script. Track this in
   `mori://shinzui/heni/okf/improvement-requests/concepts/IR-2`.
3. **An edited case expected to pass.** A `control` has no edits. An explicit
   changed-input success expectation with its own count, confirmed edit and
   successful execution would fit the obsolete-hook proof. Keep it separate from
   mutation detections and survivors. Track this in
   `mori://shinzui/heni/okf/improvement-requests/concepts/IR-3`.
4. **Focused applicability checks.** Only `run` accepts case and tag filters.
   Extending `check` with the same selection rules and explicit selected IDs would
   avoid staging unrelated cases. Separately measure the cost of copying the
   source tree. The 26.369 s and 0.066 s observations varied the input files,
   keeping all 14 cases selected. Never substitute a filtered check for executing
   a complete gate. Track this in
   `mori://shinzui/heni/okf/improvement-requests/concepts/IR-4`.


## Plan of Work


### Milestone 0. Confirm the route and cost limits


Recheck both Hackage results and the peeled tag with the commands below. Prefer the
released CLI as development tooling through `haskellProject.extraDevPackages` in
`flake.module.nix`. Confirm the locked package set actually supplies the executable
and its matching library before choosing an expression. Record the exact source,
version, lock identity and the owner's choice of dependency route. If unavailable,
use an isolated build of the verified tag for the trial only. Do not introduce an
unreleased pin or a developer-specific path into verification.

Agree separate limits for added wall time in `_verify` and the two additional release
proofs before comparing runners. Propose no increase in median warm time for each
group and record cold-start tolerance separately. Keep the original gates if a
trade-off remains unresolved. This milestone ends with a reproducible shell
`heni --version` and recorded limits, or a documented reason to take the fallback.

### Milestone 1. Prototype the smallest representative paths first


Use `keiro-dsl/test/mutations/behavior-complete.heni.json` and
`keiro-dsl/test/mutations/history-dependent-holes.heni.json`. Start with one
missing witness, one located failure, the generator edit and one initial-hole
failure. Prove the real build, command selection, evidence and time per case before
expanding. Stop early if the measured work already exceeds the agreed budget and
there is no verified optimization. Record incomplete measurements as such.

Set `schemaVersion` to 1 and `sourceRoot` to `../../..` from these manifest locations.
Use repository-relative targets. Include `cabal.project`, all package trees it names,
the evidence reader and every other actual build input. Preserve `+werror-generated`
and the effective project configuration. Check for local overrides before claiming
parity. Avoid capturing `db/`, `dist-conformance/`, editor symlinks and previous
reports. Heni reads dirty and untracked files in selected paths and rejects links.
Do not rely on Git ignores for isolation. Run from a stable source snapshot.

Give each case a stable ID, a short description and a family tag. Convert edits to
literal replacements with exact counts. Use surrounding lines to identify a single
site. In particular, the original Perl substitution changes only the first
`amount = d.amount` in the transducer. Compare the actual changed bytes with the
script's edit in a private copy, including both sides of the sibling-key swap.
Heni's edit list is ordered and must produce a net change.

Declare separate build and test commands as literal argument arrays. Build only
the relevant Cabal component, then execute its test with the original flags and
working directory. Measure a cold run and set explicit per-command timeouts and
log limits. The default 30 seconds can be shorter than a single build. Preserve
raw output for diagnosis.

**Behavior-complete.** Translate the 13 `expect_red` calls in
`keiro-dsl/test/behavior-complete-mutation-test.sh` and its one
`expect_focused_test_red` call. Keep the following evidence distinct.

- The report comes from `keiro-dsl/test/conformance-aggregates-language6/Main.hs`
  dispatching to `keiro-dsl/test/conformance-aggregates-language6/behavior-complete/BehaviorOwnershipProof.hs`.
  Verify the baseline has 19 filled, 17 verified and two unverified obligations.
  For the two missing cases require the exact singleton `missing` array from the
  script. For the other 11 require the exact `failed[].code` and the fixture's
  file, line and column in that same entry's `subject`. Match the intended key
  where the code repeats. A substring match could mistake `replay-edge-attribution`
  for `edge-attribution`.
- Name the generator case `edge-index`. Set `let edgeIndex = (.outgoingIndex) entry`
  to `let edgeIndex = 0` in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`. Require the
  single matching example in `keiro-dsl/test/Main.hs` to execute and fail on the
  generated transition index. The old helper accepts any nonzero exit. Capture the
  actual assertion before encoding it. Reject a failed build, zero examples, a
  different assertion or an unrelated test failure.
- Preserve the additional green path as a separate companion in a disposable copy.
  Run the unchanged report, scaffold the original fixture into the original output
  location inside that copy, require the warning naming
  `Journey.Holes.transition1EmptyStartOutput1Started`, check the edit that makes
  the obsolete hook throw, then require the report still passes. Restore every
  target including the ledger and rerun the pristine report after the family.
  Verify generated input parity after scaffolding. A difference must be explained
  and reproduced before running the 14 cases against a different snapshot.

**Initial-hole.** Port all eight edits from
`keiro-dsl/test/history-dependent-holes-mutation-test.sh` using
`keiro-dsl:test:keiro-dsl-conformance-history-dependent-holes`. Preserve its baseline
and generated Touch probe, both named ClearProperty failure rows, the correct
`filled` or `verified` suffix, each applicable extra diagnostic and the restored pass.
The case named `stale` deliberately introduces a stale behavior key and must be
caught. A stale replacement anchor is a separate invalid edit.

**Evidence reader.** Where one literal is insufficient, add
`scripts/check-mutation-witness.py` as the test command. Use a single per-case
definition for the selector and expected evidence. The reader invokes the real
test, prints its output, validates the report schema or named rows, and emits a
reserved case-specific marker on a separate line only on a complete match with
the expected child status. Configure Heni to require that marker and exit 1.
A valid passing test returns zero, including on the unchanged baseline. Missing
execution, malformed evidence, a marker already present in child output or a
different failure exits with a distinct error and no success marker. Keep process
errors visible. Test those paths in `scripts/tests/test_mutation_witness.py`. Use
structured Hspec evidence if needed to establish actual execution. Retain Bash if
the reader would become a second mutation runner.

**Developer workflow.** Document the commands below in
`docs/corpus/keiro-dsl-corpus.md` upon adoption. List IDs without running tests,
show how to check anchors and rerun a single case, and print the failing ID,
stage, expected and observed evidence, report location and copyable rerun command.
Give each invocation a new directory. Avoid automatically running a full `check`
before every focused `run`. If the measured copy cost warrants it, derive a
temporary check-only manifest beside the original with `sourcePolicy.includes`
limited to every declared replacement target. Use only for literal edits with
known complete targets. Fall back to the full check otherwise. Mark this result
as applicability only and never use the reduced manifest for `run`.

**Performance decision.** Compare old and new on the same revision and machine
inside one Nix shell. Use separate private checkouts with identical tool versions,
Cabal store conditions, flags and total job limits. Alternate order. Record a cold
run with empty project build state and at least three consecutive warm runs per
implementation without clearing its private state. Report individual times, median
and range. A repeated fresh Heni workspace still starts without local objects.
Time one focused rerun, both complete families including companions, and separately
report the affected ordinary and release-only recipe totals. Keep setup, source
capture, baseline, candidate build, test and cleanup costs visible where observable.
Count actual builds and baseline hits from logs. Never infer a whole-gate speedup
from one script or compare a selected run with a complete proof.

Start serial and fresh. Fourteen cases can already mean 14 baseline and 14
candidate builds. First exclude irrelevant snapshot inputs and avoid redundant
build commands. Then compare one and two workers with the same total Cabal job
budget and separate writable state. Only evaluate compatible baseline sharing if
it preserves every required execution under ADR-67. Reject any mode that skips
assertions. Do not share `dist-newstyle` between mutations or point a candidate
at the caller's build tree. If Heni ships incremental builds, compare them against
fresh runs with same-size edits, restoration, changed selectors, a stale receipt
and reversed execution order. A stale or missing receipt must stop testing.

Record adopt or stop for each family with the exact evidence and paired costs.
Adopt only after the controls below pass and the affected gate stays within its
agreed limits. If reuse is the blocker, record the measurements here alongside
the upstream request URI and retain the guarded scripts until a release can be retested.

### Milestone 2. Switch only proven families


Keep the public recipe names and original gate placement. Update `Justfile` and
`scripts/run-falsification-proofs.sh` so a migrated family runs the unfiltered
manifest plus every companion, with the original timing and cleanliness checks.
Reject any missing, duplicate or extra case ID against the reviewed inventory.
Ensure failure propagates even if rendering a report succeeds. Preserve the
release lock without recursively acquiring it. Exercise each gate with a deliberate
survivor in a disposable checkout before removing its old implementation.

Audit live callers with the search below, especially `scripts/measure-conformance.py`,
`scripts/check-corpus-document.py`, `scripts/tests/test_corpus_document.py`,
`scripts/check-compatibility-retirement.py` and
`docs/maintenance/pre-1.0-compatibility-retirement.json`. Extend coverage checks to
the replacements and update live instructions. Preserve historical evidence and
revision-specific commands. Check source distribution assumptions in
`keiro-dsl/keiro-dsl.cabal`. Keep repository-only tooling out of package tests.
Record durable adoption policy and any exceptions in a profiled ADR under
`docs/adr/` following `agents/skills/exec-plan/ADR.md`, then run `just adr-validate`.

### Milestone 3. Finish the inventory or harden the fallback


If neither pilot qualifies, skip further ports and apply the fallback below.
Otherwise proceed one family at a time with the same parity and cost checks. Recheck the
combined budget after each batch. Keep multi-step proofs in Bash when Heni cannot
preserve them. For example, `keiro-dsl/test/source-anchor-mutation-test.sh` checks
changed and unchanged files after regeneration before looking for the moved
position `23:16`. A single diagnostic cannot replace that sequence.

For every retained script, including all families if adoption stops, audit each
edit against its immediate input. Require the intended match count, changed bytes
and expected target, including each part of a compound substitution. Use explicit
error exits, preserve existing stronger checks and verify restoration on failure.
Prove that breaking one anchor in a multi-edit case fails even if another edit
succeeds. Record each retention reason and the final gate inventory here. Remove
trial-only shell dependencies if no adopted family uses them.


## Concrete Steps


Run discovery from the Keiro root. The registry may lag. A failed network query
does not establish that a package is unpublished.

```bash
mori registry list | rg 'shinzui/heni'
mori registry search heni
mori registry show shinzui/heni --full
mori registry docs shinzui/heni
mori registry dependents shinzui/heni --packages
curl -fsSL https://hackage.haskell.org/package/heni.json
curl -fsSL https://hackage.haskell.org/package/heni-cli.json
git ls-remote --tags https://github.com/shinzui/heni.git
nix develop -c z3 --version
nix develop -c cabal list --simple-output heni-cli
nix develop -c just --show _verify
nix develop -c just --show _release-verify
git ls-files 'keiro-dsl/test/*-mutation-test.sh'
git grep -n -- '-mutation-test.sh' Justfile scripts docs/corpus docs/maintenance keiro-dsl
```

For comparisons use two disposable, independent Git checkouts of the same committed
trial revision containing both implementations. Start a shell in each checkout.
This avoids running old in-place edits in the contributor's working tree. Record the
revision and ensure the trial includes the intended local work before comparing.

```bash
trial=$(mktemp -d)
git clone --local --no-hardlinks . "$trial/bash"
git clone --local --no-hardlinks . "$trial/heni"
git -C "$trial/bash" rev-parse HEAD
git -C "$trial/heni" rev-parse HEAD
```

In each trial root enter `nix develop`, check `z3 --version` and run the remaining
commands inside that shell. Record `ghc --version`, `cabal --version` and
`heni --version`. If testing the verified tag temporarily, build the archive in a
private directory during that shell session. This does not install the CLI globally.

```bash
set -euo pipefail
build=$(mktemp -d)
src=$(mori path mori://shinzui/heni)
test "$(git -C "$src" rev-parse 'v0.1.0.0^{}')" = 3a7978d2e67bf78a8137658f8c27bac93ffc5eaf
git -C "$src" archive v0.1.0.0 | tar -x -C "$build"
(cd "$build" && cabal build heni-cli:exe:heni --offline)
cli=$(cd "$build" && cabal list-bin heni-cli:exe:heni)
export PATH="$(dirname "$cli"):$PATH"
heni --version
```

In the Bash checkout the original scripts must report 14 caught behavior mutations
and eight initial-hole failures by name, restore the originals and exit zero.

```bash
time python3 scripts/release_workflow.py locked -- bash keiro-dsl/test/behavior-complete-mutation-test.sh
time python3 scripts/release_workflow.py locked -- just initial-hole-proof
git diff --check
git status --short
```

In the Heni checkout after authoring the manifests, run the following in Bash.
Use a new parent for every repeat. `--output` requires a child that does not exist.
The ignored `dist-conformance` tree must be outside the source selection.
The focused run selects only `edge-index`. The unfiltered runs select 14 and eight
cases respectively. Time the companion commands separately and include them in
the end-to-end recipe measurement. These are functional checks. For cold timing,
start from separate fresh checkouts before any focused runs or baseline builds.

```bash
set -e
behavior=keiro-dsl/test/mutations/behavior-complete.heni.json
holes=keiro-dsl/test/mutations/history-dependent-holes.heni.json
mkdir -p dist-conformance/reports
run=$(mktemp -d "$PWD/dist-conformance/reports/heni.XXXXXXXX")
heni list "$behavior" --json
time heni check "$behavior" --json
time heni check "$holes" --json
time heni run "$behavior" --case edge-index --jobs 1 --output "$run/focus"
time heni run "$behavior" --jobs 1 --output "$run/behavior" --json > "$run/behavior.json"
time heni run "$holes" --jobs 1 --output "$run/holes" --json > "$run/holes.json"
heni report "$run/behavior/report.json"
heni report "$run/holes/report.json"
python3 -m unittest discover -s scripts/tests -p test_mutation_witness.py
git diff --check
git status --short
```

For the report baseline and focused example use the actual test entry points.
The Hspec match must select exactly one example. Run the scaffold command only
in the private companion copy and check its output before editing the hook.

```bash
cabal test -v0 keiro-dsl:test:keiro-dsl-conformance-aggregates-language6 --test-show-details=streaming \
  --test-option=--behavior-report --test-option=--format=json
cabal test -v0 keiro-dsl:test:keiro-dsl-test --test-show-details=direct \
  --test-options='--match "generates direct fields(Command) output and separate create-once pending witnesses"'
cabal run -v0 keiro-dsl -- scaffold keiro-dsl/test/fixtures/behavior-complete-language6.keiro \
  --out keiro-dsl/test/conformance-aggregates-language6/behavior-complete
```

After integration or fallback run the affected recipes in the disposable checkout. Compare
normal verification and the additional release work separately. The final command
runs the combined correctness stage under the workspace lock without publishing.

```bash
just corpus-document-policy
just compatibility-retirement-policy
just adr-validate
time just verify
time python3 scripts/release_workflow.py locked -- just release-falsification-proofs
python3 scripts/release_workflow.py locked -- just _release-verify
git diff --check
git status --short
```


## Validation and Acceptance


For Milestone 1, reconcile `result.selectedIds`, each `result.cases[].id`, verdict,
stage and actual witness against the original inventory. Count the edited green
check separately. Verify every baseline and restored pass, including the Touch
probe. A partial report, a percentage or a successful `heni report` cannot authorize
a gate. A full successful `run` must exit zero with no run failures. Record the
paired timings and results here, including unsuccessful trials.

In the disposable Heni checkout make sibling copies of the manifest, changing one
thing per probe. For `edge-index`, replace the old anchor with
`let edgeIndex = layoutOutgoingIndex entry`. Expect `check` exit 2 and, after a
passing baseline, `run` exit 1 with `invalid-mutation`. Change only the replacement
to a harmless extra space for a real edit that builds and passes. Expect
`survived` and exit 1. An invalid Haskell replacement must yield
`unexpected-build-failure`. A wrong location, missing second row, wrong code,
failed baseline, timeout or empty selection must never count as caught. Test these
reader and runner failures with small fixtures before paying for full reruns.

For Milestone 2 inject the survivor into each adopted family's gate in a trial copy.
The corresponding recipe and enclosing gate must fail. Restore it and rerun normally.
For Milestone 3 compare the final mapping to all original paths and controls, including
retained scripts. Demonstrate a stale edit fails before its test, and a valid run
passes afterward. Compare file contents and modes before and after success, failure
and interruption, including dirty inputs, generator source, generated files and
ledgers. Git status alone cannot detect an overwritten local edit.


## Idempotence and Recovery


Keep each report and log directory unique. Inspect an interrupted journal with
`heni report DIRECTORY --recover`. It is incomplete evidence. Start a fresh run.
Discard only owned trial copies after preserving evidence. Never reset or check out
files over local work. If an old proof was interrupted, inspect its own backups
against the pre-run snapshot and preserve any subsequent edits. In a disposable
checkout prefer starting again from the same recorded revision.

Keep the original implementation callable until its replacement passes the comparison.
On regression restore the prior recipe and script together with their inventory and
policy references. Preserve subsequent unrelated changes. Remove any trial-only pin
and corresponding lock changes without disturbing other dependencies.


## Interfaces and Dependencies


Use `mori://shinzui/heni/packages/heni-cli` with
`mori://shinzui/heni/packages/heni`. The CLI and version 1 manifest contracts are
`mori://shinzui/heni/okf/user-documentation/concepts/DOC-3` and
`mori://shinzui/heni/okf/user-documentation/concepts/DOC-19`. Source capture,
classification and build reuse are described in
`mori://shinzui/heni/okf/user-documentation/concepts/DOC-7`,
`mori://shinzui/heni/okf/user-documentation/concepts/DOC-9` and
`mori://shinzui/heni/okf/user-documentation/concepts/DOC-23`.
`mori://shinzui/heni/packages/heni-hspec` is optional for named-test evidence.
Verify any new version against Hackage and upstream tags before pinning.

This evaluation changes test tooling only. No Keiro library interface, runtime,
generated output or wire format changes. Measure developer feedback and verification
wall time directly. Runtime benchmarks cannot establish those costs.

Revision 2026-12-27 — Refreshed the gate inventory and released Heni behavior,
separated positive and negative evidence, and added focused feedback, measured
cost limits, upstream request references and safe recovery to prevent a faster but weaker gate.
