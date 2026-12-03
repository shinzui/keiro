---
id: 354
slug: emit-transducer-imports-only-for-names-the-module-uses-to-fix-bug-17
title: "Emit transducer imports only for names the module uses to fix BUG-17"
kind: exec-plan
created_at: 2026-12-03T03:47:14Z
intention: "intention_01m8x03qsqeywt2bwmjzdp2b77"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-03T03:47:14Z
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-03T04:21:09Z
      mode: "implement"
      note: "Implemented in the session that created the plan; compiled regression suite added"
---

# Emit transducer imports only for names the module uses to fix BUG-17

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

`keiro-dsl scaffold` writes Haskell modules that consumers compile, often with
warnings as errors; this repository's own `generated-output` Cabal stanza does. Three
aggregate shapes produce a transducer module that names something it never uses, so the
module does not compile under `-Werror`:

- [BUG-17](../bug-reports/17-transducer-imports-unused-names-for-register-rooted-nominal-guards.md):
  `import Keiki.Generics (RegFieldsOf)` when every projection alias reads a register.
- BUG-17: `parse<Id>` imported for an identifier literal that is a comparison operand.
- [BUG-19](../bug-reports/19-transducer-binds-the-command-payload-unused-for-a-register-only-transition.md):
  the payload binder `d` for a guarded or writing transition that never reads the
  command. This one was found by this plan's regression suite and added to its scope.

After this change an author can write `guard reg.fallback == Fallback.Declared`, or a
guarded transition that emits nothing, and compile the generated code under `-Werror`.
It is visible by running

```bash
nix develop -c cabal test keiro-dsl:test:keiro-dsl-conformance-initial-guarded-pair --test-show-details=direct
```

which compiles such aggregates and exits 0.


## Progress

- [x] Imports follow use (2026-12-03 UTC): `EnumRegisterGuard` and `IdLiteralGuard`
  in the compiled suite build under `-Werror`; a unit example asserts the generated
  text has neither import.
- [x] The payload binder follows use (2026-12-03 UTC): `SilentSibling` in the compiled
  suite builds; a unit example pins `\\_d` for the register-only transition and `\\d`
  for its sibling that copies a command field.
- [x] No existing output changed: `keiro-dsl-corpus-regen regenerate --allow-dirty`
  left every tracked file under `keiro-dsl/test/conformance*` unmodified.


## Surprises & Discoveries

- The first build of the regression suite failed on a third unused name, the payload
  binder (BUG-19). It had not been seen before because existing fixtures' guarded
  transitions all emit an event that copies a command field.

- The event-stream module (`Generated.<Context>.<Aggregate>.EventStream`) computes its
  parser import with the same rule as the transducer and renders comparison literals as
  wire text the same way, so it had the same defect for an identifier literal in an
  outcome reason. It is fixed by the same function. No fixture exercises that module's
  case; the claim rests on reading `renderOutcomeComparisonTerm`.

- The existing conformance corpus has no aggregate that hits any of the three cases,
  which is why regenerating it changes nothing.


## Decision Log

- Decision: decide each name from the expression tree, with a function that mirrors the
  renderer, and not by searching the rendered text for the name.
  Rationale: the module already has that pattern for consumer literals
  (`typedConsumerLiteralNominals`), and a text search would also match comments and
  string literals. The cost is that the mirror can drift from the renderer; the compiled
  suites catch drift in either direction, since a missing name is a scope error.
  Date: 2026-12-03

- Decision: fix BUG-19 in this plan although the plan's title names imports.
  Rationale: it is the same class of defect in the same module, found by this plan's
  suite, and the suite cannot build without it.
  Date: 2026-12-03


## Outcomes & Retrospective

All three unused names are gone from generated transducers, and the parser import from
the event-stream module. Evidence: the compiled suite
`keiro-dsl-conformance-initial-guarded-pair` builds under `-Werror` and passes; the unit
suite passes (982 examples); regenerating the corpus changed no tracked generated file.
The event-stream case has no fixture of its own.


Verification on 2026-12-03 (UTC): all 66 `keiro-dsl` test suites ran; 65 passed and
`keiro-dsl-test` had two failures (the conformance baseline entry and the plan 191
example), both fixed, after which `keiro-dsl-test` passed alone (982 examples). The 65
compiled suites were not re-run after those two test-only edits.
`just release-static generated-name-policy conformance-corpus-policy` passes on the
committed tree. The full `just verify` was not run.

## Context and Orientation

`keiro-dsl` (package directory `keiro-dsl/`) turns a `.keiro` specification into Haskell
modules. For each aggregate it writes `Generated.<Context>.<Aggregate>.Transducer`, a
Keiki state machine. Keiki is the state-machine library the generated code targets
(`mori://shinzui/keiki`). The renderer is `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`.

Terms used below:

- A *projection alias* is a `let` binding in a generated transition that reads a value
  through a Keiki projection. Comparing an enum or identifier register with a literal
  lowers to one: `K.regProj GeneratedNominals.<witness> (#reg :: K.Index <Agg>Regs T)`.
  The type `ProjectionAliasTarget` carries a `ScalarRootProvenance`, which is either
  `ScalarRegisterRoot` or `ScalarCommandRoot`.
- `RegFieldsOf <Command>Data` is the Keiki type of a command's fields. It is rendered
  only by `commandFieldsType`, which only command-rooted aliases use.
- The *payload binder* is the lambda argument in `B.onCmd inCtor<Command> $ \\d -> B.do`.
  A command field read renders as `d.<field>`.

The three faulty decisions, before this plan:

```haskell
++ ["import Keiki.Generics (RegFieldsOf)" | not (null projectionAliases)]

generatedLiteralNominals = -- every generated nominal literal anywhere in an expression

payloadIsUsed = isJust guard || not (null writes) || any outputUsesPayload emits
```

`renderComparisonTerm` renders an identifier or enum literal that is a direct operand of
`==`, `!=` or an ordering comparison as wire text (`K.lit ("case_..." :: Text)`), so
such a literal does not call `parse<Id>`. A literal elsewhere goes through
`renderKeikiLiteral`, which does.

No ADR covers generated import hygiene; none was needed.


## Plan of Work

In `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`:

1. Add `commandRootedProjection :: ProjectionAliasTarget -> Bool` and use it for the
   `RegFieldsOf` import in the transducer.
2. Add `typedParsedLiteralNominals`, which collects generated nominal literals except
   direct comparison operands, and use it for `generatedLiteralNominals` in the
   transducer and in the event-stream module.
3. Add `readsPayloadBinder`, which is true when a guard or write renders `d.<field>`:
   a `TypedRoot ScalarCommandRoot` anywhere, except a comparison operand of structural
   enum type or of a nominal type for which `nominalComparisonProjection` holds (those
   lower to an alias). Use it in `payloadIsUsed` for generated transitions without a
   mapped construction. The branch for mapped constructions is unchanged.

Add the fixture `keiro-dsl/test/fixtures/initial-guarded-pair.keiro` and the compiled
suite `keiro-dsl-conformance-initial-guarded-pair`, shared with
[plan 355](355-probe-an-initial-state-command-once-so-guarded-initial-pairs-scaffold-to-fix-bug-18.md).
Its aggregates `EnumRegisterGuard`, `IdLiteralGuard` and `SilentSibling` are this plan's.


## Concrete Steps

From the repository root:

```bash
nix develop -c cabal build exe:keiro-dsl
nix develop -c cabal test keiro-dsl:test:keiro-dsl-conformance-initial-guarded-pair --test-show-details=direct
nix develop -c cabal test keiro-dsl:test:keiro-dsl-test --test-options='--match "BUG-1"'
nix develop -c cabal run -v0 keiro-dsl-corpus-regen -- regenerate --allow-dirty
git status --short keiro-dsl/test
```

Adding a conformance suite also requires: the fixture name in the source-language
inventory example in `keiro-dsl/test/Main.hs`; `git add -f` for the suite's
`keiro-dsl-ledger.*.txt` and `keiro-dsl-cabal-fragment.*.txt`; an entry in
`keiro-dsl/test/conformance-baseline.json`; and
`nix develop -c python3 scripts/generate-record-migration-manifests.py`.


## Validation and Acceptance

- The compiled suite builds and prints `PASS` for every row. Before the fix its build
  fails with GHC-66111 (`RegFieldsOf`), GHC-38856 (`parseCaseId`) and GHC-40910 (`d`);
  the first two are recorded in
  `docs/bug-reports/evidence/BUG-17-master-unused-transducer-imports.txt` and the third
  in `docs/bug-reports/evidence/BUG-19-master-unused-payload-binder.txt`.
- The unit example "imports and binds only what a register-only guard uses (BUG-17,
  BUG-19)" passes.
- After regenerating the corpus, `git status --short keiro-dsl/test` lists no tracked
  generated file as modified.
- `nix develop -c cabal test keiro-dsl:tests` passes.


## Idempotence and Recovery

The change is confined to three decisions in the renderer. Scaffolding is repeatable;
rerunning it over an existing suite directory rewrites only generated modules.


## Interfaces and Dependencies

No exported interface, diagnostic, wire format or generated behaviour changes. The only
difference is that three unused names no longer appear in generated transducer and
event-stream modules. Keiki stays at `>=0.9 && <0.10`.
