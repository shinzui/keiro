---
type: Architecture Decision Record
title: Generated sidecars use role-bearing names and forward-compatible ledgers
description: Keiro DSL names machine history as explicit-slot ledgers, names pasted build metadata as Cabal fragments, and migrates old names only through an explicit lossless apply step.
timestamp: 2026-12-13T04:10:00Z
docId: ADR-22
status: Accepted
date: 2026-08-05
---

# 22. Generated sidecars use role-bearing names and forward-compatible ledgers

Date: 2026-08-05

Status: Accepted


## Context

A scaffold run writes both machine-owned history and human-facing build guidance
beside generated Haskell. The historical names inverted those roles: files named
`record` were parsed on every later run, while files named `manifest` were only
Cabal text for a person to paste. The authored `.keiro-workspace` input was also
called a manifest, giving one word three incompatible meanings.

Renaming machine history without a migration would be destructive. An old-name
tree would look history-free, silencing stale, drift, and ownership-move evidence
and possibly reopening one-shot adoption. The conformance package also used a
stricter whitespace-split record format than workspace history: a future row
invalidated the whole file, and a legal relative path containing a space could
not round-trip.


## Decision

**Every generated sidecar name states its role.** Machine-read history uses the
`ledger` stem. Standalone and workspace histories occupy explicit literal slots:
`keiro-dsl-ledger.context.<context>.txt` and
`keiro-dsl-ledger.workspace.<service>.txt`. Conformance-package history is
`keiro-dsl-conformance-ledger.txt`. Human-pasted build metadata is named
`keiro-dsl-cabal-fragment.context.<context>.txt` or
`keiro-dsl-cabal-fragment.workspace.<service>.txt`. The authored
`.keiro-workspace` input remains the workspace manifest, and the one-shot
`keiro-dsl-migration-report.workspace.<service>.txt` keeps its accurate name.

The explicit `context` and `workspace` segments make the current ledger and Cabal
fragment namespaces disjoint by construction. `Ledger` also communicates the
operational contract: the file is machine-owned, committed when it represents a
committed scaffold history, not hand-edited, and never casually discarded.

*Amended 2026-12-13 by [ADR-72](0072-the-keiro-dsl-library-is-a-named-module-list-and-scaffold-ledgers-are-a-frozen-row-contract.md):*
releases after 0.28.0.0 do not rename sidecars. An output tree holding a name retired in 0.11.0.0
is refused before any write, even when the current file also exists, and the refusal names each
file with its current name and points to `keiro-dsl` 0.27.0.0. `--apply-name-migrations` is
removed, and `.keiro-dsl-name-migrations/` is never read, written or deleted. The ledgers keep
the forward-compatible rule below, and ADR-72 lists the rows each reader requires, the rows it
treats as optional, and the rows it ignores. The `semantic-impact` row is now required, so a
ledger without it is refused rather than read as legacy evidence. Where the paragraphs below
describe migration or legacy evidence, they describe 0.28.0.0 and earlier.

**Old names migrate through a refusal and an explicit apply step.** If any old
sidecar is present, ordinary scaffolding lists the required moves and writes
nothing. `scaffold --apply-name-migrations` performs the reviewed moves. An
old-only file is renamed; when both old and current names exist, the current file
remains authoritative and the old bytes are retired under
`.keiro-dsl-name-migrations/sidecar-v1/`. A pre-existing retirement destination
is a conflict rather than overwrite authority. Repeating the migration plans no
further move.

Workspace adoption reads the current context ledger and appends `superseded-by:`
to the adopted ledger. A context ledger under the historical record name needs
the 0.27.0.0 migration before a workspace can adopt it. Sidecar name migration
leaves the marker alone. It records the import of context history into the
workspace ledger.

**Every machine-read sidecar has an extension-tolerant durability contract.** The
conformance ledger begins with `keiro-dsl conformance ledger v1`, retains its
service-key, runtime-package, and facade-module scalar rows, and represents files
as typed rows with single-line JSON payloads. Unknown row kinds and unknown JSON
keys are ignored. Known rows still reject corruption, unsafe relative paths,
case-folded duplicate paths, and a service-key mismatch. Use the 0.27.0.0
migration to convert a historical conformance record before scaffolding again.
If a current conformance ledger already exists, sidecar migration can move the
duplicate record to the retirement slot without reading it.

Scaffold ledgers must explicitly record source language, semantic contract and
generated Haskell naming edition. Workspace ledgers contain a separate language
row for each member. If any required row is absent, regenerate the ledger
with Keiro 0.27.0.0 before applying the pre-1.0 compatibility cutoff. Use the
existing output directory so regeneration can preserve application-owned
files.

Standalone and workspace scaffold ledgers additionally carry at most one
`semantic-impact` row with a canonical single-line JSON payload. Unknown row
kinds and unknown JSON object keys remain ignorable. A present known row is
strict: duplicate declaration keys, duplicate typed consumers, duplicate root
evidence or consequences, unknown known surface/consequence tags, partial
surface evidence, disagreement among consumers/evidence/consequences and the
service inventory, or malformed declaration identities invalidate the ledger
before any scaffold write. Root evidence distinguishes queue, query position,
event, snapshot, and projection consumers and carries complete logical paths;
projection evidence also freezes operational group/target/observer/replay facts.
Every current writer emits the row with `mappedSurfaceEvidenceVersion: 1`,
including for an empty mapped inventory. The marker distinguishes a known-empty
current graph from pre-feature history even though both have no declaration
rows. Its absence is therefore reserved for legacy evidence and means “baseline
unavailable,” not “no mapped impact.”

Typed read-model queries use the same additive-history rule. Every current standalone and
workspace writer emits a `query-contract-baseline v1` marker and one canonical `query-contract`
JSON row per read-model input/result position, including its mapped dependency closure. Absence of
the marker means only that the old ledger cannot prove a previous query API; it never means the
legacy placeholder was `()`. Generated `QueryContract` modules are replaceable, but
`ReadModelHoles` remains create-once. When a retained legacy hole still owns local query aliases,
the scaffold report names the hand-owned file, the aliases to remove, and the generated import to
add; it never parses or rewrites application Haskell.


## Consequences

- A filename alone distinguishes machine-owned history from human-facing build
  guidance and authored workspace input.
- Existing output cannot silently present as fresh after an upgrade. Operators
  receive a complete, reviewable move list before any write.
- Duplicate historical evidence is retained without weakening the current
  ledger's authority or overwriting prior backups.
- Future conformance-ledger extensions do not break older readers merely because
  they add a row kind or JSON key, while invalid known data remains a refusal.
- Semantic-impact history extends the same rule: old readers ignore the new row,
  current readers distinguish absent legacy evidence from a present empty
  inventory, and corrupted known evidence refuses before generation.
- `Refusal`, `ScaffoldReport`, and `WorkspaceScaffoldReport` gain public sidecar
  migration surfaces, so exhaustive library consumers must update.


## Alternatives considered

**Use a `lock` stem.** Rejected because ecosystem lockfiles are conventionally
regenerable. Deleting these files destroys ownership and drift history, so
`lock` would encourage the wrong recovery action.

**Distinguish context and workspace by segment count.** Rejected because literal
slot segments make collision-freedom visible and structural instead of depending
on a written parsing argument.

**Silently read old names and append `superseded-by:`.** Rejected because an
explicit refusal proves the old tree cannot be mistaken for fresh, handles the
both-names-present case, leaves no misleading old-name file in the active tree,
and preserves the adoption marker's single meaning.

**Keep the old conformance format during the rename.** Rejected because the
rename already creates the compatibility boundary; converting once in that
window avoids a second migration while aligning all machine history with the
same forward-compatibility rule.


## Related decisions

- ADR 0015 defines workspace-keyed history, per-module attribution, and adoption.
- ADR 0019 defines the generated-name migration rail reused by sidecars.
- ADR 0020 defines the runnable service conformance package whose ledger follows
  this durability contract.
- [Plan 198](../plans/198-rename-keiro-dsl-sidecars-to-explicit-slot-ledger-names-with-one-durability-contract.md)
  implements this decision and closes
  [IR-19](../improvement-requests/give-keiro-dsl-generated-sidecars-honest-names-and-one-durability-contract.md).
