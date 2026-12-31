---
type: Reference
title: Keiro DSL Command Reference
description: Run the keiro-dsl new, parse, pretty, check, inspect, topology, behavior-obligations, scaffold, accept-conformance, and diff commands.
docId: DOC-33
tags: [keiro, dsl, cli, reference]
generated:
  by: anthropic-claude-code/claude-opus-5
  at: 2026-09-28T00:00:00Z
timestamp: 2026-12-31T05:57:49Z
---

# Keiro DSL Command Reference

For commands run from this repository, enter `nix develop` first. It supplies
the project compiler, PostgreSQL, and Z3 used by the tests.

This page describes every `keiro-dsl` command and its options. The [Keiro DSL
Reference](keiro-dsl-reference.md) lists the clauses of every top-level
declaration that these commands read.

## Composition files

A `.keiro-composition` file lists the host and fragment units selected by one
executable. A unit is a `.keiro` source or a `.keiro-workspace` manifest.
Paths are relative to the composition file and may contain `..`.
Each fragment path is selected once. Lines may contain `#` comments.

```text
composition agent
host ../host/service.keiro-workspace
fragments ../examples/examples.keiro
fragments ../reports/reports.keiro
```

Run these commands from the executable's repository.

```bash
keiro-dsl check deploy/agent.keiro-composition
keiro-dsl diff --since HEAD --explain deploy/agent.keiro-composition
```

`check` validates each selected unit and then checks host resolution, labels,
patch IDs and extension rules across units. A collision cites both declarations.
`diff` uses the manifest and units at the previous Git revision. When adopting
a new manifest, it compares each already tracked unit with its previous
contents. The diff supports `--gate`, `--deny` and `--explain`.

When a unit has its own Git repository, run `diff` in that repository and
`check` over the composition. Run service-specific check reports, language
and coverage options, diff reports, golden generation, replay-impact output,
and other subcommands on individual units.

## Command reference

The examples below use Cabal from the Keiro repository. If the installed
`keiro-dsl` executable is on `PATH`, replace `cabal run -v0 keiro-dsl --`
with `keiro-dsl`.

Every command that accepts `FILE` accepts a `.keiro` source, a
`.keiro-workspace` manifest, or `/dev/stdin`.

### `new`

```bash
cabal run -v0 keiro-dsl -- new KIND
```

Valid kinds are `aggregate`, `process`, `router`, `contract`, `intake`, `emit`,
`publisher`, `workqueue`, `dispatch`, `workflow`, `operation`, `readmodel`,
`target`, `rebuild-group`, `projection-owner`, and `fragment`. Every starter
is a complete Language 6 service. Each coupled
starter includes the nodes it needs. The publisher starter includes a contract
and emit, and the workqueue starter includes catalog-managed read models.
`readmodel`, `target`, `rebuild-group` and `projection-owner` print the same
starter, because a read model checks only with its target, rebuild group and
projection owner. `fragment` prints a fragment-only unit that names its host
workflow by stable name; check it together with the host in a composition.

### `parse` and `pretty`

```bash
cabal run -v0 keiro-dsl -- parse service.keiro
cabal run -v0 keiro-dsl -- pretty service.keiro
```

Both parse and print canonical source. They catch grammar errors but do not run
semantic validation. Canonical output discards comments and formatting.

### `check`

```bash
cabal run -v0 keiro-dsl -- check service.keiro
cabal run -v0 keiro-dsl -- check service.keiro --emit
cabal run -v0 keiro-dsl -- check service.keiro --explain-bindings
cabal run -v0 keiro-dsl -- check service.keiro --min-language 6
cabal run -v0 keiro-dsl -- check service.keiro --deny-warnings
cabal run -v0 keiro-dsl -- check service.keiro \
  --deny DeprecatedEventReplayHazard,WireSchemaVersionMismatch
cabal run -v0 keiro-dsl -- check service.keiro \
  --report-out build/keiro-check-report.json
cabal run -v0 keiro-dsl -- check service.keiro \
  --coverage-report build/keiro-coverage.json \
  --fail-on-opaque
```

`--emit` prints canonical source after successful validation.
`--explain-bindings` lists consumer-owned binding obligations.
`--min-language 6` checks the current stable contract. The flag accepts 6.
Sources from Languages 1–5 and sources without a preamble fail at source selection.
`--deny-warnings` makes every warning fail this invocation without changing its
severity. `--deny CODE[,CODE...]` applies the same exit policy selectively; it
is repeatable, and the spelling is copied exactly from `warning[Code]`. A code
`check` cannot emit is refused rather than silently accepted: cross-revision
codes belong to `diff`, and structural-coverage codes require
`--coverage-report` in the same invocation. This makes a denial in a CI file
either effective or an immediate error, never a decoration. The one exception
is a retired code, which `check` and `diff` can never emit again. For one release,
`--deny` of a retired code prints this notice and is otherwise ignored:

```text
check: --deny DeprecatedLanguageVersion names a diagnostic code retired in 0.29.0.0; it can never match and is ignored. Remove it; the next release rejects it.
```

The release after that rejects the name as unknown.
`--report-out` writes `keiro-dsl/check-report/1` after source or workspace
validation, on success or failure, creating missing parent directories. It
records language provenance, enforcement flags, diagnostics and related
locations, summary counts, the validation outcome, and an appended
`processReactions` array (process, verification, version, fingerprint, hole
obligations). Object and array-element
keys are append-only; readers must ignore unknown keys. Every source-language
refusal writes a report holding its code: `MissingLanguageDeclaration`,
`RetiredLanguageVersion`, `UnsupportedLanguageVersion`, `InvalidLanguageVersion`
(including a version with a leading zero such as `06`), `MisplacedLanguagePreamble`,
`DuplicateLanguagePreamble`, `ProcessReactionsRequired` and `ReadModelGroupRequired`.
A plain syntax error in the body has no diagnostic code and writes no report, and
neither does an unreadable or unparseable workspace manifest; a *composed* workspace
refusal does write one, with `"language": null` because no service graph was formed.
A source may begin with a UTF-8 byte-order mark.
`--coverage-report` inventories structural, opaque, explicit-`Json`,
consumer-JSON register, and nominal boundaries. Each `nominalBoundaries` row
names its complete path and root, ID/scalar kind, ID prefix/domain version or
consumer canonical type/ownership. Nominal-only queue and query roots count as
structural rather than opaque. `--fail-on-opaque` turns named private
persisted opaque boundaries into a CI gate. Coverage findings are part of this
invocation's diagnostic surface: they are subject to the same warning policy and
appear in the check report as line-0 entries, so the report's `ok` covers them.
Both reports spell severity `"error"` or `"warning"`.

#### CI recipe

```bash
cabal run -v0 keiro-dsl -- check service.keiro \
  --min-language 6 \
  --deny-warnings \
  --report-out build/keiro-check-report.json
```

A red result indicates a source-selection, parse, composition, or validation
error, or a warning denied by this invocation. The
JSON report distinguishes those outcomes whenever a coded diagnostic could be
produced. The report's parent directory is created if it does not exist.

### `inspect`

```bash
cabal run -v0 keiro-dsl -- inspect service.keiro --format=json
```

The report records the declared language, its effective semantic contract,
and `languageSupport`, which is always `"stable"`. Workspace output lists every member
in canonical path order.

### `topology`

```bash
cabal run -v0 keiro-dsl -- topology service.keiro --format json > topology.json
cabal run -v0 keiro-dsl -- topology service.keiro-workspace --check topology.json
```

Prints the service topology, one canonical JSON document with schema id
`keiro-dsl/service-topology/1` listing every declaration, every relation
between them and a sha256 digest of each source member. The document is defined
in [Keiro DSL Service Topology](keiro-dsl-service-topology.md). A source or
workspace with an error diagnostic is refused: the diagnostics go to standard
error, standard output stays empty and the exit status is non-zero.

Options:

- `--format json` is the only format and the default.
- `--check FILE` prints no document. It regenerates the document and compares
  it with `FILE`, exiting zero when they are byte-identical and 1 otherwise.
  Each failure line starts with `topology stale:` and names the changed, new or
  removed member. When every member digest matches it names the first other
  difference: a different `keiro-dsl` version (both versions are printed), then a
  changed service name or manifest file name (`the service or manifest changed`,
  with the recorded and current service), and otherwise says that the document
  differs with unchanged sources and the same `keiro-dsl` version. A `FILE` that
  is missing or is not a topology document fails with `topology check: cannot
  read …`.

A service keeps a committed export fresh by writing it from its scaffold run and
checking it in the gate that already checks generated code:

```bash
keiro-dsl scaffold service.keiro --out src --topology-out topology.json
keiro-dsl topology service.keiro --check topology.json
```

### `behavior-obligations`

```bash
cabal run -v0 keiro-dsl -- behavior-obligations service.keiro --format=text
cabal run -v0 keiro-dsl -- behavior-obligations service.keiro --format=json
```

Use text while authoring and the stable JSON schema for CI or other tooling.
Both forms resolve every behavior key through the checked source index; JSON
keeps schema `keiro-dsl/behavior-obligations/1` and appends `file`, `column`,
and `quality: "exact"` to each location.

### `scaffold`

```bash
cabal run -v0 keiro-dsl -- scaffold service.keiro --out src \
  --runtime-package acme-service-runtime \
  --module-root Acme.Services \
  --collocate \
  --goldens test/golden-payloads
```

Options:

- `--out DIR` is required.
- `--module-root PREFIX` overrides the source module clause.
- `--runtime-package PACKAGE` enables the runnable conformance package and
  overrides a workspace manifest's `runtime-package` value.
- `--collocate` selects collocated generated placement.
- `--force-generated-overwrite` allows replacement of a generated target that
  lacks the expected banner. Use only after proving the target is disposable.
- `--goldens DIR` selects aggregate golden-payload input.
- `--codec-comparison MAPPED-NAME --comparison-out FILE` emits a
  non-production historical codec comparison module for one structural mapped
  type.
- `--topology-out FILE` also writes the service topology, byte-identical to
  `keiro-dsl topology` for the same input. Before the scaffold writes anything,
  the document is computed and written to `FILE.keiro-dsl-tmp` beside `FILE`,
  creating missing directories. That proves `FILE` writable; if it is not (for
  example `FILE` is a directory, or is `--out` itself), the command prints
  `scaffold: --topology-out FILE cannot be written: <reason>; nothing was
  written` and exits 1. The temporary file is renamed onto `FILE` only after the
  scaffold succeeds; a refused scaffold removes it and any directory it created,
  and writes no topology. An existing `FILE.keiro-dsl-tmp` is refused rather than
  overwritten. The path must not name an input file, a generated or create-once
  module, the `--comparison-out` file, or a `keiro-dsl-*` ledger, fragment or
  report file under `--out`. The `--comparison-out` target is checked before the
  temporary file is written, so a comparison refusal leaves nothing behind. The
  file is not recorded in the scaffold ledger.

`scaffold` does not migrate an output tree written before 0.15.0.0. The flags
`--apply-name-migrations` and `--apply-generated-haskell-edition` were removed
after 0.28.0.0; passing either prints the option parser's
``Invalid option `--apply-name-migrations'`` and exits 1. Migrate such a tree
with `keiro-dsl` 0.27.0.0, commit the result, then upgrade.

The scaffold report includes a `no-modules:` line for every declared emit,
pgmq dispatch, or operation. Those nodes remain validated and diff-classified;
the line makes explicit that they contributed no generated modules.

For mapped declarations, read `semantic impact` separately from
`generated-artifact impact`. Semantic impact comes from the checked dependency
graph and names previous/current aggregate, workqueue, read-model query-position,
and derived projection consumers. It prints complete logical roots and separate
consumer-build, event-history, snapshot-hydration, queued-job-history, query-API,
projection-handler, and replayable-rebuild consequences. The one service-wide
structural-conformance role remains independent. Artifact impact reports which
generated bytes actually changed, distinguishing aggregate modules,
`StructuralConformance`, and `BehaviorSourceMap`. A file disposition never adds
a semantic consumer. In particular, moving otherwise unchanged source text may
change only `BehaviorSourceMap` and report no mapped semantic impact.

Standalone and workspace ledgers persist the source-independent semantic
baseline in a `semantic-impact` row that every ledger must carry. On the first
scaffold into an output directory there is no previous ledger, so the report
says `baseline: none (no previous ledger)` and names only current consumers; it
does not guess that an old consumer set was empty. The successful run writes
the baseline, so a later run can compare both sides.

The ledgers also persist one router-selection snapshot per router. Declarative
selections record `declarative-verified` identity, version, and fingerprint;
custom resolver forms record `custom-unverified` with no fabricated metadata.
A ledger with no router-selection row records no routers. When the
specification gains a router, the next successful scaffold adds its row.

For historical comparison, compile the emitted module in a consumer-owned test
and supply the old codec explicitly. The tool does not discover or fall back to
an old application instance at runtime.

#### Ledger refusals

`scaffold` reads the previous ledger before it writes anything. A ledger it
cannot use stops the run with exit status 1 and an unchanged output tree. The
refusal names the file, the reason (with the line when one row is at fault)
and what to do:

```text
error: scaffold ledger o/keiro-dsl-ledger.context.my-service.txt cannot be used; nothing was written
  line 7: naming edition `idiomatic-v1` is retired
  use keiro-dsl 0.27.0.0 to migrate the ledger before regenerating
```

A ledger in a retired format ends with that pointer to 0.27.0.0. These reason
lines mark a retired format (line numbers vary with the ledger):

```text
line 7: naming edition `legacy-v1` is retired
no `source-language ` row: the ledger records no source language
line 63: `process-reaction ` row for `incident-process` records no reaction version or fingerprint
```

Any other reason means the ledger was edited or damaged, and the last line is
`restore the ledger from version control before scaffolding again`. For
example:

```text
line 1: expected the header `keiro-dsl scaffold record v1`
expected exactly one `layout: ` row, found 2
expected exactly one `semantic-impact ` row, found 0
line 7: unknown naming edition `idiomatic-v3`; expected `idiomatic-v2`
```

An output tree that still holds a sidecar under a name retired in 0.11.0.0 is
refused before any ledger is read, even when the current file also exists:

```text
error: retired sidecar name present -- refusing to scaffold; nothing was written
  o/keiro-dsl-scaffold-record.my-service.txt (current name: keiro-dsl-ledger.context.my-service.txt)
  use keiro-dsl 0.27.0.0 to migrate this output tree; if the current file already exists, remove the retired one
```

A conformance ledger that cannot be used is refused the same way, under the
headline `error: invalid generated conformance package record -- refusing to
scaffold; nothing was written`, followed by its path, the reason and the same
hint. [Workspaces and Generated Code](keiro-dsl-workspaces-and-generated-code.md#scaffold-sidecars)
lists the retired names.

### `accept-conformance`

```text
keiro-dsl accept-conformance FILE --out DIR [--runtime-package PACKAGE] [--module-root PREFIX] [--collocate]
```

After [reviewing a failing test](keiro-dsl-workspaces-and-generated-code.md#review-and-accept-a-fact-change),
accept all current fact changes in one service's existing literal
`KeiroConformance.Expectations` list. Use the same source or workspace,
output root and overrides as for scaffold. A standalone file requires
`--runtime-package`. A workspace can supply it in its manifest.

The command prints the path and counts of added, changed and removed facts,
or `unchanged` for a no-op. Missing ownership evidence, stale generated fact
sources, duplicate keys and unsafe edits cause a nonzero exit without writing.
Inspect the diff and rerun the target. Acceptance leaves witnesses and
generated files untouched.

### `diff`

```bash
cabal run -v0 keiro-dsl -- diff service.keiro --since HEAD^ --explain \
  --deny AggGuardRelationUnknown,AggGuardRemedyUnavailable \
  --report-out build/keiro-diff.json \
  --replay-impact-out build/replay-impact.json
```

`diff` reconstructs the old source or workspace from Git and classifies every
finding across six compatibility surfaces:

```text
private-history-read
old-binary-read-new-events
snapshot-hydration
public-consumer
persisted-identity
consumer-build
```

Mapped findings also receive a separate `semantic impact` block. It summarizes
the checked old/current typed consumers, roots, consequences, and service
conformance role. Queue and query positions stay distinct, and only replayable
catalog projection consumers name a rebuild consequence. It does not replace
the detailed compatibility findings, rollout constraints, or replay report.
`--report-out` appends the same sorted projection under
`semanticImpact` while keeping schema `keiro-dsl/diff-report/1`. Source-only or
ownership-only movement has no mapped semantic-impact entries.

`--deny CODE[,CODE...]` is repeatable and promotes the named advisories to a
failing exit for this invocation only. It accepts only codes that `diff` can
emit; a `check`-only code is refused rather than silently ignored.

Three evolution codes need explicit rollout attention:

- `AggGuardRelationUnknown` is an append-only advisory emitted when live
  emitting sibling remainders are ambiguous. No replay-only twin is guessed;
  review the history and do not deploy until the relation is understood.
- `AggGuardRemedyUnavailable` means a computed replay-only twin failed its
  render, parse, replay-identity, or validation proof. The report deliberately
  omits a paste-ready transition.
- `IntakeIdempotenceModeChanged` is a persisted-identity compatibility break.
  Inbox-table rows and downstream-owned receipts are not interchangeable, so a
  move between `table` and `delegated` requires an explicit cutover.

Changes to a nominal prefix, domain contract, representation, binding,
fixtures, or canonical type are reported at every direct or structural use.
Nested event paths use the private-event context, register paths use the
snapshot context, workqueue fields retain queue rollout consequences, and
command and query paths use consumer-build context; query consequences remain
build-only. Fixture changes are evidence-only, and a nominal `initial` symbol
is not attributed to a nominal nested inside a structural register.

Declarative router changes also receive a separate `coordination impact` block.
It reports old/current verification, identity, version, fingerprint, and mapped
use sites. The JSON form appends the same sorted evidence as optional top-level
`coordinationImpact`; legacy report constructors omit the key. Identity changes,
version decreases, and semantic fingerprint changes without a version increase
are breaking. A changed fingerprint with a version increase, a metadata-only
version increase, a declarative/custom boundary crossing, or an affected mapped
selection dependency is advisory. Coordination-breaking findings participate
in the report headline and command exit status; aggregate `ReplayImpact` remains
a separate unchanged contract.

The headline is `ADDITIVE`, `WARNING`, or `BREAKING`. The default gate includes
all surfaces except `old-binary-read-new-events`; repeat `--gate SURFACE` to add
that or any future optional gate. `--explain` prints paths, failing directions,
rollout constraints, and remedies. `--report-out` writes the stable
`keiro-dsl/diff-report/1` JSON report.

Other options:

- `--emit-goldens DIR` writes old-shape payloads for event version bumps
  without overwriting existing files.
- `--replay-impact-out FILE` writes the replay-neutral or replay-affected audit
  input.
- `--coverage-report FILE` writes the mapped-boundary delta.
- `--fail-on-opaque-increase` fails when the change adds a named opaque
  boundary; it requires `--coverage-report`.

Run `diff` from the Git repository containing the source because `--since`
uses `git show`.
