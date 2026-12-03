---
type: Bug Report
title: A transition that reads only registers binds the command payload unused
description: "The generated transducer names the command payload binder d whenever a generated transition has a guard or a write, even when neither reads a command field and no emitted event copies one, so the module has an unused binding."
generated:
  by: process:claude-code
  at: "2026-12-03T04:08:54Z"
bugId: BUG-19
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 354 names the binder d only when a guard or write renders a direct read of the payload, or an emitted event uses it; otherwise it is _d."
severity: degraded
origin: mori://shinzui/keiro
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.26.0.0"
environment: "keiro master at b23957d5 plus the fixes of plans 354 and 355, in the project Nix shell, GHC 9.12.4, aarch64-darwin. Found on 2026-12-03 (UTC) while building the regression suite for BUG-17 and BUG-18."
observed: "For a generated transition with a guard that reads only registers and with no emitted event field copied from the command, the transducer contains `B.onCmd inCtor<Command> $ \\d -> B.do` and never mentions d. GHC reports -Wunused-matches, an error under -Werror."
expected: "The binder is _d when nothing in the transition reads the command payload, as it already is for a transition with no guard and no write."
reproduction:
  - "Scaffold an aggregate with a transition whose guard is `reg.flag == false` and which emits nothing; see evidence/BUG-19-master-unused-payload-binder.txt."
  - "Compile the generated Transducer module with -Wunused-matches -Werror and observe GHC-40910."
workaround: "None in the source. Compile generated modules without -Werror for unused matches."
reviews:
  - kind: model
    reviewer: process:claude-code
    reviewed_at: "2026-12-03T04:08:54Z"
    document_timestamp: "2026-12-03T04:08:54Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: claude-fable-5-2
    effort: unspecified
    context: "Owner report, written after the fix. The GHC error was observed when first compiling keiro-dsl-conformance-initial-guarded-pair; the cause was read in keiro-dsl/src/Keiro/Dsl/Scaffold.hs. The same suite compiles after the fix."
---

# A transition that reads only registers binds the command payload unused

Found while building the regression suite for BUG-17 and BUG-18. The transcript is in
[evidence/BUG-19-master-unused-payload-binder.txt](evidence/BUG-19-master-unused-payload-binder.txt).

## Observed behaviour

```text
Generated/InitialGuardedPair/SilentSibling/Transducer.hs:35:30: error: [GHC-40910] [-Wunused-matches, Werror=unused-matches]
    Defined but not used: ‘d’
```

The transducer renderer in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs` decided the binder
name with

```haskell
isJust ((.guard) resolved)
  || not (null ((.writes) resolved))
  || any outputUsesPayload (zip [1 ..] ((.emits) transition))
```

so any guard or write counted as a use. A guard such as `reg.flag == false`, or a write
such as `count := reg.count + 1`, renders no `d.<field>`. The defect shows only when no
emitted event copies a command field either: a transition that emits nothing, or emits
an event with no fields.

## Resolution

Fixed on master on 2026-12-03 (UTC) under
[ExecPlan 354](../plans/354-emit-transducer-imports-only-for-names-the-module-uses-to-fix-bug-17.md). The new
`readsPayloadBinder` follows the renderer: a command field is read through `d` unless
it is a comparison operand that lowers to a projection alias. The compiled suite
`keiro-dsl-conformance-initial-guarded-pair` contains the reported transition, and a
unit example pins both binder spellings. The fix regenerates the 63 existing conformance
suites byte-for-byte unchanged.
