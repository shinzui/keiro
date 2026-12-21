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
  reviews:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-19T16:29:28Z
      verdict: "changes-requested"
      note: "Repository and keiki 0.10 claims verified; milestone 2 lacks the owner gate for Language 7, the ADR-16 sentinel rule for the existing 'language keiro-dsl 7' refusal, and candidate classification in the retirement policy"
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-19T16:31:32Z
      mode: "update"
      note: "Applied review findings: explicit owner gate for Language 7, existing checks a registered 7 contradicts, fold equality between 6 and 7, wider milestone 1 verification, defined terms"
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-20T23:11:45Z
      mode: "update"
      note: "Owner decision: admit the surface into Language 6 with no Language 7; milestone 2 now records the ADR exception and a baseline capture, fold evidence for addition moves to milestone 3, and milestone 3 first fixes a check crash on owner symbols in the type's own module"
    - model: "claude-opus-5-6"
      harness: "claude-code"
      at: 2026-12-21T21:40:32Z
      mode: "implement"
      note: "Implementation started: keiki 0.10 bounds, runtime proof and language exception"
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
the same typed values. The surface joins Language 6, the only registered
language, so a source needs no new language number. It does need the first
keiro-dsl release that contains the surface, because an earlier binary
refuses it. These are the examples. The two difference writes illustrate
alternative destinations.

```text
write criterionCount := reg.criterionCount + 1
write levelDelta := cmd.targetLevel - reg.acceptedLevelHigh
write gapSize := as Gap(cmd.targetLevel - reg.acceptedLevelHigh)
```

A target of 2 and an accepted level of 3 must yield zero. The generated
consumer must also prove this rule for arbitrary inputs using Z3, the solver
that checks whether any assignment of numbers can violate a claim.


## Progress

- [x] 1. The released runtime builds with Keiro and a typed consumer demonstrates exact addition and floored subtraction.
  Completed 2026-12-21. `just _verify` passed in three parts run side by side: the falsification scripts and the named proofs at `e4e32a1c`, and everything else at `3f6311c5`, after two repairs to checks that part exposed. The benchmark guard was replaced by the paired comparison recorded below.
- [x] 2. The exception that admits the surface into Language 6 is recorded, and a saved baseline binary reproduces today's result for every fixture.
  Completed 2026-12-21. ADR-16 and ADR-71 carry the exception and validate. The baseline binary was built at `e4e32a1c`, and two captures of 472 inputs were identical, with 259 scaffolded.
- [x] 3. A declared count passes strict checking, compiles and increments through a generated register write with binding agreement and replay identity checked.
  Completed 2026-12-21 at `9f4d6fe9`. The generated suite passes, four negative controls fail at their named checks, 1,044 fast and 13 package-compiling examples pass, the conformance corpus regenerates unchanged, and the capture of 474 inputs prints `ONLY_NEW_INPUTS_DIFFER`.
- [x] 4. Same-domain subtraction and explicit gap construction compile, unsafe cases fail early and a change to a used witness shows in diff, replay impact and snapshot checks.
  Completed 2026-12-21 in three changes: `f12b87f3` (witness changes in diff and replay impact), `2245d667` (subtraction) and `e91061c4` (`as Type(...)`). 1,056 fast examples pass and the capture of 474 inputs prints `ONLY_NEW_INPUTS_DIFFER`.
- [x] 5. Generated execution, persisted replay and solver results agree across the acceptance cases, with documented authoring and passing regression checks.
  Completed 2026-12-21. At `08ded7de` every recipe of `just _verify` passed, in three parts run side by side. The 13 package-compiling examples, the corpus policy and the capture comparison passed there too. The baseline binary refuses the new fixture with a parse error at line 11. The paired timing of the binary built at `e91061c4`, whose DSL sources are unchanged since, printed a median ratio of 1.015 and `PAIRED_TIMING=PASSED`.

On 2026-12-20 the owner decided to admit the surface into Language 6
without a successor language, so no milestone waits on a language decision.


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

On 2026-12-19 a review at `31145ac5` reproduced the registry, tag and Z3
results above and found four facts the milestones had not accounted for.
The tag `keiro-dsl-0.28.0.0` exists, and the `[Unreleased]` section of
`keiro-dsl/CHANGELOG.md` already announces the removal of the `Candidate`
constructor. The command-line refusal table in `keiro-dsl/test/Main.hs`
uses `language keiro-dsl 7` as its example of `UnsupportedLanguageVersion`,
and `docs/maintenance/pre-1.0-compatibility-retirement.json` counts that
literal as a negative input. `scripts/check-compatibility-retirement.py`
reports every positive input that does not select 6, whether a fixture or
a source embedded in a test. `validateSuiteLanguageOwnership` in
`keiro-dsl/test/Keiro/Dsl/ConformanceBaseline.hs` accepts the role name
`candidate-primary` and then fails it because no ownership rule matches.

On 2026-12-20 the owner's decision to stay on Language 6 made those four
facts moot, because no second language is registered. Probes at `f003d515`
used the binary built from the current DSL sources, last changed in
`1678dedc`, on temporary single-aggregate sources.

```text
all owner symbols in Wrapper.Bindings             OK
natural-arithmetic clause on the declaration      parse error at the clause
write criterionCount := as Count(a - b)           parse error on the transition
write criterionCount := reg.criterionCount + 1    AggregateExpressionWriteTypeMismatch
write automatic := reg.as                         AggregateExpressionRootUnknown
initial or fixtures in the type's own module      uncaught HaskellSelfImport
```

Rows two to four show that today's binary refuses the new clause, the new
result form and the wrapper increment. Row five shows that `as` is an
ordinary identifier in a write, so the new form must not reserve it. The
last row is a defect. A declaration whose `initial` or
`fixtures` symbol is qualified by the mapped type's own module ends `check`
with an uncaught error and no located diagnostic.
`bindingSkeletonOwnersWithObligations` in
`keiro-dsl/src/Keiro/Dsl/Scaffold.hs` plans a hand-owned skeleton for every
owner module. The skeleton imports the mapped type, and `validateReference`
in `keiro-dsl/src/Keiro/Dsl/HaskellImport.hs` rejects a module that imports
itself. No bug report covers it, and none of the 472 committed inputs
triggers it. The milestone 3 declaration as first written named
`Wrapper.Domain` for the type, its `initial` and its witness, so it could
not be checked. The witness cannot move to another module, because
`naturalWitness` needs the newtype's constructor in scope.

Three more facts bear on the decision. ADR-16 says that once a language is
released, its parser and rejection fixtures are not widened. The decision
overrides that rule once, together with ADR-71's freeze. ADR-18 records
that mapped register construction joined profile 5 with a syntax feature
and no global runtime capability or fold segment, which is the shape used
here. The capture script with which
[plan 359](359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md)
proved unchanged output is not committed. Rerun at `f003d515`, it covered
472 inputs in 76 seconds, and 259 of them scaffolded.

On 2026-12-21 milestone 1 built every component with keiki 0.10.0.0. No
source outside the bounds needed a change. Keiro has no exhaustive match on
Keiki terms and builds no symbolic environment by hand. All 35 suites of
`keiro-dsl:tests` passed with unedited assertions, including the new
`Keiki Natural wrapper arithmetic` proof.

The command benchmark guard could not give a verdict on this shared machine,
which was also running virtual machines and another GHC build. It failed
twice on the old dependency before any change and once on the new one. The
first run failed on `domain.accepted-large` at 5.12 ms with a spread of
7.6 ms. The other two ended in `BENCHMARK-ERROR` because the guard's own
reference binary, which contains no change from this plan, timed out or
varied by up to 1.7 times. A paired comparison replaced it as evidence. It
alternated the same benchmark program built with keiki 0.9 and 0.10 five
times over eight of the fifteen cases. The figures are the median of the
new to old ratio within each pair.

```text
legacy.accepted-1     1.022    legacy.no-op             1.004
domain.accepted-1     0.936    domain.rejected          0.968
legacy.accepted-large 0.999    domain.no-op             0.984
domain.accepted-large 1.011    domain.router-fanout.10  0.951
```

The controls, warm-up and larger fan-out cases were not paired. The guard
still has to pass on a quiet machine before a release.


On 2026-12-21 the first compiled slice exposed two generator behaviours
that exist without this plan. A command or event with no fields checks and
scaffolds, but the generated `Domain` module does not compile: Keiki's
Template Haskell derivation refuses a constructor without record fields.
A mapped structural type that only a register uses leaves four unused
imports in the generated harness, which fails a build with
`-Werror=unused-imports`. Correcting the second for every structural type
would change the output of accepted sources. The precise import test
therefore applies only to declarations that carry the new clause. Neither
older case is fixed here.

A publication guard on `reg.criterionCount.value` verifies as
`UnverifiedOpaque`, because Keiki translates an ordinary structural
projection conservatively. That is today's result for such a guard. The
suite pins it for the publication edge, which updates no register, and
requires `VerifiedSatisfiable` for every edge that does.

On 2026-12-21 the generated harness planned the module of an `initial`
symbol for a mapped type it only samples, which left another unused import.
As before, only declarations with the new clause are corrected.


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

2026-12-19. Treat the opening of Language 7 as a gate owned by the project
owner. Milestone 1 does not depend on it. Milestones 2 to 5 do, and this
plan still does not make that decision. Follow ADR-16 for the existing
`language keiro-dsl 7` refusal case by retiring it instead of moving it to
8. Keep the baseline's stable and authoring versions at 6 and list 7 only
as a primary candidate version, because the default language is unchanged.

2026-12-20. The project owner decided to admit the surface into Language 6
and not to open Language 7. This supersedes the first entry of 2026-12-18
and the entry of 2026-12-19. It is one exception to ADR-16's rule that a
released language is not widened and to ADR-71's freeze. Neither rule is
repealed. The exception rests on four properties that milestone 2 lists
and that this plan must prove. The accepted cost is that
`language keiro-dsl 6` and `keiro-dsl/syntax-profile/5` no longer name one
grammar across releases, so a source using the surface needs the first
release that contains it.

2026-12-20. Add one `LanguageFeature`, `NaturalWrapperSyntax`, to the
Language 6 syntax profile and no `RuntimeCapability`. Every spelling added
since version 1 has a feature gate, and ADR-18 records that mapped register
construction joined profile 5 the same way. A capability would select
nothing, because ADR-71 deleted every arm taken when a Language 6
capability is absent, and a sixteenth would move the pinned floor. Replay
identity comes only from fold evidence at each use.

2026-12-20. Admit each write form in the change that gives it fold
evidence. A candidate is a registered language that no release contains
yet, and it could have held unfinished work. Without one, every commit on
the main branch is a Language 6 that a release could ship. A form admitted
before a witness change can alter its fold fingerprint would let a stale
snapshot through.
The fold evidence for addition therefore moves from milestone 4 to
milestone 3.

2026-12-20. Support an owner symbol in the mapped type's own module and
plan no skeleton for that module. A witness has to live where the
constructor is visible, which for a private newtype is its defining module.
That module is consumer-owned and must already exist to supply the type, so
a generated skeleton could only collide with it.


2026-12-21. Skip a skeleton only when a symbol in the owner module names a
type defined in that same module, for mapped declarations and consumer
nominals alike. Milestone 3 said to skip every module that defines any
mapped type. Probes with the baseline binary showed that a symbol placed in
the module of a different mapped type checks and scaffolds today, so the
wider rule would have changed an accepted source and broken the first
property of the exception. The narrower rule covers exactly the inputs that
crash. Consumer nominals crashed the same way and are fixed with it.


## Outcomes & Retrospective

Completed 2026-12-21. An author can write the three expressions from Purpose
under Language 6. The compiled suite
`keiro-dsl-conformance-natural-wrapper-writes` meets the three criteria:

- **AC-1.** The example checks and scaffolds, and its generated registers and
  command field compile only at their declared types. Removing the clause from
  Count, Level or Gap gives a located refusal.
- **AC-2.** 41 refused right-hand sides are checked for code and line, a
  refused scaffold exits nonzero and writes nothing, and two declarations over
  one Haskell type do not mix. A witness of the wrong type and a Gap built as a
  Level both fail to compile.
- **AC-3.** Forward execution, codec replay, full reconstruction and a snapshot
  round trip agree after every command for all five pairs, including one above
  a machine word. Z3 proves the increment and both difference rules on terms
  taken from the generated edges, with exact translation throughout. Seven
  mutations of the suite each fail at their named check.

Each guarantee that had to hold, and the check that measures it:

| Guarantee | Evidence |
| --- | --- |
| Other sources keep their output and refusals | capture of 474 inputs, `ONLY_NEW_INPUTS_DIFFER` |
| An earlier binary fails closed | baseline capture refuses the new fixture |
| No profile, capability, fold segment or label change | unedited pins in `FrontendProfiles.hs` |
| Fold identity moves only for used witnesses | unit tests for used, unused and command-only operands |
| Event bytes do not change with a witness | golden round trips; the generated codec is identical under another witness |
| Snapshots follow the fold | the generated state identity ends in the fold fingerprint |
| No slower parsing or checking | paired timing, median 1.015 against a limit of 1.10 |

Open items:

- The command benchmark guard has not passed on this shared machine. The
  paired comparison above stands in for it. Run the guard on a quiet machine
  before a release.
- Two older generator defects remain. A command or event with no fields
  produces a `Domain` module that does not compile. A structural type used only
  by a register leaves unused imports in the harness.
- Nothing is released. The consumer needs the first keiro-dsl after 0.28.0.0.

Extracting the update from the generated edge was worth its cost: a rebuilt
expression would have passed the swapped-operand mutations. Admitting each
write form together with its fold evidence kept every commit releasable.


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
language per workspace. It also says that a released language is not
widened and that new syntax uses contextual keywords, never a new reserved
word. [ADR-49](../adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md)
makes 6 the only supported language.
[ADR-71](../adr/0071-the-language-6-surface-is-frozen-and-its-capabilities-are-the-profile-floor.md)
freezes its surface, keeps its two profile identifiers byte for byte and
fixes its fifteen runtime capabilities as a floor. The released keiro-dsl
0.28.0.0 accepts only Language 6. This plan adds to that language under the
exception recorded in the Decision Log on 2026-12-20, and milestone 2
writes the exception into ADR-16 and ADR-71.
[ADR-69](../adr/0069-language-6-source-meaning-is-independent-of-declaration-order-and-formatting.md)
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

Several working terms recur below. Strict checking is `keiro-dsl check`
with `--deny-warnings`, which exits nonzero on any warning. Scaffolding is
`keiro-dsl scaffold FILE --out DIR`. It writes the generated Haskell modules
and two sidecar files beside them. The ledger
(`keiro-dsl-ledger.context.<name>.txt`) records what was generated and
under which language contract. The Cabal fragment
(`keiro-dsl-cabal-fragment.context.<name>.txt`) is the build manifest to
paste into the consuming Cabal stanza. The corpus is the committed
generated output of the compiled conformance suites, which
`just conformance-corpus-policy` regenerates and compares. The firewall is
the scaffolder's scan of generated modules for Keiki builder operators and
symbolic imports, reported as `firewall: OK`. It exempts the generated
`Transducer.hs`, so the new terms may appear only in that module. In
`keiro-dsl/src/Keiro/Dsl/LanguageVersion.hs` a syntax profile is a named
set of `LanguageFeature` gates, a runtime profile is a named set of
`RuntimeCapability` values, and a language definition pairs one of each.
A feature gate is a parser check that a spelling's `LanguageFeature` is in
the selected profile. Every spelling added since version 1 has one. An
owner symbol is a qualified Haskell name that a declaration assigns to the
consumer, such as its `binding`, `fixtures`, `initial` or witness. A
skeleton is the hand-owned module that the scaffolder writes once for an
owner module whose symbols are still missing. The baseline binary is the
`keiro-dsl` executable built before milestone 2 changes any source. A
capture is the recorded output, exit status and written files of five
commands over every fixture, and comparing two captures shows exactly which
inputs a change affects. A `MappedKey` is the declaration name under which
the type graph stores a mapped type.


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
slot identity. Run the existing scalar and construction consumers. Add a
small public API proof to the `keiro-dsl-test` suite with separate owner
types, a private constructor, a register read and a command field from a
generic record constructor. Define the owner types in a new module under
`keiro-dsl/test/Keiro/Dsl/` and list it in that suite's `other-modules`,
because a constructor declared in `keiro-dsl/test/Main.hs` is visible to
the proof. Require exact translation and zero for 2 minus 3 even with a
derived `Num` instance. Include one wrapper without `Num`.

The 0.10 series keys solver variables by slot position and type where 0.9
keyed them by label, and that reaches every existing Language 6 suite. End
this milestone with the whole `keiro-dsl:tests` group and `just verify`,
not only the two named suites. A verdict that changes in an existing suite
is a discovery to record in this plan. Do not edit the assertion to match.
`just verify` measures no runtime cost. `just bench-regression command` is
the manual guard whose workload steps a Keiki machine, so run it on a quiet
machine before and after the bounds change and record both results here.
Proceed when the dependency solution, existing consumers and proof pass.
A failed or conservative proof blocks admission.


### 2. Record the exception and capture the baseline

The owner decided on 2026-12-20 that the surface joins Language 6. ADR-16
says a released language is not widened, and ADR-71 freezes the Language 6
surface. Amend both in place before any source changes, so the exception is
on record when the first grammar edit lands. State that Language 6 gains
one syntax feature, `NaturalWrapperSyntax`, after its release, that this is
one exception and both rules otherwise stand, and that it rests on the four
properties below. State the cost as well. The language number and
`keiro-dsl/syntax-profile/5` no longer name one grammar across releases, so
a source that uses the feature needs the first release containing it.
Advance each ADR's `timestamp`, add a `docs/adr/log.md` entry with
`okf log add`, and pass `just adr-validate`.

1. Every source the baseline binary accepts produces the same output,
   reports and generated files. Every source it refuses is refused with the
   same diagnostic, unless the source contains a new marker.
2. The new behaviour is reachable only through a `natural-arithmetic`
   clause, which no source accepted today can contain.
3. No profile identifier, runtime capability, global fold segment,
   serialized label or ledger header changes.
4. A binary without the feature refuses a source that uses it.

Leave the shape of the language registry alone. `SourceLanguage`,
`LanguageSupport`, the preamble parser,
`keiro-dsl/src/Keiro/Dsl/SemanticContract.hs`,
`keiro-dsl/src/Keiro/Dsl/Workspace.hs` and the ledger readers need no
change, and the `[Unreleased]` entry in `keiro-dsl/CHANGELOG.md` that
removes `Candidate` stays correct.
`keiro-dsl/test/Keiro/Dsl/FrontendProfiles.hs` pins the registry row for
Language 6 with both `/5` identifiers, fifteen capabilities, two fold
segments and both serialized JSON labels. Those assertions must pass
unedited through milestone 5. The conformance baseline keeps one primary
language. The retirement policy keeps its rule that every positive input
selects 6. The `language keiro-dsl 7` refusal case in
`keiro-dsl/test/Main.hs` stays as it is.

Build the executable at the commit that ends milestone 1 and save it
outside the tree as the baseline binary. Record that commit in Progress.
Save the capture script from Concrete Steps and run it twice with the
baseline binary. The two captures must be identical, which shows that the
script is deterministic. Keep the binary for the rest of the plan. Accept
this milestone when the amended ADRs validate and the baseline capture is
reproducible.


### 3. Take one count through generation

Remove the self-import crash first, because the declaration below depends
on it. File it under `docs/bug-reports/` in the form of BUG-16, taking the
handle from
`okf id next docs/bug-reports --profile mori/bug-reports-profile.dhall BUG`.
In `bindingSkeletonOwnersWithObligations` plan no skeleton for an owner
module that is the `haskell module=` of a mapped declaration. That module
is consumer-owned and must already exist to supply the type. Keep its
obligations in the output of `keiro-dsl check --explain-bindings` and in
the ledger's `binding` rows. Add the regression fixture
`keiro-dsl/test/fixtures/mapped-owner-symbol-in-type-module.keiro`, a
Language 6 source with `initial` in the type's own module and no new
syntax. It must print `OK` under strict checking and scaffold without
writing that module. Land this as its own change. It alters the result for
inputs that crash today and for no other input.

Start `keiro-dsl/test/fixtures/natural-wrapper-writes.keiro` with this
declaration. Use `keiro-dsl/test/fixtures/mapped-register-construction.keiro`
as the model for the machine. Give the count a zero `initial`, an increment
command, a reset command writing `initial`, and a publication command guarded
by `reg.criterionCount.value >= 1`. Use distinct events with `fields(Command)`
so replay recovers each input from the first emitted event.

```text
language keiro-dsl 6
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

Add `NaturalWrapperSyntax` to `LanguageFeature` and to the feature set of
`currentSyntaxProfile` in `keiro-dsl/src/Keiro/Dsl/LanguageVersion.hs`.
Leave the profile identifier alone and add no `RuntimeCapability`. In
`keiro-dsl/test/Keiro/Dsl/FrontendProfiles.hs` add the feature to
`allFeatures` and give each new marker a `featureCases` row in the change
that introduces it. Extend
`keiro-dsl/test/fixtures/language-identifier-language6.keiro` so the new
spellings stay inert in comments, strings, wire keys and identifiers.

Add an optional, located clause to `keiro-dsl/src/Keiro/Dsl/Grammar.hs`
and `keiro-dsl/src/Keiro/Dsl/Parser/Mapped.hs`. Gate its keyword on the
feature with `languageFeatureKeyword` and collect it with `oneClause`.
Preserve it in `keiro-dsl/src/Keiro/Dsl/PrettyPrint.hs`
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
Record the obligation as a `binding` ledger row with a new `kind`, written
only for a declaration that carries the clause. ADR-72 lets a release add
optional rows under the `v1` header, so no existing ledger changes.

Give addition its fold evidence in the change that lets `resolveWriteExpr`
accept it. In `keiro-dsl/src/Keiro/Dsl/FoldEvidence.hs`, `transitionSegment`
resolves only `EWriteInitial` and `EWriteMapped` writes today. Resolve
arithmetic writes on wrappers too, and append one field for the transition
that carries the register, operator, ordered operand and result identities,
witness symbols, binding versions and the fixed policy token
`keiro-dsl/natural-wrapper-arithmetic/1`. Append nothing when a transition
has no such write, so every existing fold fingerprint keeps its bytes. Test
that changing only the witness symbol or the binding version of a used
declaration changes the fingerprint, and that the same change to an unused
declaration does not.

Create `keiro-dsl/test/conformance-natural-wrapper-writes/Wrapper/Domain.hs`
and `keiro-dsl/test/conformance-natural-wrapper-writes/Wrapper/Bindings.hs`
for private newtypes, canonical type names, initial values, bindings and
wire cases. Register `keiro-dsl-conformance-natural-wrapper-writes` in
`keiro-dsl/keiro-dsl.cabal` using the mapped register construction stanza
with generated warnings treated as errors. List it in
`keiro-dsl/test/conformance-baseline.json` as a `stable-primary` suite with
`languageVersion` 6, following the entry for
`keiro-dsl-conformance-mapped-register-construction`. Scaffold into that
suite, fill only the hand-owned obligations and add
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
one after increment, the binding checks pass, the negative controls
fail for the intended reasons, the fold tests above pass and the capture
comparison in Concrete Steps prints `ONLY_NEW_INPUTS_DIFFER`. From this
point the main branch accepts addition, which is why its fold evidence
cannot wait for milestone 4.


### 4. Complete subtraction and protect replay

Add `Level`, `Gap` and a distinct `Revision` to the fixture. Give an
assessment command a Level target, retain the accepted Level in a register
and write both the Level delta and the explicit Gap. In
`keiro-dsl/src/Keiro/Dsl/Parser/Expression.hs` recognize `as Type(...)`
only at a complete write with lookahead for that form, and gate the marker
on `NaturalWrapperSyntax` with `requireLanguageFeatureAt`. Preserve existing
identifiers. `as` stays an ordinary name everywhere else, including
`reg.as`. Add a located syntax node and update all consumers found by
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
unambiguous bytes including its type and child. Extend the fold evidence
from milestone 3 to subtraction and to the explicit form, each in the
change that admits it. Share one checked encoding across the canonical
surface and `BodyEvidence`. Preserve the old bytes whenever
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
these changes are visible in diff, replay impact and snapshot tests, and
the capture comparison still prints `ONLY_NEW_INPUTS_DIFFER`.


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

Close with the comparison against the baseline binary. Capture with both
binaries over the final tree. The captures may differ only in files named
for the new fixture or the self-import regression fixture, and on the
baseline side each of those files must show a refusal or, for the
regression fixture, the crash. That is the evidence that an earlier binary
fails closed. Then run the paired timing in Concrete Steps on a quiet
machine. It is the only check that measures the parser and resolver paths
this plan widens, and it must print `PAIRED_TIMING=PASSED`.

Document the opt-in, binding laws, supported forms, rejected cases, the
required keiro-dsl release and Keiki series, and the reset/guard example in
`docs/user/keiro-dsl-aggregates.md`,
`docs/user/keiro-dsl-types-and-mappings.md` and
`docs/user/keiro-dsl-reference.md`.
`docs/user/keiro-dsl-validation-and-evolution.md` describes Language 6 and
its profiles. Say there that Language 6 gained this surface after 0.28.0.0
and that an earlier binary refuses a source using it. Explain that changing
an existing event field from a scalar to a record can change its JSON
format and requires independent compatibility review. Record the dependency
change and the public API changes, including the new `LanguageFeature`
constructor and any new diagnostic code, in `keiro-dsl/CHANGELOG.md` and
`CHANGELOG.md`. Distill durable mapping, language and fold decisions using
`agents/skills/exec-plan/ADR.md`, including the fold field for each use in
ADR-18. Maintain `docs/adr/log.md`, and update the request with evidence
only after all three criteria pass.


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
rg -n 'languageFeatureKeyword|EWriteMapped|TypedMappedLift|TypedSubtract|msWriteLift' keiro-dsl/src keiro-dsl/app
nix develop -c z3 --version
```

Expect a Z3 version line. After the dependency changes, run the first
group. Repeat the frontend suite after each grammar or validation change.

```bash
nix develop -c cabal build all --enable-tests --enable-benchmarks
nix develop -c cabal test keiro-dsl:keiro-dsl-conformance-aggregates-language6 keiro-dsl:keiro-dsl-conformance-mapped-register-construction --test-show-details=direct
nix develop -c cabal test keiro-dsl:keiro-dsl-test keiro-dsl:keiro-dsl-public-api-test --test-show-details=direct
```

At the start of milestone 2, save the baseline binary and its commit in a
directory that survives a reboot.

```bash
work="${XDG_CACHE_HOME:-$HOME/.cache}/keiro-plan-367"; mkdir -p "$work"
nix develop -c cabal build exe:keiro-dsl
cp "$(nix develop -c cabal list-bin exe:keiro-dsl)" "$work/keiro-dsl-baseline"
git rev-parse HEAD >"$work/baseline-commit"
```

Save the following as `$work/capture.sh`. It runs four read-only commands
and `scaffold` over every tracked fixture and workspace under
`keiro-dsl/test`, and records output, exit status and written files. It
masks its output directory because the `scaffold` log prints the `--out`
path. A new fixture must be added to the index with `git add` before the
script sees it. Start the name of every fixture for this surface with
`natural-wrapper-writes`, so that the comparison below recognizes it.

```bash
#!/usr/bin/env bash
# usage: capture.sh <keiro-dsl binary> <empty output directory>   (run from the repository root)
set -uo pipefail
bin="$1"; out="$2"; mkdir -p "$out"
run() { # run <result file> <command...>
  local result="$1"; shift
  "$@" 2>&1 | sed "s|$out|OUT|g" >"$result"; echo "exit=${PIPESTATUS[0]}" >>"$result"
}
git ls-files keiro-dsl/test | grep -E '\.keiro(-workspace)?$' | while IFS= read -r f; do
  key="$out/$(printf '%s' "$f" | tr '/' '_')"
  run "$key.check" "$bin" check "$f" --min-language 6 --report-out "$key.report.json"
  run "$key.pretty" "$bin" pretty "$f"
  run "$key.topology" "$bin" topology "$f"
  run "$key.inspect" "$bin" inspect "$f" --format json
  run "$key.scaffold.log" "$bin" scaffold "$f" --out "$key.scaffold"
done
```

Show that the script is deterministic. One capture takes a little over a
minute.

```bash
rm -rf "$work/base" "$work/base2"
nix develop -c bash "$work/capture.sh" "$work/keiro-dsl-baseline" "$work/base"
nix develop -c bash "$work/capture.sh" "$work/keiro-dsl-baseline" "$work/base2"
diff -r "$work/base" "$work/base2" && echo DETERMINISTIC
```

After the crash fix and at the end of milestones 3, 4 and 5, capture the
current tree with both binaries. The baseline is captured again each time,
because the set of fixtures grows.

```bash
nix develop -c cabal build exe:keiro-dsl
rm -rf "$work/base" "$work/after"
nix develop -c bash "$work/capture.sh" "$work/keiro-dsl-baseline" "$work/base"
nix develop -c bash "$work/capture.sh" "$(nix develop -c cabal list-bin exe:keiro-dsl)" "$work/after"
diff -rq "$work/base" "$work/after" \
  | grep -v -e natural-wrapper-writes -e mapped-owner-symbol-in-type-module \
  || echo ONLY_NEW_INPUTS_DIFFER
cat "$work/base/keiro-dsl_test_fixtures_natural-wrapper-writes.keiro.check"
```

Expect the lines below. Any other line that `diff` prints names an existing
input whose result changed, which breaks the first property of the
exception. Stop and record it. The last command applies once the new
fixture exists. It shows the baseline binary refusing that fixture at its
`natural-arithmetic` clause.

```text
ONLY_NEW_INPUTS_DIFFER
keiro-dsl/test/fixtures/natural-wrapper-writes.keiro:11:3:
   |
11 |   natural-arithmetic = "Wrapper.Domain.countWitness"
   |   ^
unexpected 'n'
expecting "binding", "binding-version", "canonical-type", "fixtures", "haskell", "initial", "wire", "write-lift", or '}'

exit=1
```

For the first generated slice and again after adding subtraction, run these
commands. The proposed fixture and test component are created in milestone 3.
The checker must print `OK`, the scaffold must report `firewall: OK` and
the consumer must report `PASS`. Check that pretty printing preserves the
witness and result type. Verify the same examples in a workspace test with
declarations and aggregate in separate members.

```bash
fixture=keiro-dsl/test/fixtures/natural-wrapper-writes.keiro
nix develop -c cabal run -v0 exe:keiro-dsl -- check "$fixture" --min-language 6 --deny-warnings
nix develop -c cabal run -v0 exe:keiro-dsl -- pretty "$fixture"
nix develop -c cabal run -v0 exe:keiro-dsl -- scaffold "$fixture" --out keiro-dsl/test/conformance-natural-wrapper-writes
nix develop -c cabal test keiro-dsl:keiro-dsl-conformance-natural-wrapper-writes --test-show-details=direct
```

Run the corpus and retirement checks once the new suite is registered.
Finish with the remaining checks. Expect zero exits, no change in the
committed output of any existing suite, and no skipped solver assertions.

```bash
nix develop -c just conformance-corpus-policy
nix develop -c just compatibility-retirement-policy
nix develop -c just mapped-register-construction-proof
nix develop -c cabal test keiro-dsl:tests --test-show-details=direct
nix develop -c just adr-validate
nix develop -c just bug-reports-validate
nix develop -c just verify
git diff --check
```

For milestone 5, time the two binaries against each other. Enter the shell
once with `nix develop` and run the block inside it, so that shell start-up
is not timed. Run nothing else on the machine. The order alternates so that
drift and cache warmth favour neither side.

```bash
work="${XDG_CACHE_HOME:-$HOME/.cache}/keiro-plan-367"
candidate="$(cabal list-bin exe:keiro-dsl)"
: >"$work/timing.txt"
for pair in 1 2 3; do
  if [ $((pair % 2)) -eq 1 ]; then order="before after"; else order="after before"; fi
  for side in $order; do
    if [ "$side" = before ]; then bin="$work/keiro-dsl-baseline"; else bin="$candidate"; fi
    rm -rf "$work/timed"; start="$(date +%s)"
    bash "$work/capture.sh" "$bin" "$work/timed" >/dev/null 2>&1
    echo "$pair $side $(( $(date +%s) - start ))" | tee -a "$work/timing.txt"
  done
done
python3 - "$work/timing.txt" <<'PY'
import statistics, sys
rows = [line.split() for line in open(sys.argv[1])]
ratios = []
for pair in sorted({r[0] for r in rows}):
    t = {r[1]: int(r[2]) for r in rows if r[0] == pair}
    ratios.append(t["after"] / t["before"])
print("ratios", " ".join(f"{x:.3f}" for x in ratios), "median", f"{statistics.median(ratios):.3f}")
print("PAIRED_TIMING=" + ("PASSED" if statistics.median(ratios) <= 1.10 else "FAILED"))
PY
```

Expect ratios near 1.0. The median must not exceed 1.10.

```text
ratios 0.990 1.010 1.000 median 1.000
PAIRED_TIMING=PASSED
```


## Validation and Acceptance

**AC-1.** Strict checking and scaffolding accept the three example writes
under Language 6. Compile explicit type annotations on the generated command
field and register reads for Count, Level and Gap. Confirm the same-wrapper
difference and the distinct Gap have equal magnitudes. Lowering a wrapper to
a plain Natural register would fail these annotations. Require a clean
round trip through pretty printing. The clause is the only opt-in, so prove
that it gates the behaviour. Remove it from Count and require
`AggregateExpressionWriteTypeMismatch` on the increment. Remove it from
Level and require `AggregateExpressionOperatorUnsupported` on the
difference. Those are the codes the same writes get today. Remove it from
Gap and require a located refusal of the explicit result form. Require the
capture comparison to print `ONLY_NEW_INPUTS_DIFFER`, the baseline capture
to show a refusal of the new fixture, and the assertions in
`keiro-dsl/test/Keiro/Dsl/FrontendProfiles.hs` that pin the Language 6
identifiers, capability count, fold segments and JSON labels to pass
unedited.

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
rerun the focused proof before accepting any new baseline. Only the new
suite's own ledger and generated files may change. No ledger or generated
file of an existing suite may change at any milestone. Keep the dependency
upgrade, the crash fix and each admitted write form in separate reviewable
changes. Do not change what an existing assertion expects or what an
existing rejection fixture rejects. A check that needs either contradicts
the exception, so stop and record it. If the baseline binary is lost, check
out the commit saved in `$work/baseline-commit` in a separate worktree with
`git worktree add`, build `exe:keiro-dsl` there and copy it back. If 0.10
cannot be resolved, refresh the Cabal index inside the Nix shell and verify
the registry again. Do not relax bounds globally, implement partial
subtraction or bypass validation. Before changing an assertion for a solver
failure, check Z3 in that shell. No live data writes or production
migrations are part of this plan.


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


## Revision Notes

2026-12-19: Review against the working tree and the keiki 0.10.0.0 source.
Made the owner's Language 7 decision an explicit gate before milestone 2,
because the plan deferred it without saying how an implementer would know it
had been made. Added the three existing checks that a registered 7
contradicts, which are the baseline ownership rule, the retirement policy's
negative-only rule for inputs that do not select 6, and the
`language keiro-dsl 7` refusal case that ADR-16 says to retire. Made the
claim of no global fold segment observable as a fold equality between 6 and
7. Widened the milestone 1 check to all existing suites and the command
benchmark guard, since the dependency change reaches every package. Defined
the working terms and noted the one expected ledger drift. Progress,
Surprises & Discoveries, Decision Log, Context and Orientation, milestones 1
and 2 and Idempotence and Recovery were updated to match.

2026-12-20: The owner decided to admit the surface into Language 6 and not
to open Language 7. Milestone 2 changed from registering a candidate to
recording the exception in ADR-16 and ADR-71 and saving a baseline binary.
The three checks that a registered 7 contradicted no longer apply. Version
gating is replaced by a comparison of captures between the baseline and
current binaries, which also shows that an earlier binary refuses the new
source, and by a paired timing of the two. Fold evidence for addition moved
from milestone 4 to milestone 3, because the main branch's Language 6
accepts each form as soon as it lands, and the expected ledger drift went
with it. Probing the milestone 3 declaration found that `check` crashes
when an owner symbol lives in the mapped type's own module, so milestone 3
now starts by fixing that. Purpose, Progress, Surprises & Discoveries,
Decision Log, Context and Orientation, milestones 2 to 5, Concrete Steps,
AC-1 and Idempotence and Recovery were updated to match.

2026-12-21: Implementation finished. Progress, Surprises & Discoveries and
Outcomes & Retrospective record the evidence. ADR-12, ADR-16, ADR-18 and
ADR-71 hold the durable decisions.
