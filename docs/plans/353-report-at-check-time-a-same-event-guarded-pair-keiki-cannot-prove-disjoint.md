---
id: 353
slug: report-at-check-time-a-same-event-guarded-pair-keiki-cannot-prove-disjoint
title: "Report at check time a same-event guarded pair Keiki cannot prove disjoint"
kind: exec-plan
created_at: 2026-12-02T21:40:29Z
intention: "intention_01m8wb747wetjabdzf7fbbmnnc"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-02T21:40:29Z
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-03T02:57:58Z
      mode: "implement"
      note: "Milestone 1 characterization suite added; enum pair reported, Bool pair clean"
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-03T04:21:09Z
      mode: "update"
      note: "Recorded the conformance-baseline omission in milestone 1 and that BUG-17 and BUG-18 are fixed"
---

# Report at check time a same-event guarded pair Keiki cannot prove disjoint

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

A Keiro DSL author can write two transitions out of the same state that emit the same
event and are told apart only by a guard. When a stored event is replayed, the
generated state machine must decide which of the two produced it. Keiki
(`mori://shinzui/keiki`), the state-machine library Keiro generates against, proves
that such a pair cannot both apply only for a narrow set of guard shapes. Outside that
set it reports an `InversionAmbiguity` warning and the generated aggregate fails its
validation.

Today the author learns this late. `keiro-dsl check --deny-warnings` passes, `scaffold`
succeeds, and the failure appears only after compiling the generated code and running
its tests. Keiei (`mori://shinzui/keiei`) met this when it replaced a `Bool` register
with a two-value enum: the Bool version proves disjoint and the enum version does not.
This is IR-68
([request](../improvement-requests/report-enum-register-replay-disjointness-at-check-time.md)).

After this plan, `check` reports a located warning that names both transitions and the
register the proof stops on, so the same source fails `check --deny-warnings` before
any code is generated. The Bool form keeps passing. You can see it by running `check`
on the two fixtures in Concrete Steps.


## Progress

- [x] Milestone 1 (prototype, 2026-12-03 UTC): the compiled suite
  `keiro-dsl-conformance-replay-disjointness` pins Keiki's answer for nine guarded
  pairs. The enum pair is reported and the Bool pair is clean, so the prototype is
  promoted. All nine pass `check --deny-warnings` today. Three planned rows are not yet
  characterized: a consumer-bound enum, a mapped structural enum, and a hole-owned
  transition; they need hand-written binding or hole modules and belong at the start of
  Milestone 2. The table is in Surprises & Discoveries.
- [ ] Milestone 2: `check` raises the new warning for every matrix row Keiki reports
  and for no row Keiki proves; the rule reports nothing on the repository's existing
  specifications; `nix develop -c just verify` passes.
- [ ] Milestone 3: the aggregate guide names the carriers that can separate same-event
  transitions and the diagnostic; IR-68 is `completed`; the changelog names the warning.


## Surprises & Discoveries

- Milestone 1 result. Keiki 0.9 default validation on the generated transducers, from
  `nix develop -c cabal test keiro-dsl:test:keiro-dsl-conformance-replay-disjointness
  --test-show-details=direct`. Every row passes `check --deny-warnings` on master.

  ```text
  bool-register-complement             clean
  enum-register-constructors           InversionAmbiguity: register proof blocked by unsupported equality conjunct: field projection (TFieldProj)
  natural-register-disjoint-ranges     clean
  natural-register-overlapping-ranges  InversionAmbiguity: shared-register necessary conditions are satisfiable
  text-register-literals               InversionAmbiguity: register proof blocked by unsupported register carrier Text at position 0
  id-register-against-command-field    InversionAmbiguity: register proof blocked by unsupported equality conjunct: field projection (TFieldProj)
  command-field-only                   InversionAmbiguity: register proof blocked by unsupported equality conjunct: input-field read (TInpCtorField)
  bool-register-under-disjunction      InversionAmbiguity: register proof blocked by unsupported disjunction conjunct (POr)
  enum-register-live-and-replay-only   clean
  ```

  The enum row is Keiei's failure with the exact text it recorded, so IR-68's premise
  holds on current sources. Six of nine rows are reported by Keiki and pass `check`,
  which confirms that the gap is not specific to enums.

- The overlapping-range row also gets a second Keiki warning, `NondeterministicPair`
  ("edges #0 and #1 ... have overlapping guards"). `check` does not report that
  either. It is a different finding from replay ambiguity, about live dispatch, and
  is outside IR-68; Milestone 2 should decide whether to leave it alone or note it.

- In the enum row the guard is `cmd.fallback == reg.fallback && reg.fallback ==
  Fallback.Declared`, as in Keiei, not the bare register comparison. The bare form does
  not compile inside this package: see the next item.

- Two generator defects were found while building the suite and are filed, not fixed:
  [BUG-17](../bug-reports/17-transducer-imports-unused-names-for-register-rooted-nominal-guards.md)
  (an aggregate whose guards have only register-rooted enum or identifier comparisons
  gets unused `RegFieldsOf` and `parse<Id>` imports, an error under the package's
  `-Werror` for generated code) and
  [BUG-18](../bug-reports/18-initial-state-guarded-pair-refused-by-harness-name-collision.md)
  (two guarded transitions for one command out of the initial state are refused by a
  harness name collision). The fixture avoids both: every aggregate has a separate
  initial state `Empty`, and every enum or identifier guard also reads a command field.
  Milestone 2's fixtures must do the same until those are fixed.
  Update, 2026-12-03 (UTC): both are fixed under plans
  [354](354-emit-transducer-imports-only-for-names-the-module-uses-to-fix-bug-17.md) and
  [355](355-probe-an-initial-state-command-once-so-guarded-initial-pairs-scaffold-to-fix-bug-18.md),
  so Milestone 2's fixtures need not avoid these shapes. The characterization fixture
  was left as it is.

- Adding a conformance suite needs four things the plan did not list. The fixture must
  be named in the source-language inventory example in `keiro-dsl/test/Main.hs`. The
  suite's `keiro-dsl-ledger.*.txt` and `keiro-dsl-cabal-fragment.*.txt` are matched by
  `.gitignore` and must be added with `git add -f`, or `just conformance-corpus-policy`
  reports that no plan entry regenerates the suite. `keiro-dsl/generated-haskell-edition-idiomatic-v2.md`
  must be regenerated with `python3 scripts/generate-record-migration-manifests.py`.
  And the corpus policy refuses to run with uncommitted corpus paths, so commit before
  running `just verify`.

- Correction, 2026-12-03 (UTC): Milestone 1 as committed (`8fc53572`) broke one
  example of `keiro-dsl-test`, "conformance baseline accounts for every compiled
  conformance component and primary generated banner", because the suite was not listed
  in `keiro-dsl/test/conformance-baseline.json`. Only the inventory example had been
  run, not the whole unit suite. The entry was added under plan 354. A fifth
  requirement for adding a conformance suite is therefore an entry in that file.

- Verification of Milestone 1: the new suite and the inventory example pass, and
  `just release-static generated-name-policy conformance-corpus-policy` passes on the
  committed tree. No file under `keiro-dsl/src` changed in this milestone, and the full
  `just verify` was not re-run after it.

- A third case of the same gap was fixed under plan 352: a projected field in a write
  expression passed `check` and was refused by Keiki as `ProjectionOutsideGuard`. That
  one is now a `check` error. It suggests treating "which Keiki default-validation
  warnings can `check` predict" as the real question behind this plan.

- The enum pair fails in Keiki for a reason that a closed enum domain alone would not
  remove. Keiro lowers an enum comparison to a comparison of wire text read through a
  projection: `renderOutcomeComparisonTerm` in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`
  renders the register side with `renderNominalProjectionTerm` (`K.regProj
  ...EqualityWitness (#reg :: ...)`) and the literal as `K.lit ("<wire>" :: Text)`.
  Keiki's proof accepts only a bare register compared with a literal, and lists a
  field projection as an obstacle (`termRegisterObstacle TFieldProj {} = Just "field
  projection (TFieldProj)"` in Keiki's `src/Keiki/Core.hs`). That is the exact text in
  Keiei's failure. Read in both sources on 2026-12-02; not executed.

- Keiki's rule is not specific to enums. It reports every pair of same-state,
  same-mode transitions with the same first emitted event unless the register proof
  succeeds. Keiro `check` has no counterpart for any of these pairs: a search of
  `keiro-dsl/src` on 2026-12-02 found no inversion or disjointness analysis.


## Decision Log

- Decision: Take the first option in IR-68, a `check` diagnostic. Do not attempt the
  second option, which would make the enum pair prove disjoint.
  Rationale: The second option needs a new Keiki interface for producer-owned closed
  domains and a different Keiro lowering of enum comparisons, which changes generated
  guards. The first option removes the late failure with no change to generated code,
  wire bytes or replay. The second can be requested from Keiki later and would then
  only shrink the set of pairs this diagnostic reports.
  Date: 2026-12-02

- Decision: The diagnostic covers every pair Keiki's default validation would report,
  not only pairs separated by an enum register.
  Rationale: The gap is that `check` and Keiki disagree, and Keiki's rule does not
  mention enums. A rule limited to enums would leave the same late failure for a pair
  separated by an identifier, a text value or nothing at all. IR-68's first criterion
  is the enum case and remains the required acceptance; the wider coverage is how it is
  met.
  Date: 2026-12-02

- Decision: When the Keiro-side rule cannot tell what Keiki will conclude, it stays
  silent.
  Rationale: A warning for a pair Keiki proves disjoint would fail a valid source under
  `--deny-warnings`. Silence for a pair Keiki reports is today's behaviour and is still
  caught by the generated harness. So the rule may under-report and must never
  over-report. The agreement suite states which rows are known to be under-reported.
  Date: 2026-12-02

- Decision: The diagnostic is a warning, not an error.
  Rationale: Keiki's finding is itself a warning that a consumer can choose to tolerate
  with non-default validation options. Services that gate on `--deny-warnings` get the
  refusal IR-68 asks for.
  Date: 2026-12-02


## Outcomes & Retrospective

(To be filled during and after implementation.)


## Context and Orientation

`keiro-dsl` is the package in `keiro-dsl/` that parses `.keiro` service
specifications, validates them (`check`) and generates Haskell (`scaffold`).
Validation lives in `keiro-dsl/src/Keiro/Dsl/Validate.hs`, which defines the diagnostic
codes (one constructor per code, for example `RmProjectionWithoutNode`) and their
severities. Warnings fail `check` only with `--deny-warnings`.

Terms used below. An *aggregate* is a state machine with *registers* (named state
values), commands, events and *transitions*. A transition has a source state, a
command, an optional `guard`, `write`s, `emit`ted events and a target state. It is
*live* when it accepts new commands and *replay-only* when it exists only to replay old
events; that is its *mode*. A transition marked `implementation hole` is *hole-owned*:
its behaviour is hand-written Haskell and the specification does not fully describe it.
*Replay* rebuilds an aggregate's state from stored events; for each event Keiki finds
the transitions out of the current state whose first emitted event matches, and
re-checks their guards. A *carrier* is the Haskell type of a register.

Keiki's rule is `inversionAmbiguityWarnings` in Keiki's `src/Keiki/Core.hs` (resolve
the checkout with `mori path mori://shinzui/keiki`; the released version Keiei used is
0.9.1.0). For every state and every pair of outgoing edges with the same mode, neither
guard literally false, and first emitted events that may be the same wire constructor,
it reports `InversionAmbiguity` unless `analyzeCandidateRegisterConstraints` proves
the two guards cannot hold on the same register values. That proof, in
`extractRegisterConstraints`, walks only the top-level `&&` structure of each guard.
It keeps a conjunct only when it is an equality or ordering between a bare register
and a literal and the register's carrier is one Keiki owns exact knowledge of:
`Bool`, or an integral type recognised by `discoverIntegralDomain` (`Integer`,
`Natural`, `Int` and the fixed-width integers). Every other conjunct is dropped as a
*blocker*: a comparison that reads a command field, a field projection, arithmetic, an
`||` or a negation. The pair is proved disjoint only if the kept comparisons on some
one register are unsatisfiable together. A cross-mode pair is never reported, because
replay tries live transitions first.

Every aggregate Keiro generates gets a harness module that asserts this validation is
clean, for example
`keiro-dsl/test/conformance-structural/Generated/StructuralConformance/ArtifactCatalog/Harness.hs`:

```haskell
("validateTransducer is empty", null (validateTransducer defaultValidationOptions artifactCatalogTransducer))
```

and `validateEventStreamWith` in `keiro-core/src/Keiro/EventStream/Validate.hs` applies
the same check when a service assembles its event stream. This is where Keiei's
failure appeared.

How Keiro lowers guards decides what Keiki sees, and it differs by type. The lowering
is in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`: `renderKeikiTerm` and
`renderOutcomeComparisonTerm` choose the term for each side of a comparison. A `Bool`
register appears as a bare register (`B.reg @"name"`), which Keiki can use. An enum or
identifier register is read through a projection witness and compared as wire text,
which Keiki drops. Milestone 1 establishes the lowering for every carrier by
experiment, because the rule must follow the generated code and not this summary.

The Keiei source that motivated the request, with the Bool form that works, is in
`mori://shinzui/keiei` at `domain/keiei/capability-contribution.keiro` (artifact-level
URI pending):

```text
AcceptedState -- PauseCapabilityContribution -->
  guard cmd.capabilityContributionId == reg.capabilityContributionId
    && reg.fallbackDeclared == true
  ...
  emit CapabilityContributionPaused
AcceptedState -- PauseCapabilityContribution -->
  guard cmd.capabilityContributionId == reg.capabilityContributionId
    && reg.fallbackDeclared == false
  ...
  emit CapabilityContributionPaused
```

The first conjunct reads a command field and is dropped; the second is a Bool register
against a literal and is kept; `true` and `false` together are unsatisfiable, so the
pair proves disjoint. With `fallbackDeclared` as a two-value enum the second conjunct
becomes a projection and is dropped too, leaving nothing to prove with.

Relevant decisions. ADR-4
([docs/adr/0004-evolution-changes-are-gated-at-the-earliest-sound-boundary.md](../adr/0004-evolution-changes-are-gated-at-the-earliest-sound-boundary.md))
says each hazard is checked at the earliest boundary with enough evidence and that
later boundaries keep defending independently: `check` rejects what one specification
proves invalid, and `validateEventStreamWith` still validates the real transducer. This
plan moves one finding earlier and removes nothing from the later check. ADR-63
([docs/adr/0063-topology-machines-are-derived-from-the-specification-and-proven-against-keiki-transducers.md](../adr/0063-topology-machines-are-derived-from-the-specification-and-proven-against-keiki-transducers.md))
is the precedent for deriving a claim from the specification and proving it against the
generated Keiki transducer in a compiled test; Milestone 2 follows that pattern. The
Keiki request that set the proof boundary is
`mori://shinzui/keiki/okf/improvement-requests/concepts/IR-9`, which was narrowed from
all finite enumerated carriers to `Bool` because Keiki cannot trust a consumer's `Enum`
or `Eq` instances.

IR-68 was validated by the owning repository on 2026-12-02 by reading both sources. It
was not executed; Milestone 1 is the first execution.

Repository rules that apply: run every build and test through the Nix development
shell from the repository root (`nix develop -c ...`), as `AGENTS.md` requires, and
confirm `nix develop -c z3 --version` before running the DSL conformance suites.


## Plan of Work

### Milestone 1 (prototype): characterize what Keiki reports

This milestone answers one question before any validation code is written: for which
guarded pairs does Keiki's default validation report `InversionAmbiguity` on the
transducer Keiro generates? It is a prototype in the sense that its result decides the
rule; its fixture and suite are kept as the agreement test of Milestone 2.

Create a fixture `keiro-dsl/test/fixtures/replay-disjointness.keiro` with one small
aggregate per row, each holding two transitions out of one state that emit the same
event, and a compiled suite `keiro-dsl-conformance-replay-disjointness` under
`keiro-dsl/test/conformance-replay-disjointness/`, modelled on an existing small suite
such as `keiro-dsl-conformance-mapped-register-construction` in
`keiro-dsl/keiro-dsl.cabal`. The suite calls `validateTransducer
defaultValidationOptions` on each generated transducer and compares the presence of an
`InversionAmbiguity` warning with an expected table. Generated harness modules assert
that validation is empty, so the suite must not run those assertions for the rows that
are expected to warn; import the transducers directly.

The rows, each as a pair of live transitions for one command unless stated: a `Bool`
register compared with `true` and `false` (Keiei's working form, expected clean); a
two-value DSL `enum` register compared with its two constructors (Keiei's failing
form, expected reported); a `Natural` register with `== 0` and `>= 1`; the same with
overlapping ranges `>= 1` and `>= 2`; an identifier register compared with two
different literals; a consumer-bound enum and a mapped structural enum register, using
the declarations in `keiro-dsl/test/fixtures/` that the existing mapped enum equality
suite uses; a pair separated only by a command field; a pair with no guards from two
different commands; a Bool pair where the comparison sits under `||`; a pair with one
live and one replay-only transition; and a pair where one transition is hole-owned.

Record the observed table in Surprises & Discoveries with Keiki's detail text for each
reported row. Promote the prototype if the enum row is reported and the Bool row is
clean. If the enum row is clean, IR-68's premise does not hold on current sources:
stop, record the evidence in the request, and do not implement the diagnostic.

### Milestone 2: the check diagnostic and its agreement test

Add a warning code to `keiro-dsl/src/Keiro/Dsl/Validate.hs`, named
`AggReplayDisjointnessUnproven`, raised once per pair. The rule considers two
transitions of one aggregate with the same source state and the same mode, both
generated-owned, each emitting at least one event, with the same first emitted event.
It models Keiki's proof on the resolved guard expressions: split each guard on
top-level `&&`; keep a conjunct only if it compares a bare register with a literal and
Milestone 1 showed that carrier is lowered to a form Keiki keeps; then decide whether
the kept comparisons on any one register are unsatisfiable together, by enumeration for
`Bool` and by interval intersection for integral carriers. If they are, the pair is
proved and nothing is reported. If the rule meets a shape whose treatment Milestone 1
did not settle, it reports nothing.

The message names both transitions by source state and command with their source
lines, the shared event, and the first conjunct that could not be used and why, in the
author's terms: for example that `reg.fallbackKind == FallbackKind.Declared` compares
an enum register, which the replay proof cannot use, and that a `Bool` or integral
register comparison with a literal can separate the pair. Attach the diagnostic to the
second transition's location.

Decide where the rule runs by reading how `Validate.hs` obtains typed expressions; if
resolved guard types are only available in the scaffold planning stage that `check`
also runs, raise the diagnostic from there through the same reporting path. Follow the
most recently added aggregate warning for language-version gating and for inclusion in
the JSON check report (`keiro-dsl/src/Keiro/Dsl/CheckReport.hs`), and record the gating
choice in the Decision Log.

Extend the Milestone 1 suite into the agreement test: for every row, the suite asserts
both Keiki's result on the generated transducer and whether `check` raised the new
code on the same aggregate. Every row Keiki reports must be either warned by `check`
or listed in an explicit, commented "known under-reported" list; no row Keiki proves
may be warned. Add unit examples in `keiro-dsl/test/Main.hs` for the message text and
location.

Then run the rule over everything already in the repository: the fixtures and
conformance corpus under `keiro-dsl/test`, and the example service under `jitsurei/`.
All of these generate harnesses whose validation is empty, so any warning on them is a
false positive and must be fixed in the rule, not suppressed.

Acceptance: the enum row is warned by `check` and reported by Keiki; the Bool row is
neither; the agreement suite passes; existing specifications produce no new warning;
the full gate passes.

### Milestone 3: documentation and records

In `docs/user/keiro-dsl-aggregates.md`, where guards and replay-only transitions are
described, state the rule in the author's terms: two transitions out of one state that
emit the same first event must be separable for replay; which register carriers can
separate them; that an enum, identifier or projected value cannot today; and the name
of the warning. Add the code wherever the user documentation lists diagnostic codes
(search `docs/user` for an existing code such as `RmProjectionWithoutNode`). Add an
entry under `## [Unreleased]` in `keiro-dsl/CHANGELOG.md`. Set IR-68 to
`status: completed` with a short Status section that links this plan, and add a line to
`docs/improvement-requests/log.md`.

Record in an ADR that `check` models Keiki's replay disjointness proof conservatively
and that a compiled agreement suite ties the model to the Keiki version in use. Scan
`docs/adr/` for an existing record to extend first; ADR-4 is the closest. Follow
`.claude/skills/exec-plan/ADR.md` for allocation and validation.


## Concrete Steps

All commands run from the repository root.

```bash
nix develop -c z3 --version
nix develop -c just corpus-regen
nix develop -c cabal test keiro-dsl:test:keiro-dsl-conformance-replay-disjointness --test-show-details=direct
```

After Milestone 1 the suite prints one line per row with Keiki's result. The two rows
that decide the plan should read like this (exact wording is the suite's own):

```text
bool-register-complement      keiki: clean
enum-register-constructors    keiki: InversionAmbiguity (register proof blocked by unsupported equality conjunct: field projection (TFieldProj))
```

After Milestone 2, split the two deciding rows into standalone files
`keiro-dsl/test/fixtures/replay-disjointness-bool.keiro` and
`keiro-dsl/test/fixtures/replay-disjointness-enum.keiro` and run:

```bash
nix develop -c cabal run -v0 exe:keiro-dsl -- check keiro-dsl/test/fixtures/replay-disjointness-bool.keiro --deny-warnings
nix develop -c cabal run -v0 exe:keiro-dsl -- check keiro-dsl/test/fixtures/replay-disjointness-enum.keiro --deny-warnings
```

The first prints `OK` and exits zero. The second prints a warning of this shape and
exits non-zero:

```text
keiro-dsl/test/fixtures/replay-disjointness-enum.keiro:<line>: warning[AggReplayDisjointnessUnproven]: transitions '<State> -- <Command>' at lines <a> and <b> both emit '<Event>' first and replay cannot prove them disjoint: ...
check: 1 warning(s) escalated to failure (denied: AggReplayDisjointnessUnproven)
```

Finish with:

```bash
nix develop -c cabal test keiro-dsl:tests --test-show-details=direct
nix develop -c just verify
```


## Validation and Acceptance

IR-68's three criteria are the required acceptance. First, the enum fixture does not
pass `check --deny-warnings` silently: it gets the located warning naming both
transitions. Second, the Bool control passes `check`, scaffolds, and its generated
transducer passes Keiki validation; the agreement suite asserts all three. Third, the
aggregate guide names the supported carriers and the diagnostic.

Beyond those, the agreement suite must show no row where `check` warns and Keiki is
clean, and the repository's existing specifications must produce no new warning.

This change must not weaken existing guarantees; state the evidence for each when
recording the outcome. No generated code changes: after `just corpus-regen`, the only
new or changed generated files belong to the new suite, so wire bytes, fold identity,
snapshots and replay behaviour of existing sources are untouched, and the goldens and
`just record-migration-policy` pass unchanged. The later defence stays in place: the
generated harness assertion and `validateEventStreamWith` are not altered, and the
suite's reported rows prove Keiki still reports them. No existing diagnostic changes
severity or text. The gate that measures the new path is the agreement suite, which is
part of `cabal test keiro-dsl:tests` and therefore of `just verify`; `check` alone
cannot measure agreement because it does not compile or run generated code. The rule
is pure analysis over pairs of transitions per state inside `check`; there is no
runtime surface, and `check` time on the largest fixture should be compared before and
after and recorded if it changes visibly.


## Idempotence and Recovery

All steps are repeatable. `just corpus-regen` rewrites generated sources
deterministically. If the rule warns on an existing specification, treat it as a false
positive: narrow the rule until the agreement suite and the corpus are both clean. If a
Keiki upgrade later changes its proof, the agreement suite fails on the affected row;
update the rule and the expected table together.


## Interfaces and Dependencies

One new public diagnostic code, `AggReplayDisjointnessUnproven`, in
`Keiro.Dsl.Validate`, with warning severity; it appears in `check` output and in the
JSON check report. It can be named in `--deny` and is escalated by `--deny-warnings`
like other warnings. Services that pass `--deny-warnings` and have such a pair will
newly fail `check`; they already fail generated validation, so this is the earlier
report the request asks for, and the changelog must say so.

One new test suite, `keiro-dsl-conformance-replay-disjointness`, depending on `keiki`
as the other conformance suites do. No change to the Keiki dependency bounds and no
change to generated modules. A follow-up that would let the enum pair prove disjoint
needs a Keiki interface for producer-owned closed domains and is a separate request to
`mori://shinzui/keiki`; it is out of scope here.
