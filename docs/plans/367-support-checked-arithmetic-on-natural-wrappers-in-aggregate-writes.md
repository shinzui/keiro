---
id: 367
slug: support-checked-arithmetic-on-natural-wrappers-in-aggregate-writes
title: "Support checked arithmetic on Natural wrappers in aggregate writes"
kind: exec-plan
created_at: 2026-12-18T15:24:03Z
intention: "intention_01ma4w178yesgb59wscjzvktyy"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-18T15:24:03Z
---

# Support checked arithmetic on Natural wrappers in aggregate writes

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

[IR-73](../improvement-requests/support-checked-arithmetic-on-natural-wrappers.md) asks
for a count that can be incremented and a difference that bottoms out at zero.
An aggregate is a state machine. A register is a typed piece of state, and a
write computes its next value from the current registers and command. A wrapper
gives an unbounded nonnegative integer (`Natural`) a domain name such as `Count`,
`Level` or `Gap`. Two such names can have exactly the same storage and still
mean different things.

After this change an author can opt a lossless wrapper into checked writes,
run strict checking, generate Haskell and replay the stored events to recover
the same typed values. These are the proposed Language 7 examples. The two
difference writes illustrate alternative destinations.

```text
write criterionCount := reg.criterionCount + 1
write levelDelta := cmd.targetLevel - reg.acceptedLevelHigh
write gapSize := as Gap(cmd.targetLevel - reg.acceptedLevelHigh)
```

A target of 2 and an accepted level of 3 must yield zero. The generated
consumer must also prove this rule for arbitrary inputs using Z3, the solver
that checks whether any assignment of numbers can violate a claim.


## Progress

- [ ] 1. The released runtime builds with Keiro and a typed consumer demonstrates exact addition and floored subtraction.
- [ ] 2. A successor language selects the new contract explicitly while Language 6 source, output and retained history keep their meaning.
- [ ] 3. A declared count passes strict checking, compiles and increments through a generated register write with binding agreement checked.
- [ ] 4. Same-domain subtraction and explicit gap construction compile, unsafe cases fail early and changes to used arithmetic affect replay identity.
- [ ] 5. Generated execution, persisted replay and solver results agree across the acceptance cases, with documented authoring and passing regression checks.


## Surprises & Discoveries

On 2026-12-18 at `4b9fe36c`, a fresh Nix-shell build of the 0.28.0.0
executable reproduced the request in temporary single-aggregate sources
using a one-field structural record. Strict checking with the Language 6
minimum gave the following results.

```text
plain Natural increment and difference     OK
wrapped count + 1                          AggregateExpressionWriteTypeMismatch
same-wrapper subtraction                   AggregateExpressionOperatorUnsupported
mapped(reg.criterionCount.value + 1)        AggregateExpressionMappedLiftProjectionUnsupported
cmd.targetLevel - reg.acceptedLevelHigh.value
                                           AggregateExpressionWriteProjectionUnsupported
guard reg.criterionCount >= 1               AggregateExpressionOperandTypeMismatch
guard reg.criterionCount.value >= 1         OK
```

The plain control also scaffolded. The published wrapper API became available
during review. Both registry entries now list 0.10.0.0, and the upstream tag
`v0.10.0.0` resolves to `4e04cf85de3982eb960e73e2b79f5ef083503d7a`.
The earlier release note in `mori://shinzui/keiki/okf/improvement-requests/concepts/IR-10`
still describes the work as unreleased. Keiro currently excludes 0.10.

A Cabal dry run with copies of the project manifests, 38 adjusted dependency
bounds across five packages and both published 0.10.0.0 archives resolved
all components including tests and benchmarks. Compilation of the upgraded
Keiro project remains a milestone 1 check.

A disposable consumer built from the 0.10.0.0 Hackage archive under
Z3 4.16.0 proved increment by one. A second probe used the same constructor
derivation and builder as generated aggregates, a Level command field, a
Level register and a Gap destination without a numeric instance. Default
validation returned no warnings. Observing the actual update produced the
following results. This establishes feasibility before Keiro integration.

```text
(target, high)       forward / replay
(5, 3)               Gap 2 / Gap 2
(3, 3)               Gap 0 / Gap 0
(2, 3)               Gap 0 / Gap 0
(2^130, 3)           Gap (2^130 - 3) on both paths
both branches        ExactTranslation, VerifiedSatisfiable
both violations      ExactTranslation, VerifiedUnsatisfiable
```


## Decision Log

2026-12-18. Propose an opt-in Language 7 candidate for the next breaking
development window. Language 6 is frozen. This plan does not authorize a
release, change the default language or migrate a consumer. Until the project
opens the successor surface, the dependency experiment can run separately.
Do not widen the stable profile to make the examples pass.

2026-12-18. Limit the first declaration to the structural record shape in
the request with one required direct Natural field. Require an owner-supplied
typed witness, meaning evidence that every Natural can be represented and
recovered without loss. Use the existing binding version for owner changes.
A shape, a write lift or a Haskell numeric instance alone grants no arithmetic.
Keep the existing field projection in the publication guard and use the
declared zero initial value for reset. Direct wrapper comparisons, general
casts, multiplication and arbitrary projected writes are outside this request.

2026-12-18. Reserve the explicit result form for a whole write of a difference
between two roots of one eligible type. Require the written type name to match
the destination exactly. This makes the intended change of domain visible and
keeps `mapped(...)` solely under its existing scalar construction contract.


## Outcomes & Retrospective


## Context and Orientation

The motivating consumer is
`mori://shinzui/keiei/plans/16-close-the-scalar-audit-and-qualify-the-integrated-service`.
Its revision mapping was a reproduction aid. Create independent Keiro fixtures.
[Plan 267](267-add-safe-mapped-register-construction-to-declared-transitions.md)
added target-owned `initial` and `mapped(...)` writes. A write lift is a
consumer function from a scalar into its target. The generator calls it via
`K.TApp1`, which hides the computation from the solver. [Plan 352](352-plan-transducer-imports-for-write-expression-root-types-to-fix-bug-16.md)
and [BUG-16](../bug-reports/16-check-crashes-on-a-mapped-register-projection-in-a-write-expression.md)
explain why recovering a scalar via a field selection in a write is unsafe.
Default transducer validation rejects that operation even if Haskell compiles.

[ADR-12](../adr/0012-structural-consumer-mappings-use-one-schema-authority-and-total-bindings.md)
requires the declared shape to own the event format and conversion between
shape and domain to work in both directions for every value.
[ADR-46](../adr/0046-nominal-declarations-are-structural-leaves-with-keiro-owned-admission.md)
keeps a named scalar distinct from a direct field.
[ADR-17](../adr/0017-aggregate-transitions-have-explicit-generated-or-hole-behavior-ownership.md)
keeps declared writes generated. A Hole is a hand-written replacement for
behavior and cannot take over these writes.
[ADR-4](../adr/0004-evolution-changes-are-gated-at-the-earliest-sound-boundary.md)
places source errors in checking, Haskell signature errors in compilation
and runtime agreement in executable tests.

[ADR-16](../adr/0016-source-language-provenance-wraps-the-semantic-keiro-dsl-graph.md)
selects the language before parsing the body and requires one effective
language per workspace. [ADR-49](../adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md)
and [ADR-71](../adr/0071-the-language-6-surface-is-frozen-and-its-capabilities-are-the-profile-floor.md)
keep 6 as the supported baseline and its fifteen runtime capabilities as
the minimum for a successor. [ADR-69](../adr/0069-language-6-source-meaning-is-independent-of-declaration-order-and-formatting.md)
requires order-independent parsing and faithful printing.
[ADR-72](../adr/0072-the-keiro-dsl-library-is-a-named-module-list-and-scaffold-ledgers-are-a-frozen-row-contract.md)
protects library users and the file format recording prior scaffolds.

A fold reconstructs state by applying events. Its fingerprint identifies
the replay behavior. [ADR-18](../adr/0018-runtime-semantics-use-capability-profiles-and-frozen-fold-identity.md)
requires explicit capability decisions and stable canonical bytes independent
of formatting. [ADR-3](../adr/0003-snapshot-compatibility-is-a-three-component-discriminator.md)
requires cached state to match codec version, register layout and state/fold
identity. A change to arithmetic may invalidate a snapshot while preserving
the event format.


## Plan of Work

### 1. Qualify the runtime boundary

Recheck the registry and tags with the first command group below. The matching
packages are `mori://shinzui/keiki/packages/keiki` and
`mori://shinzui/keiki/packages/keiki-codec-json`. Inspect the exposed
`Keiki.Core` and `Keiki.Symbolic` interfaces via Mori. The upstream implementation
is `mori://shinzui/keiki/plans/92-preserve-total-and-symbolic-arithmetic-for-natural-wrappers`.
Use the public 0.10 series together, with bounds `>=0.10 && <0.11` on the
direct dependencies in `keiro-core/keiro-core.cabal`, `keiro/keiro.cabal`,
`keiro-dsl/keiro-dsl.cabal`, `keiro-ops/keiro-ops.cabal` and
`jitsurei/jitsurei.cabal`. Reconcile `mori.dhall`, the literal bound used by
the dependency removal test in `scripts/run-buck2-conformance.py`, package
changelogs and any active build constraints. Check the generated consumer's
actual dependency solution as well. Preserve historical benchmark records.

Build all components. Audit exhaustive term matches and any symbolic
environment construction for the two new term constructors and changed
slot identity. Run the existing scalar and construction consumers. In
`keiro-dsl/test/Main.hs` add a small public API proof with separate owner
types, a private constructor, a register read and a command field from a
generic record constructor. Require exact translation and zero for 2 minus 3
even with a derived `Num` instance. Include one wrapper without `Num`.
Proceed when the dependency solution, existing consumers and proof pass.
A failed or conservative proof blocks admission.


### 2. Select a successor without changing Language 6

Record the successor decision in the language ADRs when the breaking window
opens, including the limited exception to the Language 6 coverage policy.
In `keiro-dsl/src/Keiro/Dsl/LanguageVersion.hs` retain the selected version
in `SourceLanguage`, restore candidate support and register 7 with syntax
profile `keiro-dsl/syntax-profile/6` and runtime profile
`keiro-dsl/runtime-semantics/6`. Extend the 6 sets explicitly with
`NaturalWrapperSyntax` and `NaturalWrapperArithmetic`. Give the capability
no global fold segment. Only actual arithmetic uses contribute new bytes.
Keep 6 stable, including its two `/5` identifiers, skeletons and serialized
labels. Keep 1–5 retired and the unregistered sentinel unsupported.

Fix the stable-only selection in `keiro-dsl/src/Keiro/Dsl/Parser/Preamble.hs`
and `keiro-dsl/src/Keiro/Dsl/Parser/Document.hs`. Follow `DeclaredLanguage`
through all callers and JSON readers. Carry the selected contract through
`keiro-dsl/src/Keiro/Dsl/SemanticContract.hs`, `keiro-dsl/src/Keiro/Dsl/Workspace.hs`,
CLI reports, topology, diff and both ledger readers. Reject mixed workspaces
and mismatched version/profile pairs. Guard both parsing and semantic
admission, including programmatically assembled services. Keep the new
feature inaccessible until its complete lowering is in place.

Extend `keiro-dsl/test/Keiro/Dsl/FrontendProfiles.hs` and
`keiro-dsl/test/Keiro/Dsl/ConformanceBaseline.hs`. Allow a named
`candidate-primary` suite in `keiro-dsl/test/conformance-baseline.json` and
`scripts/check-compatibility-retirement.py`, preserving the Language 6
replacement obligations in `docs/maintenance/pre-1.0-compatibility-retirement.json`.
Exercise the policy in `scripts/tests/test_compatibility_retirement.py`.
Pass the frontend, public API and corpus checks below. An unchanged source
under 7 must report candidate 7 and round-trip through pretty printing and
ledger decoding. The same source under 6 retains its fold and stable output.


### 3. Take one count through generation

Start `keiro-dsl/test/fixtures/natural-wrapper-writes.keiro` with this
declaration. Use `keiro-dsl/test/fixtures/mapped-register-construction.keiro`
as the model for the machine. Give the count a zero `initial`, an increment
command, a reset command writing `initial`, and a publication command guarded
by `reg.criterionCount.value >= 1`. Use distinct events with `fields(Command)`
so replay recovers each input from the first emitted event.

```text
language keiro-dsl 7
context natural-wrapper-writes

mapped structural record Count {
  haskell package=keiro-dsl module=Wrapper.Domain type=Count
  binding = "Wrapper.Bindings.countBinding"
  binding-version = "1"
  canonical-type = "wrapper.Count.v1"
  fixtures = "Wrapper.Bindings.countCases"
  initial = "Wrapper.Domain.zeroCount"
  natural-arithmetic = "Wrapper.Domain.countWitness"
  wire object constructor=Count unknown-fields=reject {
    value as "value" : Natural required
  }
}
```

Add an optional, located clause to `keiro-dsl/src/Keiro/Dsl/Grammar.hs`
and `keiro-dsl/src/Keiro/Dsl/Parser/Mapped.hs`. Use the contextual feature
parser and `oneClause`. Preserve it in `keiro-dsl/src/Keiro/Dsl/PrettyPrint.hs`
and workspace location remapping. In `keiro-dsl/src/Keiro/Dsl/TypeGraph.hs`
validate the qualified symbol and admit evidence only for a
`ResolvedStructural` declaration whose resolved `RRecord` has exactly one
required `RNatural` field with no missing-value default. The field name is
immaterial. Reject optional, nested, nominal, multi-field, opaque and refined
forms. In `keiro-dsl/src/Keiro/Dsl/Validate.hs` report the offending row
and include the witness in qualified-name and module collision checks.

In `keiro-dsl/src/Keiro/Dsl/Expression.hs` extend `resolveWriteExpr` with
a write-specific arithmetic path. Start with `+`. Resolve roots against
the actual command and pre-write registers. Pair a nonnegative integral
literal with the other operand's declared wrapper. Store the unbounded
magnitude and wrapper evidence together. A typed scalar variable cannot
stand in for a literal. Require at least one wrapper root and exact
`MappedKey` equality across all wrapper operands and the target. Retain
the existing path for direct scalars and unchanged whole-value writes.
Keep `resolveScalarExpr` for guards, outcomes and lift inputs unchanged.
Never grant all operators by just adding a case to `arithmeticEvidence`.

Have `keiro-dsl/src/Keiro/Dsl/Scaffold.hs` render the checked addition
using the terms under Interfaces and Dependencies. Traverse the typed
children for module references, payload use, term operators and import
planning. A register-only count must compile without an unused command
binder, numeric operator import or unplanned type. Surface witness
obligations in `keiro-dsl/src/Keiro/Dsl/ExplainBindings.hs` and
`keiro-dsl/src/Keiro/Dsl/ScaffoldRun.hs`. The consumer owns the witness
where the constructor is visible. Never generate an implementation in a
module that lacks representation access or overwrite a consumer file.

Create `keiro-dsl/test/conformance-natural-wrapper-writes/Wrapper/Domain.hs`
and `keiro-dsl/test/conformance-natural-wrapper-writes/Wrapper/Bindings.hs`
for private newtypes, canonical type names, initial values, bindings and
wire cases. Register `keiro-dsl-conformance-natural-wrapper-writes` in
`keiro-dsl/keiro-dsl.cabal` using the mapped register construction stanza
with generated warnings treated as errors. Scaffold into that suite, fill
only the hand-owned obligations and add
`keiro-dsl/test/conformance-natural-wrapper-writes/Main.hs` using
`keiro-dsl/test/conformance-mapped-register-construction/Main.hs` as the
runner model. Track the generated files, fragment and ledger in the
existing corpus workflow.

In `keiro-dsl/src/Keiro/Dsl/StructuralConformance.hs` check even unused
declarations. Compare the witness's Natural with the sole field of
`bindingToShape` for each fixture and initial value. Compare the result
of constructing from each test Natural with `bindingFromShape` of that
shape. Run both round trips and include zero, one and a value above a
machine word. A deliberately permuted binding must fail even if it is
invertible. A witness of the wrong Haskell type must fail compilation.
Accept this slice when the generated suite observes a typed Count of
one after increment, the binding checks pass and the negative controls
fail for the intended reasons. Keep the feature in development until
the replay identity work below passes.


### 4. Complete subtraction and protect replay

Add `Level`, `Gap` and a distinct `Revision` to the fixture. Give an
assessment command a Level target, retain the accepted Level in a register
and write both the Level delta and the explicit Gap. In
`keiro-dsl/src/Keiro/Dsl/Parser/Expression.hs` recognize `as Type(...)`
only at a complete write with lookahead for that form. Preserve existing
identifiers. Add a located syntax node and update all consumers found by
the `EWriteMapped` search below, including expression names, precedence,
coverage and non-write refusals. Add the corresponding typed result node.
Use the same domain checks as addition for ordinary subtraction. For the
explicit form, resolve two direct roots of the same opted-in wrapper
independently of the result, require a single subtraction, then check
the named opted-in result against the register. Reject nested conversions,
bare rewrapping, mixed operands, projected inputs and predicate writes.
Retain the two existing projection diagnostic paths recursively.

Emit the distinct result directly from the floored Natural difference.
In `keiro-dsl/src/Keiro/Dsl/CanonicalEncoding.hs` give the explicit form
unambiguous bytes including its type and child. In
`keiro-dsl/src/Keiro/Dsl/FoldEvidence.hs`, `transitionSegment` currently
filters to `EWriteInitial` and `EWriteMapped`. Resolve ordinary arithmetic
writes too. Share one checked encoding across the canonical surface and
`BodyEvidence`, including register, operator, ordered operand and result
identities, witness symbols, binding versions and a fixed policy token
`keiro-dsl/natural-wrapper-arithmetic/1`. Preserve the old bytes whenever
there are no such uses. Propagate resolution failures. Include this evidence
in body merging and comparison in `keiro-dsl/src/Keiro/Dsl/ReplayImpact.hs`
and `keiro-dsl/src/Keiro/Dsl/Diff.hs`. Test both ordinary replay analysis
and the separate whole-surface path selected by an `initial` or lift write.

Extend structural mapping metadata in `keiro-dsl/src/Keiro/Dsl/MappedConsumer.hs`
with an optional witness, omitted when absent. Carry it through
`keiro-dsl/src/Keiro/Dsl/MappedDiff.hs` and
`keiro-dsl/src/Keiro/Dsl/SemanticImpact.hs`, including workspace reports.
An unused witness change warrants rebuilding and checking the binding.
A used witness change must additionally select affected histories and
invalidate stale snapshots, including a command-only operand whose type
is absent from the destination. Test witness-only drift with unchanged
source expressions and stable event bytes. No new event codec is needed.
Accept when both result types compile, the negative matrix below passes,
and these changes are visible in diff, replay impact and snapshot tests.


### 5. Prove the generated behavior and publish authoring guidance

In `keiro-dsl/test/conformance-natural-wrapper-writes/Main.hs` run
generated harness and structural assertions, validate the actual machine,
then inspect the settled typed registers after each command. Round-trip
events through the generated codec before replaying every prefix with
`applyEventsEither`. Compare vertex and every register against forward
execution and full reconstruction. Force the numerical values so a lazy
underflow cannot hide behind a later reset.

Extract the actual update from `edgesOut` by pattern matching `Edge`,
walking `UCombine` and matching each `USet` index against the concrete
generated register list with `IZ` and `IS`. Require each expected slot
exactly once. Build the predicates below inside that match so the term's
hidden input type stays local. Use the generated command constructor and
edge guard. Testing a separately rebuilt expression or just the generated
guard report would miss an incorrect write. Run the full acceptance group.

Document the opt-in, binding laws, supported forms, rejected cases, version
requirements and reset/guard example in `docs/user/keiro-dsl-aggregates.md`,
`docs/user/keiro-dsl-types-and-mappings.md` and
`docs/user/keiro-dsl-reference.md`. Explain that changing an existing
event field from a scalar to a record can change its JSON format and
requires independent compatibility review. Record the public API and
dependency changes in `keiro-dsl/CHANGELOG.md` and `CHANGELOG.md`.
Distill durable mapping, language and fold decisions using
`agents/skills/exec-plan/ADR.md`, maintain `docs/adr/log.md`, and update
the request with evidence only after all three criteria pass.


## Concrete Steps

Run from the repository root. Recheck release availability before editing
bounds. Expect both packages to list 0.10.0.0 as normal and the tag to
resolve to the reviewed commit. If a newer line exists, verify compatibility
before changing this choice.

```bash
mori registry search keiki
mori registry show shinzui/keiki --full
mori registry docs shinzui/keiki
curl -fsSL https://hackage.haskell.org/package/keiki.json
curl -fsSL https://hackage.haskell.org/package/keiki-codec-json.json
git ls-remote --tags https://github.com/shinzui/keiki.git 'refs/tags/v0.10.0.0*'
rg -n 'DeclaredLanguage|EWriteMapped|TypedMappedLift|TypedSubtract|msWriteLift' keiro-dsl/src keiro-dsl/app
nix develop -c z3 --version
```

Expect a Z3 version line. After the dependency changes, run the first
group. Repeat the frontend suite after each language or validation change.

```bash
nix develop -c cabal build all --enable-tests --enable-benchmarks
nix develop -c cabal test keiro-dsl:keiro-dsl-conformance-aggregates-language6 keiro-dsl:keiro-dsl-conformance-mapped-register-construction --test-show-details=direct
nix develop -c cabal test keiro-dsl:keiro-dsl-test keiro-dsl:keiro-dsl-public-api-test --test-show-details=direct
```

For the first generated slice and again after adding subtraction, run these
commands. The proposed fixture and test component are created in milestone 3.
The checker must print `OK`, the scaffold must report `firewall: OK` and
the consumer must report `PASS`. Check that pretty printing preserves the
witness and result type. Verify the same examples in a workspace test with
declarations and aggregate in separate members.

```bash
fixture=keiro-dsl/test/fixtures/natural-wrapper-writes.keiro
nix develop -c cabal run -v0 exe:keiro-dsl -- check "$fixture" --min-language 7 --deny-warnings
nix develop -c cabal run -v0 exe:keiro-dsl -- pretty "$fixture"
nix develop -c cabal run -v0 exe:keiro-dsl -- scaffold "$fixture" --out keiro-dsl/test/conformance-natural-wrapper-writes
nix develop -c cabal test keiro-dsl:keiro-dsl-conformance-natural-wrapper-writes --test-show-details=direct
```

Run the corpus and retirement checks after the registry change and again
with the new suite registered. Finish with the remaining checks. Expect
zero exits, no unexplained changes in committed Language 6 output, and
no skipped solver assertions.

```bash
nix develop -c just conformance-corpus-policy
nix develop -c just compatibility-retirement-policy
nix develop -c just mapped-register-construction-proof
nix develop -c cabal test keiro-dsl:tests --test-show-details=direct
nix develop -c just adr-validate
nix develop -c just verify
git diff --check
```


## Validation and Acceptance

**AC-1.** Strict checking and scaffolding accept the three example writes.
Compile explicit type annotations on the generated command field and
register reads for Count, Level and Gap. Confirm the same-wrapper difference
and the distinct Gap have equal magnitudes. Lowering a wrapper to a plain
Natural register would fail these annotations. Require a located
`LanguageFeatureRequiresVersion` on each new marker under 6, including an
isolated result marker, and a clean round trip under 7.

**AC-2.** Make one change at a time in `keiro-dsl/test/Main.hs`. Reject
Count plus Revision, Level minus Count, wrapper plus a Natural variable,
negative literals on either side, an unmarked numeric record, a direct
Level difference written to Gap, a wrong explicit target, a nested result
form and wrapper multiplication. Include two declarations sharing one
Haskell representation. Assert nonzero exit, diagnostic code, file and
offending line, and no output written by a failed scaffold. Test both
projection failures from the review even inside arithmetic, the existing
guard projection, a legal scalar lift, exact Integer, floored Natural,
and the existing machine Int refusal. Check a malformed witness symbol
at source time and a well-formed symbol of the wrong type at compile time.

**AC-3.** Count must go through 0, 1, 2, 0. Publication must fail at zero
and be enabled after the first increment. Use separate histories for
publication and reset. For ordered pairs (5,3), (3,3), (2,3), (0,0)
and (2^130,3), compare both results after execution and every replay prefix
with `max 0 (toInteger target - toInteger high)`. Include a case that
replaces the accepted level on the same edge to test reads of old state.

For each generated update use `predicateTranslationReport` and
`verifyPredicate`. Require `ExactTranslation` and
`VerifiedSatisfiable` for each branch under its command guard. Require
`VerifiedUnsatisfiable` for the negation of increment by one and for
a counterexample to either rule below. Check that a positive gap for
2 minus 3 is impossible and the same inputs with gap zero are satisfiable.
Unknown, opaque, timed-out or skipped checks fail the suite.

```text
target <= high  implies  result == 0
target >  high  implies  result + high == target
```


## Idempotence and Recovery

Use fresh temporary directories for refusals and mutation tests. Run
scaffolding twice against the positive suite and compare generated files
and ledger bytes. Preserve all hand-owned modules. Avoid forced overwrites.
If regeneration drifts, isolate the changed declaration or generator and
rerun the focused proof before accepting any new baseline. Keep dependency,
language and feature work in separate reviewable changes. If 0.10 cannot be
resolved, refresh the Cabal index inside the Nix shell and verify the registry
again. Do not relax bounds globally, implement partial subtraction or bypass
validation. Before changing an assertion for a solver failure, check Z3 in
that shell. No live data writes or production migrations are part of this plan.


## Interfaces and Dependencies

The declaration names a value of type `Keiki.Core.NaturalWitness Count`
exported by the owner. Construct it in the newtype's defining module using
`naturalWitness`, which requires GHC to see a representation-preserving
conversion to Natural. A bounded percentage, a smart constructor that rejects
some Naturals, or a normalizing binding is ineligible even when the storage
matches. The checker cannot prove arbitrary Haskell laws. Owners must enforce
them for every value and bump the binding version when behavior changes.
Use `checkNaturalWitnessValue` and `checkNaturalWitnessNatural` with the
owner's actual invariant in tests, including a deliberately bounded counterexample.

Keep declaration key, canonical type, binding identity/version and qualified
witness together in the checked evidence. Preserve separate operand and
result evidence until rendering. With `K` denoting `Keiki.Core` and
`count`, `target`, `high` denoting typed register or command terms, the
three example right-hand sides have these shapes.

```haskell
K.addNatural countWitness count (K.buildNatural countWitness (K.lit 1))
K.subNatural levelWitness target high
K.buildNatural gapWitness
  (K.tsub (K.readNatural levelWitness target) (K.readNatural levelWitness high))
```

Apply each witness to its own domain only. The intermediate operation is
exact Natural arithmetic. Keep wrappers out of generic numeric operators,
opaque calls, untyped conversions and guard-only field projections in writes.
