---
type: Architecture Decision Record
title: Runtime semantics use capability profiles and frozen fold identity
description: Released runtime behavior is selected by explicit monotone capabilities, while replay identity is derived by a total frozen encoder and a fold-only FNV-1a-128 digest.
timestamp: 2026-12-21T23:15:00Z
docId: ADR-18
status: Accepted
date: 2026-08-02
---

# 18. Runtime semantics use capability profiles and frozen fold identity

Date: 2026-08-02

Status: Accepted


## Context

The released-language registry once represented runtime behavior with opaque
identifier strings. Each semantic consumer maintained its own string comparison
or membership list for generated-ID admission, nominal equality, contract-ID
admission, and strict validation. Adding a successor could therefore omit one
list and silently fall back to legacy behavior.

Aggregate fold identity had two related hazards. An unknown runtime-semantics
string minted a new fold segment by default, even when the successor changed no
replay behavior, and the pre-hash surface reused the human-facing pretty
printer. Version registration or presentation-only rendering edits could thus
invalidate snapshots without an intentional fold migration. Resolution failures
could also omit canonical segments, and replay comparison paired same-command
siblings in declaration order.


## Decision

Every released registry row selects a private `RuntimeSemanticsProfile` with a
stable serialized identifier and an explicit set of `RuntimeCapability` values.
Consumers query named capabilities rather than identifiers. Released successor
profiles are monotone, enforced by a registry test. Since [ADR-71](0071-the-language-6-surface-is-frozen-and-its-capabilities-are-the-profile-floor.md), registration
also refuses any profile that lacks the fifteen Language 6 capabilities, so code
needs no arm for an absent Language 6 capability.

Each capability exhaustively chooses `Just segment` or `Nothing` for aggregate
fold identity. Profile segments are the deduplicated ascending union. Adding a
capability is therefore a compile-time obligation to decide whether it changes
replay behavior; there is no unknown-identifier fallback that creates identity.
Capabilities for generated-ID admission and exact nominal equality share the
released runtime-semantics-2 segment. Contract-ID admission and strict surface
validation deliberately contribute no aggregate fold segment.

Candidate Language 6's `BareStructuralMappings` capability also contributes no
profile fold segment. The capability authorizes checked syntax and lowering; each
aggregate's existing mapped shape, binding, initial-value, and use-site surfaces
already carry the replay-relevant identity. Services that do not use a bare
declaration therefore keep byte-identical fold fingerprints when the monotone
profile gains this capability.

Candidate Language 6's `CalendarDayMappings` capability likewise contributes no
profile fold segment. It authorizes the checked `Day` structural leaf and complete
lowering through the frozen `keiro-core/calendar-day/1` codec. The calendar policy
identity is embedded in the mapped wire expression, so an aggregate that actually
uses `Day` acquires replay-visible identity through its mapped surface while every
unrelated aggregate retains its existing fold bytes. A future calendar policy must
use a new identity and cannot be hidden behind the same capability or Haskell type.

Candidate Language 6's `TextSetMappings` capability also contributes no profile fold segment.
It authorizes the checked `Set Text` structural leaf and complete lowering through the frozen
`keiro-core/text-set/1` quotient. The mapped wire expression embeds that policy identity in a
token distinct from `list(text)`, so only declarations that use the set acquire new replay-visible
identity. A future ordering, duplicate-admission, or normalization policy uses a new identity;
changing the capability or Haskell `Set` implementation cannot silently redefine v1 bytes.

Candidate Language 6's `RefinedBase16Mappings` capability also contributes no profile fold segment.
It authorizes the explicit refined declaration and complete lowering through the frozen
`keiro-core/base16-bytes/1` policy. The mapped wire expression uses a token distinct from text,
nominal text, and opaque codecs and embeds the policy identity. Consequently only declarations that
use the refinement acquire the new replay-visible surface, while unrelated fold bytes stay stable.
Uppercase input normalization does not change decoded bytes or content-derived identity; any change
to admission or canonical output requires a new policy token and retained historical reader.

Persisted pre-hash bytes come only from `Keiro.Dsl.CanonicalEncoding`, whose
expression and transition representations are frozen by complete surface
goldens. Presentation pretty printing may evolve independently. Fold surface
construction is total: type-graph, nominal, register, guard, and event-output
resolution failures return `FoldSurfaceError`, which diff, replay-impact,
workspace, CLI, and scaffold planning propagate or refuse before output.
Ordinary diff and replay-impact analysis share one structural transition-family
partition keyed by mode, source, and command. Each family sorts by frozen
canonical transition bytes and cancels exact values as a duplicate-aware
multiset before either consumer classifies the remainder. Replay impact then
classifies generated live transitions by replay body. Exact remainders select
affected bodies, but every original sibling for each selected body participates
in the complete guard union. Top-level disjunction alternatives are flattened,
sorted, and deduplicated for comparison only; frozen canonical transition bytes
remain unchanged. The same directional syntactic implication fragment proves
preservation for diff and replay impact. Replay-only and no-emit comparison keep
their independent structural treatment. Source location, declaration order,
and forward-only domain outcomes do not participate in exact cancellation or
body identity.

Cross-revision replay comparison resolves both complete real aggregates against
their own checked services before comparing evidence. It never attaches old
transitions to new command, event, state, or type declarations. A valid removal
therefore yields compatibility findings and replay targets rather than an output
resolution error. Genuinely invalid inputs still fail explicitly.

Private fold evidence shares the frozen renderer's segment constructors and
separates aggregate-wide state/register/runtime dependencies, event nominal
uses, and dependencies of retained structural replay bodies. Body evidence
includes resolved output ownership, referenced-rule closure, and nominal
equality contracts, including retained equality expressions that now resolve to a
different type. A removed body needs only old evidence; added bodies do not
select prior history. Guard loosening may drop dependencies without changing
retained ones. Aggregate-wide changes conservatively select all old events and
snapshot streams; local changes retain event-level attribution. Hand-owned output obligation keys include guard provenance; comparison retains
resolved ownership while guard coverage remains the replay-body analysis's
responsibility. The persisted renderer keeps the full original keys. This comparison
projection is not a new persisted encoding or public API. Its refactoring must
leave every unchanged canonical fold surface and digest byte-identical.

Aggregate fold identity uses a dedicated FNV-1a-128 fold over the canonical
UTF-8 octets. The offset basis, prime, XOR-then-multiply order, and modulo-2^128
arithmetic follow [RFC 9923](https://www.rfc-editor.org/rfc/rfc9923.html); the
result is exactly 32 lowercase hexadecimal characters. This function does not
replace the independent 64-bit read-model shape, mapped-wire, or behavior-key
identities. The width migration is a coordinated pre-`0.9.0.0` snapshot
invalidation and is not a cryptographic security claim.

Identity and evolution APIs require `CheckedService`, retaining the effective
profile alongside the semantic graph. The misleading `Spec`-only fingerprint,
diff, replay-impact, and nominal-equality wrappers are removed; an intentional
legacy caller must cross `legacyCheckedService` explicitly.

`CheckedService` is also the sharing point for pure whole-spec analyses. It is
opaque, retains one lazy resolved type graph derived from its spec, and excludes
that derived value from equality, display, and serialization. Check and scaffold
consumers read the shared graph instead of resolving independently. A caller that
needs a modified graph must use `checkedServiceWithSpec`, which preserves the
effective language contract and constructs a fresh lazy analysis; record updates
cannot pair a replacement spec with stale derived state.


Candidate Language 6 mapped construction adds syntax to profile 5 without a new
global runtime capability or fold segment. Canonical expressions render complete
write RHSs as `initial` and `mapped(child)`. Only a transition using a lift appends
one `mapped-write-lifts=` field after its existing fields. Its compact JSON array
contains `[register,mapped-name,source-type,function,version]` tuples in write order,
with JSON string escaping; fixture names and source locations are excluded. No empty
field is appended, preserving every lift-free canonical surface and digest.

Construction-aware replay comparisons resolve the old and new complete folds against
their own checked declarations. If either aggregate uses construction and those
surfaces differ, select all its old event types and snapshot streams, unioning normal
decode impact. Equal surfaces retain normal transition/decode selection. Aggregates
using neither form retain the existing body/dependency algorithm. Unused declaration
lifts and cases-only edits remain replay-neutral; actual invalid writes return
`FoldWriteResolutionFailed`. Lift metadata is explicitly a consumer-build advisory;
only aggregate use independently creates the fold/snapshot advisory. Removing a lift
or changing its source with a corresponding write remains a valid comparison, never
an unresolved hybrid of old expressions and new declarations.


Checked arithmetic on `Natural` wrappers follows the same pattern: a syntax feature, no
runtime capability and no global fold segment. Only a transition with such a write appends
one `natural-wrapper-writes=` field, after `mapped-write-lifts=`. Its compact JSON holds the
policy token `keiro-dsl/natural-wrapper-arithmetic/1` and, for each such write in order, the
register and the resolved term: operator, ordered operands, literals and result, with the
mapped name, canonical type, binding symbol, binding version and witness symbol of every
wrapper involved. `as Type(...)` records both identities. A change to the arithmetic itself
needs a new policy token.

The source text of `reg.count + 1` does not name its witness, so the resolved term is the
only place a witness change can reach replay identity. Two rules follow. The same encoding is
part of transition-body evidence, not only of the canonical surface, so a used witness change
selects histories in ordinary replay analysis as well. And a new wrapper write form is
admitted only in the change that encodes it. Unused declarations add nothing.


Candidate Language 6 explicitly gates mapped structural enum equality with
`StructuralEnumEqualityGuards`. The capability adds no global fold segment. An
aggregate using the equality contract contributes a distinct
`structural-enum-equality-use:` segment containing the
`keiro-dsl/structural-enum-equality/1` policy and declaration, owner, binding,
canonical-type, and sorted constructor/wire facts. Locations and fixture labels
are excluded. Aggregates using mapped enums only as data preserve the existing
canonical fold surface and digest. Constructor declaration order is not identity.

Scaffold and workspace ledgers expose a separate `structural-enum-equality` row;
nominal equality provenance is not reused for structural mappings. Existing mapped
use-site, diff, and replay evidence still own binding, wire, and snapshot impact.
Removing a native bridge requires separate event-codec, register-layout, fold, and
snapshot qualification even when its strings agree. A changed fold discriminator
requires snapshot rebuild from supported event history.

## Consequences

- Registering a successor cannot silently inherit legacy semantics because each
  consumer names the capability it requires and monotonicity is tested.
- A non-fold capability does not invalidate snapshots; adding any capability
  requires an explicit fold-segment decision.
- Calendar-day syntax does not globally invalidate snapshots. Its frozen codec
  identity enters only the mapped wire surfaces that use it, and a policy change is
  compatibility work rather than a profile-wide fold-version shortcut.
- Structural text-set syntax likewise leaves unrelated aggregate fingerprints unchanged;
  its versioned codec identity enters only mapped wire surfaces that use the set.
- Refined base16 syntax leaves unrelated aggregate fingerprints unchanged; its versioned policy
  enters only mapped declarations that use the byte refinement.
- Pretty-printer changes do not alter persisted replay identity. Changing the
  canonical encoder or digest remains an explicit, golden-backed migration.
- Invalid semantic graphs cannot receive truncated fingerprints or partial
  diff, replay, workspace, CLI, or generated output.
- Replay-impact classification is invariant under sibling declaration order.
- An identical transition family cannot be replay-neutral while independently
  appearing as a guard change; both projections consume the same exact
  remainder.
- A cancelled sibling can still cover an affected guard alternative because
  body classification recovers complete family membership after work
  selection. Split and merged explicit unions therefore agree across ordinary
  diff and replay impact without changing frozen fold bytes.
- One checked service resolves its type graph at most once across validation,
  planning, generation, conformance, and record construction. Derived analysis
  cannot become stale when a caller replaces the spec.
- The FNV-1a-128 migration invalidates every earlier aggregate snapshot once.
  Events remain authoritative and full replay repopulates compatible caches.
- FNV remains a deterministic change detector, not an authentication or
  adversarial-integrity mechanism.


## Related decisions

- [ADR 0003](0003-snapshot-compatibility-is-a-three-component-discriminator.md)
  defines where aggregate fold identity participates in snapshot admission.
- [ADR 0004](0004-evolution-changes-are-gated-at-the-earliest-sound-boundary.md)
  defines refusal at the earliest boundary holding enough evidence.
- [ADR 0016](0016-source-language-provenance-wraps-the-semantic-keiro-dsl-graph.md)
  defines the released-language registry and checked service boundary.
