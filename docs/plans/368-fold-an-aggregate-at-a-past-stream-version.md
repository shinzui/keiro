---
id: 368
slug: fold-an-aggregate-at-a-past-stream-version
title: "Fold an aggregate at a past stream version"
kind: exec-plan
created_at: 2026-12-25T23:33:58Z
intention: "intention_01maqrsc4xej8ss5afse1pdw3c"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-25T23:33:58Z
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-25T23:57:19Z
      mode: "implement"
      note: "Implement and verify exact aggregate prefix inspection through the library and mounted ops surfaces."
---

# Fold an aggregate at a past stream version

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

An operator comparing events 17 and 18 can ask the running application what the aggregate
looked like after each event. Today the only available state is the latest one. With this change,
an application that mounts the order inspector can show a placed order at version 1 even after
payment at version 2. A request that cannot yield an exact, settled state explains why.

This implements [IR-74](../improvement-requests/fold-an-aggregate-at-a-past-stream-version.md)
for the consumer described in
`mori://shinzui/keiro-ui/plans/32-pin-the-aggregate-browser-to-a-past-stream-version`. Use the
embedded ops CLI or its existing HTTP read route. The browser, process managers, time and
global-position queries, snapshot history, capability negotiation and storage changes are
outside this plan.


## Progress

- [x] 2026-12-25. Milestone 1. The three bounds matched independent full replays and selected the expected seeds. All four refusals and the head read passed. The focused inspection, command and snapshot runs passed 7, 51 and 24 examples respectively, including a stale truncation observation and failed seeded replay with and without a visible retry.
- [x] 2026-12-25. Milestone 2. Four bounded HTTP cases passed, including CLI agreement, exact head JSON, pre-database validation, limits and refusal codes. With `KEIRO_TOPOLOGY_FIXTURES="$PWD/keiro-dsl/test/fixtures/topology"` the full ops, HTTP and Jitsurei suites passed 86, 86 and 29 examples respectively.
- [x] 2026-12-25. Milestone 3. Reproduced the guide’s two-version example on a live host. All five median allocation changes were within 0.001% of baseline. Documentation, ADR, re-export and changelog checks and the complete `just verify` run passed.


## Surprises & Discoveries

2026-12-25. The normal HTTP validation hook runs before admission. In
`keiro-ops/src/Keiro/Ops.hs`, `runInvocation` goes straight to connection resolution and
`verifyExpectedSchema`. Adding a validator in the aggregate module alone would leave the
embedded CLI dependent on a working database for an invalid version.

2026-12-25. The ADR-54 allocation check is a measurement driver and retained results, separate
from the test suites. The driver compiled in the Nix shell with the current retention fixture
and the package IDs from the local Cabal plan. Capture a fresh baseline before editing runtime
code.


2026-12-25. The DSL mutation proofs temporarily change tracked fixtures. The first
verification overlapped a commit hook that stashed an intentional guard mutation.
The check unexpectedly stayed green. With commits deferred until verification
finished, the same proof caught the bypass and restored the fixture.


## Decision Log

2026-12-25. Keep `inspectAggregate` and the existing `Show ShowOptions` and
`Snapshot ShowOptions` calls intact. Add `inspectAggregateAt` and `ShowAt`. The two ops
commands share their current options and Jitsurei constructs them directly. Only the show
parser should accept a bound.

2026-12-25. Reuse the existing bounded replay engine with an inspection-only seed selector.
This lets the command runner and sampled seed verification keep their current behavior. Report
an unfinished output at the requested version without promising a later settling version. The
current replay error discards the pending events and reading past the bound to verify a later
state would defeat the bound.

2026-12-25. Use four distinct `InspectionFailed` codes with the existing HTTP 400 mapping. The
message includes the relevant versions. This keeps these refusals distinct from stale-host
parse errors and ordinary 422 failures without adding HTTP-specific dispatch.


## Outcomes & Retrospective

2026-12-25. The live demo order `snapshot-20261226000943164101000000` showed
`placed` at 1 on the CLI and HTTP, `paid` at the unbounded head 2 without
`at_version`, and HTTP 400 `aggregate_version_above_head` at 3. An existing
container owned port 9092, so the demo used `just jitsurei-ops-http --port 19092`
and matching loopback URLs. The existing PostgreSQL server remained running.

The ordinary hydration comparison used baseline `a67356a23d1e5d18e588c38cf4b56cf4e0ff3977`
and library candidate `e13737b03d4e7e1e3e8f15a1a367d7318ee482fc` with an empty
runtime diff. Raw pairs and both drivers are in `$HOME/keiro-hydration.jyvtPztE`.
Five alternating pairs per mode used GHC 9.12.4, the recorded compiler flags,
`-N2 -T`, 20 warmups and 200 operations per leg. Median allocation changes
were 0% for hit, miss, corrupt and no-codec and −0.000306% for long replay.
Review of the diff confirmed that the ordinary and shared replay workers,
their store reads, per-event work and diagnostic behavior are unchanged.

The final Nix shell run at `385b9e63` used Z3 4.16.0 and the topology fixtures
specified in Progress. `just verify` exited zero, including all 13 DSL mutation
scripts, 1,071 DSL examples and 47 migration examples. `git diff --check`
was clean. ADR-54 records the exact-version and seed rules. All five IR-74
criteria are met without changing storage or adding a transport route.


## Context and Orientation

An aggregate is one business object identified by an application name and ID. Its stream is an
ordered sequence of events numbered from 1. The head H is the latest version observed for that
stream. A fold, also called replay, applies events to a state machine (the transducer) and its
named values (registers). A command may emit several events. Until the transducer has consumed
the whole output it is in flight. Only a settled state can be displayed. Hydration recovers
this state by replaying from the beginning or from a stored state called a snapshot.

[Plan 278](278-expose-aggregate-inspection-read-apis.md) introduced the inspection path in
`keiro/src/Keiro/Inspection/Aggregate.hs`. An inspector validates a physical stream name and
supplies the application display functions. `inspectAggregate` reads stream metadata, calls
`hydrateWithSource` for live streams, and observes the stored snapshot separately.
[ADR-54](../adr/0054-aggregate-inspection-reuses-hydration-without-diagnostics-on-the-command-path.md)
requires that replay agree with commands, that ordinary commands pay nothing for diagnostics,
and that metadata observations remain independent.
[ADR-61](../adr/0061-generated-aggregate-inspector-catalogs-cover-every-dsl-aggregate.md)
leaves display choices with each descriptor. Preserve the same encoder and label even if the
snapshot has a different representation.

In `keiro/src/Keiro/Command.hs`, `hydrateUsing` inlines a result handler so ordinary `hydrate`
ignores diagnostic values. `hydrateSeededThrough` already accepts an inclusive end version for
snapshot verification. It pages forward after the seed, stops before decoding any event beyond
the end, checks continuity, decodes and replays each page, then checks for a settled state in
`finishReplay`. It can return its seed untouched if no event is visible.
[ADR-3](../adr/0003-snapshot-compatibility-is-a-three-component-discriminator.md) requires the
state codec version, register layout and state/fold identity to match. `lookupSnapshotSeed` in
`keiro/src/Keiro/Snapshot.hs` enforces those checks and decodes the row. `snapshotStatusOf`
only describes a separate observation of the row.

[ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md)
and [ADR-40](../adr/0040-inspection-surfaces-are-a-bounded-exception-to-the-no-ui-stance.md)
keep inspection opt-in over supported library reads.
[Plan 276](276-serve-the-keiro-ops-surface-over-http.md) and
[ADR-53](../adr/0053-the-http-operational-surface-is-a-transport-over-the-ops-command-tree.md)
make HTTP derive paths and query options from the CLI. Only applications with
`AppHooks.aggregates` have this command. The standalone database-only executable omits it.
Valid reads share the host's limit on simultaneous requests, schema checks, time limits and
response byte cap.


## Plan of Work

### Milestone 1. Recover exactly the requested prefix

First build the baseline driver in Concrete Steps. Extend the `Keiro.Inspection.Aggregate`
group in `keiro/test/Main.hs`. Reuse `snapshotCounterEventStream` with `Add 2`, `Add 3` and
`Add 4`. After each append capture `hydrateFull` from the initial state and encode the state
and registers for comparison. Only after all three appends, inspect N from 1 through 3 against
these saved results. This independent reference catches accidental head reads even when the
control state stays `Counting`.

Add the inspection helper described in Interfaces and Dependencies to
`keiro/src/Keiro/Command.hs`. Use `inspectionRunCommandOptions` throughout. Disable telemetry
and sampled seed verification by construction, with no background work or snapshot writes. Leave
`hydrateUsing`, `hydrateAfterProbe`, the reaction probe, metrics and verification scheduling
alone. Use the resolved physical name for `lookupSnapshotSeed`. With no codec or a miss,
preserve `NoStateCodec` or `SnapshotMissed`. A decoded seed at S greater than N forces a replay
from initial state and registers at version 0 with the new reason `SnapshotAheadOfBound S`.
Otherwise start at S, including S equal to N. Pass `Just N` to `hydrateSeededThrough` on
**every** attempt. Reuse the existing replay, including its event decoding and error order.
Never fill a missing prefix by reading the global log.

Treat the truncate-before marker T as the first version still visible. For a seed B (zero for
initial state), no events are needed if B equals N. Otherwise B must cover through T minus one.
Compare using widened integers to avoid overflow. A gap before the first required event or an
empty read below N must never produce a successful view. When truncation leaves a hole, return
the hidden-prefix refusal. If replay reports a gap or ends short despite apparently sufficient
metadata, recheck the marker on failure to identify concurrent truncation. Preserve unexplained
gaps as hydration failures. For an unexplained short read return a distinct internal failure
carrying the last folded version, rendered through the usual replay failure path. Keep
exact-version checking local to inspection, since the existing verifier has its own contract.

On seeded failure, retain the normal full replay fallback with `SeededReplayFailed` when the
initial prefix remains visible. If truncation prevents that retry, preserve the original
failure from a covering seed. Classify `HydrationReplayFailed N HydrationTruncatedChain` at N
below H as an unfinished command output. Do not mask it with a failed retry through hidden
history. A chain already broken at the actual head, bad payload, mismatched output or unrelated
replay failure keeps its existing failure path.

In `keiro/src/Keiro/Inspection/Aggregate.hs` share the current membership, lookup and rendering
logic between both entry points. Validate N before store access. Preserve rejected IDs and
missing streams. For a positive bound on a soft-deleted stream return metadata first, even when
N exceeds H. Keep its observed stream version, null state, state version, label and hydration,
and echo the request. For live streams reject N above H before hydrating. Require a settled
result whose actual version equals N before calling the display functions. Build history and
snapshot status from the same metadata sources as today.

Test N = 0 and N = -1 before lookup and N = 4 against H = 3, including H in the refusal.
Add tests for an incompatible and an undecodable seed, no codec, the existing mapped inspector,
soft deletion and missing streams. Use `multiCounterEventStream` to emit `CounterAdded` and
`CounterAudited` together. Refuse 1 and accept 2. Retain the existing broken-chain test and
verify that corruption after N cannot poison a valid prefix. In fresh stores use
`setStreamTruncateBefore` with T = 3. Without a usable seed refuse both N = 1 (nothing visible)
and N = 3 (visible gap). With S = 2 accept 2 and 3 but refuse 1. Compare stream and snapshot
rows before and after inspection. Run the milestone 1 tests below.

### Milestone 2. Serve one contract through both front ends

In `keiro-ops/src/Keiro/Ops/Aggregate.hs` extend only `aggregate show` with an optional
`--at-version N`. Parse signed decimal input through `readBoundedIntegral` in
`keiro-ops/src/Keiro/Ops/Parse.hs` at `Int64` width. Reject malformed or overflowing literals
at parse time. Let zero and negative values reach `validateCommand`. Share the library's
positive-bound check and error rendering. Run it before catalog dispatch for direct ops calls
and, specifically for `Aggregate (ShowAt …)`, before connection resolution in
`keiro-ops/src/Keiro/Ops.hs`. Use the existing CLI error format and unsuccessful exit. Preserve
other commands' validation order.

Route `ShowAt` through the same catalog, `runAction`, human table and `aggregateViewJson` as
`Show`. Map the four constructors to `InspectionFailed` from
`keiro-ops/src/Keiro/Ops/Render.hs`. Preserve `InternalFailure` for store detail. In
`keiro-ops-http/src/Keiro/Ops/Http/Application.hs` the existing parser, `validateCommand` and
`renderOutcome` already handle this read. Add no route, second JSON encoder or database query
to the transport.

Prove the first successful round trip before expanding error tests. In
`keiro-ops-http/test/Main.hs` use the `compose-example` flag enabled in `cabal.project`. Under
that existing flag add `jitsurei:jitsurei-demo` to the test's `build-tool-depends` in
`keiro-ops-http/keiro-ops-http.cabal`. Seed the two commands from the snapshot example in
`jitsurei/test/Main.hs` on one fresh database. Mount `jitsureiOpsHooks Nothing` from
`jitsurei/src/Jitsurei/Ops.hs`. Follow the CLI agreement test with
`jitsurei-demo ops --database-url URL aggregate show --name order --id snapshot-100 --at-version 1 --json`
and the matching GET. The demo forwards these arguments to `mainWithHooks` in
`jitsurei/app/Main.hs`.

Compare decoded JSON values after checking the types and removing only `snapshot.observed_at`
and `snapshot.stored.age_seconds`, which advance between observations. Preserve all nested
application fields. Freeze a full expected unbounded object from the pre-change contract using
the fixture's known row values and clocks. Require both unbounded responses to match it,
including absence of `at_version`. Two outputs from the same changed encoder alone cannot
establish compatibility.

In `keiro-ops/test/Main.hs` cover parser visibility, read classification, bounds, overflow and
rejection of the option on `aggregate snapshot` and `pm show`. Exercise the four error mappings
with typed library results. Factor the code mapping into a pure function next to
`inspectionErrorText` so tests can assert it directly. In the HTTP suite assert the matching
status and code for invalid, above-head and hidden-prefix reads, and check the
unfinished-output mapping by passing the mapped `InspectionFailed` to
`opsApplicationWithOperations` through its `OpsHttpOperations.executeCommand` test hook. Use
the existing pool `InUseConnectionStatus` counter to prove invalid input borrows nothing. Run
the CLI with a deliberately unusable database URL and zero to prove validation wins. Confirm a
valid request still obeys busy and response-size limits, and that an unmounted hook and unknown
kind retain their old errors.

### Milestone 3. Explain the result and protect command costs

Update the inspection sections in `docs/guides/snapshots-and-hydration.md`,
`docs/guides/serve-keiro-ops-over-http.md`, `docs/user/operations.md` and
`docs/user/api-reference.md`. Show both invocations and the four codes. Explain that the
deployed transducer, decoders and upcasters (conversions of older event formats) interpret the
first N events today. A previous build may have computed something different. The only retained
snapshot often lies ahead of N, so a short historical query can still require replay from the
beginning. The head, snapshot and fold are separate observations.

Record the public changes in `keiro/CHANGELOG.md` and `keiro-ops/CHANGELOG.md`, including
record construction and exhaustive pattern matches. Update
[ADR-54](../adr/0054-aggregate-inspection-reuses-hydration-without-diagnostics-on-the-command-path.md)
with the exact-version rule and inspection-only seed selection. Follow
`docs/adr/profile.dhall`, keep the existing ID and advance each edited document's timestamp and
corresponding bundle log. Complete the matched comparisons below.
[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
explains why a baseline must use the same workload and environment. Preserve the original
evidence and report the new source revisions and per-mode medians here.


## Concrete Steps

Run from the repository root. Enter the Nix development shell and use Bash for the functions
below. Keep this shell open through both builds. The test harness starts its own PostgreSQL
instances.

```bash
nix develop
bash
evidence=$(mktemp -d "$HOME/keiro-hydration.XXXXXXXX")
echo "$evidence"
git rev-parse HEAD > "$evidence/before-revision"
build_hydration_driver() {
  mkdir -p "$evidence/$1"
  cabal build keiro:test:keiro-retention --enable-optimization=1 || return 1
  python3 - "$evidence/$1" <<'PY'
import json, subprocess, sys
from pathlib import Path
out = Path(sys.argv[1])
manifest = json.loads(Path("keiro/bench/results/inspection/hydration-core-path/manifest.json").read_text())
plan = json.loads(Path("dist-newstyle/cache/plan.json").read_text())
[unit] = [p for p in plan["install-plan"] if p.get("component-name") == "test:keiro-retention"]
deps = [arg for dep in unit["depends"] for arg in ("-package-id", dep)]
subprocess.run(["cabal", "exec", "--", "ghc", *manifest["compiler_flags"],
                "-hide-all-packages", *deps, "-outputdir", str(out),
                "scripts/inspection-hydration-cost-evidence.hs", "-o", str(out/"measure")], check=True)
PY
}
build_hydration_driver before
```

Expect the retention component to build and GHC to link `before/measure`. The flags come from
the recorded ADR-54 manifest and the package IDs from this build. Keep the binary while
editing. For milestone 1 run the following, expecting the new prefix cases to pass with no
failures alongside existing hydration and verification tests.

```bash
cabal test keiro:test:keiro-test --test-options='--match Keiro.Inspection.Aggregate' --test-show-details=direct
cabal test keiro:test:keiro-test --test-options='--match Keiro.Command' --test-show-details=direct
cabal test keiro:test:keiro-test --test-options='--match Keiro.Snapshot' --test-show-details=direct
```

For milestone 2 name the new HTTP group `bounded aggregate show`. Check that it runs at least
one example, then run the full ops suites. Each suite should report `PASS`.

```bash
cabal build jitsurei:exe:jitsurei-demo
cabal test keiro-ops-http-test --test-options='--match "bounded aggregate show"' --test-show-details=direct
cabal test keiro-ops-test keiro-ops-http-test jitsurei-test --test-show-details=direct
```

For milestone 3 run the same driver on the candidate. Measure alternating pairs on an idle
machine with the same compiler, database settings and runtime options. Each process warms up 20
times and measures 200 ordinary hydrations. Record both source identities, including any
uncommitted runtime diff, and preserve the raw results outside the historical results
directory.

```bash
git rev-parse HEAD > "$evidence/after-revision"
git diff HEAD -- keiro scripts/inspection-hydration-cost-evidence.hs > "$evidence/candidate.diff"
build_hydration_driver after
measure_hydration_pairs() {
  for mode in hit miss corrupt no-codec long; do
    for trial in 1 2 3 4 5; do
      for side in before after; do
        "$evidence/$side/measure" "$mode" "$evidence/$trial-$side-$mode.json" +RTS -N2 -T -RTS || return 1
      done
    done
  done
}
measure_hydration_pairs
python3 - "$evidence" <<'PY'
from pathlib import Path
from statistics import median
import json, sys
for mode in ("hit", "miss", "corrupt", "no-codec", "long"):
    changes = []
    for i in range(1, 6):
        pair = [json.loads((Path(sys.argv[1])/f"{i}-{s}-{mode}.json").read_text())
                for s in ("before", "after")]
        assert all(r["mode"] == mode and r["operations"] == 200 for r in pair)
        a, b = [r["allocated_bytes_per_operation"] for r in pair]
        changes.append(100 * (b / a - 1))
    print(mode, "median allocation change (%)", median(changes))
PY
```

Expect five lines near zero. Run each log command once after updating the corresponding
document. The second argument uses the filename without its extension. Check Z3 before the
full verification that includes symbolic tests.

```bash
okf log add docs/adr 0054-aggregate-inspection-reuses-hydration-without-diagnostics-on-the-command-path -m "Document exact bounded aggregate replay and snapshot eligibility in ADR-54."
okf log add docs/guides snapshots-and-hydration -m "Explain how a version bound affects snapshot selection."
okf log add docs/guides serve-keiro-ops-over-http -m "Show the at_version query and its refusal codes."
okf log add docs/user operations -m "Show how to inspect an order before payment."
okf log add docs/user api-reference -m "Describe inspectAggregateAt and bounded aggregate views."
just user-documentation-validate
just adr-validate
just keiro-reexports
just changelog-exports
z3 --version
just verify
git diff --check
```

The strict profile checks should report no violations, Z3 should print a version, verification
should exit zero and the whitespace check should be silent.


## Validation and Acceptance

For IR-74 AC-1 and AC-2 the counter's `lastAmount` values must be 2, 3 and 4 at bounds 1, 2 and
3. All three report `history.head_version` 3 and the stored row at 2. At 1 require
`full_replay` with `snapshot_ahead_of_bound` and `snapshot_version` 2. At 2 and 3 require
`snapshot` at 2. At 3 also compare state with the unbounded call. Check all three version
fields on each bounded live result.

For AC-3 require the four codes below across the library and ops tests. A missing aggregate and
genuine replay errors must never be reclassified as bound errors. For AC-4 the mounted CLI and
GET must agree. Demonstrate with the existing demo in a separate Nix shell at the repository
root using the local example database. The first recipe prints a fresh ID after
`running snapshot demo for`. Start the host in the foreground.

```bash
nix develop -c just jitsurei-snapshots
nix develop -c just jitsurei-ops-http
```

In a second shell at the repository root enter the printed ID when `read` waits. Use the same
database settings as the recipes.

```bash
nix develop
read -r ID
url="host=${PGHOST:-db} dbname=${JITSUREI_DATABASE:-jitsurei} user=${PGUSER:-$(whoami)}"
cabal run jitsurei-demo -- ops --database-url "$url" aggregate show --name order --id "$ID" --at-version 1 --json
base="http://127.0.0.1:9092/aggregate/show?name=order&id=$ID"
curl -fsS "$base&at_version=1"
curl -fsS "$base"
curl -sS -i "$base&at_version=3"
```

Expect the following subset for both bounded reads. The unbounded read should show `paid` at 2
and omit `at_version`. The last request should return HTTP 400 with
`aggregate_version_above_head` and head 2 in the message.

```json
{"at_version":1,"stream_version":1,"state_version":1,"state_label":"placed","history":{"head_version":2},"hydration":{"source":"full_replay","reason":"snapshot_ahead_of_bound","snapshot_version":2}}
```

For AC-5 compare all five medians using the ordinary-path protocol in
`keiro/bench/results/inspection/hydration-core-path/README.md` and Plan 278. A reproducible
increase above 5% in allocated bytes per operation in any case blocks acceptance. Investigate
smaller consistent increases and repeat noisy comparisons. Confirm by diff that ordinary
commands acquire no extra store reads, per-event work or diagnostic construction. If a shared
worker changed, inspect its optimized GHC output for diagnostic constructors as in
`keiro/bench/results/inspection/hydration-core-path/ordinary-hydration-core.txt`. A passing
general test suite alone cannot establish AC-5.


## Idempotence and Recovery

There is no migration, snapshot refresh or backfill. Use isolated test stores for damaged or
truncated histories. Never alter a real stream's visibility to make a test pass. Repeating the
demo creates a fresh example order. Stop the foreground host with Ctrl-C and use
`just postgres-stop` only if this run started the local example cluster. If the baseline binary
is lost, rebuild it from the recorded pre-change revision in a separate checkout using the same
Nix shell and settings. Rerun incomplete pairs in a fresh directory. Keep earlier measurements
separate. Rolling back the library and ops changes together restores head-only reads without
database repair.


## Interfaces and Dependencies

Export the following addition from `Keiro.Inspection.Aggregate` alongside the existing head
read. Share a private implementation parameterized by `Maybe StreamVersion`. Extend
`AggregateView` with `atVersion :: Maybe StreamVersion`. In `aggregateViewJson` add the numeric
key only for `Just`. Derive `state_version` from actual folded state as today. Keep
`stream_version` equal to the folded version on live success. Never infer boundedness from
equality with the head.

```haskell
inspectAggregateAt ::
  (IOE :> es, Store :> es, BoolAlg phi (RegFile rs, ci), Eq co) =>
  AggregateInspector phi rs s ci co -> Text -> StreamVersion ->
  Eff es (Either AggregateInspectionError AggregateView)
```

In `Keiro.Command` expose a narrow `hydrateThroughWithSource` for the inspection module. Give
it the observed stream metadata, bound, unvalidated stream definition and validated target
handle. Use the replay constraints of `hydrateWithSource` and fix options internally. No `IOE` constraint is needed because this path never schedules verification. Return the
existing `(Hydrated rs s, HydrationSource)` on success. Distinguish a missing prefix from an
underlying `CommandError` in the failure result so inspection can translate it without parsing
text. Keep `hydrateSeededThrough` private. Extend `FullReplayReason` with
`SnapshotAheadOfBound StreamVersion` and encode it in `hydrationSourceJson`. The ops
constructor is `ShowAt !ShowOptions !StreamVersion`. Its grammar maps directly to
`GET /aggregate/show?name=NAME&id=ID&at_version=N`.

Extend `AggregateInspectionError` and `inspectionErrorText` with the following cases. Use the
same codes for CLI diagnostics and HTTP `error.code`. Include N in every message, H for
above-head, and T for truncation.

| Library error and arguments | Code | Condition |
| --- | --- | --- |
| `InvalidAggregateVersion N` | `invalid_aggregate_version` | N below 1 |
| `AggregateVersionAboveHead N H` | `aggregate_version_above_head` | Live stream with N greater than H |
| `AggregateVersionInFlight N` | `aggregate_version_in_flight` | Prefix ends within a command's output |
| `AggregatePrefixHidden N T` | `aggregate_prefix_hidden` | Truncation hides required events without a covering seed |

Use the existing forward stream and lifecycle interfaces of
`mori://shinzui/kiroku/packages/kiroku-store` and the existing replay engine from
`mori://shinzui/keiki/packages/keiki`. No new runtime dependency, version bound or store API is
needed.
