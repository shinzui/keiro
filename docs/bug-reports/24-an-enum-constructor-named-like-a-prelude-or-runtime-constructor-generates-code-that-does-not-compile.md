---
type: Bug Report
title: An enum constructor named like a Prelude or runtime constructor generates code that does not compile
description: "check accepts an enum whose constructor is named Nothing or Never, but the generated Nominals module and the aggregate's EventStream module import Prelude and Keiro.EventStream unqualified, so the constructor is an ambiguous occurrence and the generated code does not compile."
generated:
  by: process:claude-code
  at: "2026-12-11T00:55:00Z"
bugId: BUG-24
status: confirmed
severity: degraded
origin: mori://shinzui/keiro
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.28.0.0"
environment: "keiro master at 5579308f (keiro-dsl 0.28.0.0 candidate), in the project Nix shell, GHC 9.12.4, aarch64-darwin. Found on 2026-12-11 (UTC) while implementing plan 358 milestone M5."
observed: "check prints OK for a source declaring enum { Nothing=nothing } and enum { Never=never } used as domain-outcomes types. The generated Nominals.hs fails with Ambiguous occurrence 'Nothing' (Prelude.Nothing or the generated constructor), and once that is renamed the aggregate's EventStream.hs fails with Ambiguous occurrence 'Never' (the generated constructor or Keiro.EventStream.Never)."
expected: "Either check refuses a constructor name that collides with a name the generated modules import unqualified, with a coded diagnostic, or the generated modules qualify or hide the colliding names so the code compiles."
reproduction:
  - "Append the aggregate and enums in evidence/BUG-24-master-enum-constructor-name-collision.txt to a source, run check (OK), scaffold, and compile the generated modules."
workaround: "Do not name an enum constructor Nothing, Just, Left, Right or Never (or any other constructor Prelude or Keiro.EventStream exports); choose another spelling and keep the wire spelling."
reviews:
  - kind: model
    reviewer: process:claude-code
    reviewed_at: "2026-12-11T00:55:00Z"
    document_timestamp: "2026-12-11T00:55:00Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: claude-opus-5-5
    effort: unspecified
    context: "Found while adding an all-accepted aggregate to the initial-guarded-pair conformance fixture under plan 358 M5; the enum names came from plan 358's F7 reproduction. Only Nothing and Never were compiled; the other names in the workaround are the same class by inspection, not by test. Whether 0.27.0.0 has the same defect was not checked."
---

# An enum constructor named like a Prelude or runtime constructor generates code that does not compile

Found while implementing plan 358 milestone M5 on master. The transcript is in
[evidence/BUG-24-master-enum-constructor-name-collision.txt](evidence/BUG-24-master-enum-constructor-name-collision.txt).

## Observed behaviour

```text
test/conformance-initial-guarded-pair/Generated/InitialGuardedPair/Nominals.hs:39:3: error: [GHC-87543]
    Ambiguous occurrence 'Nothing'.
...
test/conformance-initial-guarded-pair/Generated/InitialGuardedPair/AllAccepted/EventStream.hs:47:24: error: [GHC-87543]
    Ambiguous occurrence 'Never'.
```

The generated `Nominals` module imports `Prelude` implicitly, and the aggregate's
`EventStream` module imports `Keiro.EventStream (EventStream (..), SnapshotPolicy (..))`,
whose `SnapshotPolicy` has a `Never` constructor. The validator's generated-name rules
(`GeneratedOccurrenceCollision`) compare generated names with each other, not with names
the generated modules import.

## Resolution

Not planned yet. Reported to the owner from MasterPlan 49; plan 358 avoided the names in
its fixture and does not repair this.
