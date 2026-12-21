---
type: Architecture Decision Record
title: The Language 6 surface is frozen and its capabilities are the profile floor
description: keiro-dsl keeps capability gating but makes the fifteen Language 6 runtime capabilities a floor every registered profile must contain, deletes every capability-absent arm, predecessor parser branch, unproducible grammar type and emitter-less diagnostic code, and keeps the profile identifiers and serialized labels byte for byte.
timestamp: 2026-12-21T21:54:11Z
docId: ADR-71
status: Accepted
date: 2026-12-13
originatingPlan: docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md
---

# The Language 6 surface is frozen and its capabilities are the profile floor

## Context

[ADR-49](0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md) made
Language 6 the only language and decided that predecessor code is deleted, not frozen.
Keiro 0.28.0.0 refuses Languages 1 to 5 before parsing a body. The front end still held
what that refusal made unreachable:

- lifecycle bookkeeping in the language registry;
- about a hundred arms selected when a runtime capability is absent;
- five parser branches selecting a predecessor grammar;
- grammar types the parser can no longer produce;
- ten `DiagnosticCode` constructors with no emitter.

REV-21 found these as F10, F11 and F12. Untested arms on a surface about to be frozen for
1.0 would be frozen with it.

[ADR-16](0016-source-language-provenance-wraps-the-semantic-keiro-dsl-graph.md) defines
the registry. [ADR-18](0018-runtime-semantics-use-capability-profiles-and-frozen-fold-identity.md)
defines capabilities, requires successor profiles to be monotone, and makes each
capability choose a fold segment that is part of replay identity.

## Decision

1. **Capabilities are a floor.** The registry, `LanguageFeature`, `RuntimeCapability`,
   both profile types and `capabilityFoldSegment` stay. `language6RuntimeCapabilities`
   lists the fifteen Language 6 capabilities explicitly. Registration refuses a runtime
   profile that lacks any of them with a `keiro-dsl internal invariant` error, and a test
   pins the floor. Every arm taken when a Language 6 capability is absent is deleted, so
   `runtimeProfileHasCapability` has no caller in `src` or `app`. A successor adds
   capabilities and gates only its new behaviour on them.
2. **Syntax gates stay; predecessor grammar goes.** `requireLanguageFeatureAt`,
   `optionalLanguageFeature`, `languageFeatureKeyword`, `LanguageFeatureRequiresVersion`,
   `--min-language` and `LanguageVersionBelowMinimum` stay, because a gate whose other
   arm refuses is safe under any profile. The five predecessor branches are deleted. The
   two live refusals are reworded without a language number:
   - "aggregate projections do not declare consistency; put `freshness` on the referenced
     readmodel";
   - "projection owners use `delivery = inline | subscription`; replace `feed`".
3. **Profile identifiers keep their bytes.** Language 6 reports
   `keiro-dsl/syntax-profile/5` and `keiro-dsl/runtime-semantics/5`. The suffix numbers
   the profile generation, not the language: Language 6 shipped on the fifth profile
   because its additions needed no new replay-fold identity. The runtime identifier is
   written to every ledger and topology document and checked on read, so renaming it
   would invalidate every ledger for no gain.
4. **Serialized labels keep their bytes.** `LanguageSupport` has the one value `Stable`,
   so `"languageSupport":"stable"` is unchanged. `sourceForm` is the constant
   `declaredSourceForm` (`"declared"`), and the declared version is
   `Just (effectiveLanguageVersion …)`. A test pins both JSON forms. Removing these
   fields from ledgers belongs to plan 360, which owns ledger formats.
5. **Current spellings are kept.** Each has evidence of current use:
   - the scalar workqueue payload form and its `required` keyword: the canonical printer
     writes ` required` after every payload row, and fixtures use scalar rows;
   - `resolve stable via read-model|hole`: eight fixture files use it;
   - `operation … query … consistency`: fixtures write `consistency Strong` twelve times.

   The authoring skill documents them. The constructor `LegacyQueueScalar` is renamed
   `ScalarQueuePayload`, so the word "legacy" is not frozen onto a current form.
6. **Every diagnostic code has an emitter.** A test reads the sources and fails, naming
   the constructor, when a code occurs only in its declaration or `diagnosticOrigin`.
   `retiredDiagnosticCodes` pairs each deleted name with 0.29.0.0. `--deny` of a retired
   name prints a notice and is ignored for that release, and the next release rejects
   it.
7. **One addition after the freeze.** On 2026-12-20 the project owner decided that
   Language 6 gains one syntax feature, `NaturalWrapperSyntax`, for checked arithmetic on
   lossless `Natural` wrappers. This is one exception to the freeze and to ADR-16's rule
   that a released language is not widened. Both rules otherwise stand. It rests on four
   properties, which [ExecPlan 367](../plans/367-support-checked-arithmetic-on-natural-wrappers-in-aggregate-writes.md)
   proves:
   - Every source the previous binary accepts produces the same output, reports and
     generated files. Every source it refuses is refused with the same diagnostic, unless
     the source contains a new marker.
   - The new behaviour is reachable only through a `natural-arithmetic` clause, which no
     previously accepted source can contain.
   - No profile identifier, runtime capability, global fold segment, serialized label or
     ledger header changes.
   - A binary without the feature refuses a source that uses it.

   The cost is that `language keiro-dsl 6` and `keiro-dsl/syntax-profile/5` no longer name
   one grammar across releases. A source that uses the feature needs the first keiro-dsl
   release that contains it.

### Symbols removed, and their replacements

- `Keiro.Dsl.LanguageVersion`. With no replacement:
  - `LanguageMaturity`, `LanguageLifecycle`;
  - the `LanguageDefinition` fields `predecessor`, `maturity` and `lifecycle`;
  - the `LanguageSupport` constructors `CompatibilityOnly` and `Candidate`;
  - `languageFeatureMinimumVersion`.

  With a replacement:
  - `currentAuthoringLanguageVersion` → `currentStableLanguageVersion`;
  - `sourceFormText` → `declaredSourceForm`;
  - `declaredLanguageVersionMaybe` → `Just . effectiveLanguageVersion`.
- `Keiro.Dsl.IdDomain`: the five selectors take no language contract and return
  `IdDomainContract` instead of `Maybe IdDomainContract`.
- `Keiro.Dsl.NominalType`, `Keiro.Dsl.RouterSelection`, `Keiro.Dsl.Scaffold`: the
  functions that took a language contract or `CheckedService` only for a capability test
  no longer take it. Removed with no replacement:
  - `SelectionCapabilityUnavailable`;
  - `LegacyUnrestrictedTextDomain` and `TypeIdTextDomain`;
  - `Agg.languageContract`.
- `Keiro.Dsl.Grammar`: `EAtom`, `Atom`, `Consistency`, `ProjectionSpec.consistency` and
  `RmFeed` are removed with no replacement, because the parser never produced them.
  `ReadModelNode.group` is `Name`. `LegacyQueueScalar` is now `ScalarQueuePayload`.
- `DiagnosticCode`: these are removed and listed in `retiredDiagnosticCodes`:
  - `DeprecatedLanguageVersion`;
  - `MappedNominalLeafRequiresLanguage`, `MappedQueueLoweringPending`,
    `MappedReadModelLoweringPending`;
  - `RmConsistencyConflict`, `RmInlineFeedUnreferenced`, `RmInlineSubscriptionIgnored`,
    `RmScopeWithoutStrong`, `RmStrongInlineOnly`;
  - `RouterSelectionCapabilityUnavailable`.

The keiro-dsl changelog names each with its old and new type.

## Consequences

- Each milestone was checked by a capture comparison:
  - It ran `check`, `pretty`, `topology`, `inspect` and `scaffold` with the baseline
    binary and the candidate over every `.keiro` and `.keiro-workspace` fixture.
  - Output, exit status, reports and every written file were identical. The only
    differences were the two reworded refusals on the two fixtures that pin them.
  - `conformance-corpus-policy` regenerated every committed corpus and its scaffold
    ledgers with no difference.
- Fold identity is unchanged. `capabilityFoldSegment` and `runtimeProfileFoldSegments`
  were not edited, and `FrontendProfiles` pins both fold segments.
- No retained data is read by the removed code. Ledgers, check reports and topology
  documents keep their bytes, and stored events, snapshots and wire formats come from
  generated code proven byte-identical.
- ADR-16's support and maturity paragraph and ADR-18's monotonicity sentence now point
  here. Monotonicity is enforced at registration rather than assumed.
- The first successor language must add a refusal fixture for each new syntax feature,
  as ADR-16 requires. It gates new runtime behaviour on new capabilities, and a
  candidate language adds `LanguageSupport` constructors back in a major release.
- Known library dependents, from `mori registry dependents shinzui/keiro --packages`:
  `mori://shinzui/kotei` (`kotei-core`, a development dependency) depends on the
  `keiro-dsl` package. Several other projects declare project-level dependencies on
  Keiro without naming a `keiro-dsl` package. The removed exports were predecessor or
  lifecycle helpers with no Language 6 use.
- The `guard false` coverage gap recorded in plan 359 (a Language 6 `guard false` is
  reported as unknown coverage rather than partial) is unchanged here and stays with its
  owner.
