---
type: Bug Report
title: A transducer with only register-rooted nominal comparisons imports names it does not use
description: "The generated transducer imports Keiki.Generics.RegFieldsOf whenever a guard has any projection alias, and parse<Id> for an identifier literal in a guard, although only command-rooted aliases and written literals use them, so the module has unused imports."
generated:
  by: process:claude-code
  at: "2026-12-03T02:57:21Z"
bugId: BUG-17
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 354 imports RegFieldsOf only when an alias is command-rooted and parse<Id> only for a literal rendered through the parser."
severity: degraded
origin: mori://shinzui/keiro
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.26.0.0"
environment: "keiro master at 11659d15 (keiro-dsl 0.26.0.0 sources) in the project Nix shell, GHC 9.12.4, aarch64-darwin. Found on 2026-12-03 (UTC) while building the replay disjointness characterization suite for plan 353."
observed: "For an aggregate whose guards compare an enum or identifier register with a literal and read no command field through a projection, the generated Transducer module contains `import Keiki.Generics (RegFieldsOf)` with no use of RegFieldsOf. With an identifier literal in the guard it also imports parse<Id> unused. GHC reports -Wunused-imports, which is an error under -Werror."
expected: "Generated modules compile without warnings under the flags the package's own generated-output stanza uses. The import should be emitted only when a command-rooted alias or a rendered literal needs it."
reproduction:
  - Check and scaffold the specification in evidence/BUG-17-master-unused-transducer-imports.txt, whose only guard is `reg.fallback == Fallback.Declared`.
  - Open the generated Transducer module and observe the RegFieldsOf import with no use.
  - Compile it with -Wunused-imports -Werror, or add such an aggregate to a keiro-dsl conformance suite, and observe GHC-66111.
  - Replace the guard with an identifier register compared with an identifier literal and observe the unused parse<Id> import, GHC-38856.
workaround: "Add a conjunct that compares a command field with the register, such as `cmd.fallback == reg.fallback`, which makes RegFieldsOf used; or compile generated modules without -Werror for unused imports."
reviews:
  - kind: model
    reviewer: process:claude-code
    reviewed_at: "2026-12-03T02:57:21Z"
    document_timestamp: "2026-12-03T02:57:21Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: claude-fable-5-2
    effort: unspecified
    context: "Owner report. The RegFieldsOf import was reproduced from the reduced specification with the built executable; both GHC errors were observed when compiling an earlier form of keiro-dsl/test/fixtures/replay-disjointness.keiro inside the keiro-dsl package. The cause was read in keiro-dsl/src/Keiro/Dsl/Scaffold.hs."
---

# A transducer with only register-rooted nominal comparisons imports names it does not use

Found while building the characterization suite for
[ExecPlan 353](../plans/353-report-at-check-time-a-same-event-guarded-pair-keiki-cannot-prove-disjoint.md).
The transcript is in
[evidence/BUG-17-master-unused-transducer-imports.txt](evidence/BUG-17-master-unused-transducer-imports.txt).

## Observed behaviour

```text
Generated/ReplayDisjointness/EnumPair/Transducer.hs:20:1: error: [GHC-66111] [-Wunused-imports, Werror=unused-imports]
    The import of ‘Keiki.Generics’ is redundant
```

The transducer renderer in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs` emits the import
whenever the module has any projection alias:

```haskell
++ ["import Keiki.Generics (RegFieldsOf)" | not (null projectionAliases)]
```

`RegFieldsOf` is used only by `commandFieldsType`, which appears in command-rooted
aliases (`K.inpProj ... (#field :: K.Index (RegFieldsOf <Command>Data) T)`). A
register-rooted alias is annotated with the register file type and does not use it. An
enum or identifier register compared with a literal produces exactly one register-rooted
alias, so the import is unused.

The second import has a similar cause. A comment in the same module says only a literal
names `parse<Id>`, but an identifier literal on one side of a guard comparison is
rendered as wire text (`K.lit ("case_..." :: Text)`), not through the parser.

## Impact

A consumer that compiles generated modules with `-Werror`, as this repository's
`generated-output` stanza does, cannot build such an aggregate. Existing conformance
suites do not show it because their nominal guards also read a command field.

## Possible fix

Emit the `RegFieldsOf` import only when some alias is command-rooted, and the
`parse<Id>` import only for literals the renderer passes to the parser. Add a
conformance aggregate whose only guard is a register-rooted nominal comparison.

## Resolution

Fixed on master on 2026-12-03 (UTC) under [ExecPlan 354](../plans/354-emit-transducer-imports-only-for-names-the-module-uses-to-fix-bug-17.md), as the
possible fix describes. `commandRootedProjection` decides the `RegFieldsOf` import and
`typedParsedLiteralNominals` decides the parser import, in the transducer and in the
event-stream module, which had the same literal rule. The compiled suite
`keiro-dsl-conformance-initial-guarded-pair` contains an aggregate for each import
(`EnumRegisterGuard`, `IdLiteralGuard`) and builds under the package's `-Werror`.
The 63 existing conformance suites regenerate byte-for-byte unchanged.

The same suite found a third unused name of this kind,
[BUG-19](19-transducer-binds-the-command-payload-unused-for-a-register-only-transition.md),
fixed under the same plan.
