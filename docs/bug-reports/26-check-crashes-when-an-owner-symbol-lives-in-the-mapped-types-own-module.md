---
type: Bug Report
title: keiro-dsl check crashes when an owner symbol lives in the mapped type's own module
description: "check and scaffold end with an uncaught HaskellSelfImport when a binding, fixtures or initial symbol is qualified by the module that defines the consumer type, because a skeleton that imports itself is planned for that module."
generated:
  by: process:claude-code
  at: "2026-12-21T21:58:45Z"
bugId: BUG-26
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 367 plans no hand-owned skeleton for a module that defines the type its own symbols refer to. That module is consumer-owned and must already exist to supply the type. The obligations stay in --explain-bindings and in the ledger's binding rows."
severity: degraded
origin: mori://shinzui/keiro
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.28.0.0"
environment: "keiro master at a701a0fa, in the project Nix shell, GHC 9.12.4, aarch64-darwin. Found while drafting plan 367 on 2026-12-20."
observed: "keiro-dsl check prints 'validated Haskell import planning failed: HaskellSelfImport \"Wrapper.Domain\"' as an uncaught Haskell error and exits 1 with no located diagnostic. scaffold fails the same way."
expected: "The source is valid. check prints OK, and scaffold writes no file for the consumer's own module."
reproduction:
  - "Declare a mapped structural record whose haskell module is Wrapper.Domain and whose initial is Wrapper.Domain.zeroCount, and use it as a register, as in keiro-dsl/test/fixtures/mapped-owner-symbol-in-type-module.keiro."
  - "Run keiro-dsl check on that fixture with --min-language 6 --deny-warnings."
workaround: "Define the binding, fixtures and initial values in a module other than the one that defines the type."
reviews:
  - kind: model
    reviewer: process:claude-code
    reviewed_at: "2026-12-21T21:58:45Z"
    document_timestamp: "2026-12-21T21:58:45Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: claude-opus-5-6
    effort: unspecified
    context: "Reproduced with a binary built at e4e32a1c. The initial, fixtures and binding symbols of a mapped record crash, and so does a consumer nominal. A symbol in the module of a different mapped type does not crash. Opaque declarations share the code path and were not run separately."
---

# keiro-dsl check crashes when an owner symbol lives in the mapped type's own module

Found while drafting
[ExecPlan 367](../plans/367-support-checked-arithmetic-on-natural-wrappers-in-aggregate-writes.md).
The transcript is in
[evidence/BUG-26-master-owner-symbol-self-import.txt](evidence/BUG-26-master-owner-symbol-self-import.txt).

## Observed behaviour

```text
validated Haskell import planning failed: HaskellSelfImport "Wrapper.Domain"
```

`bindingSkeletonOwnersWithObligations` in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs` groups
the owner symbols by module and planned a hand-owned skeleton for each. A skeleton
imports the consumer type its symbols name. When the symbols live in the module that
defines the type, the skeleton imports itself, and import planning refuses that.

## Impact

A consumer cannot keep an initial value beside its type. A private newtype has to,
because only its defining module can construct a value.

## Resolution

Fixed on master by plan 367. A group whose symbols name a type defined in the same
module gets no skeleton. An owner symbol placed in the module of a different mapped
type never crashed, and that module still gets its skeleton.
