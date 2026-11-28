---
type: Improvement Request
title: Classify representation-preserving event field refinements
description: >-
  Compare the checked wire representation on both sides of an event field change
  when a total nominal binding wraps the existing scalar.
timestamp: 2026-11-28T22:27:03Z
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-11-28T22:27:03Z
requestId: IR-67
status: proposed
origin: mori://shinzui/keiei
acceptanceCriteria:
  - id: AC-1
    statement: A field retains compatible private-history and old-binary reads when an unchanged event version, key and presence policy use a total nominal binding over the same checked scalar representation.
    verification: Compare a plain Text field and a total mapped nominal Text field in otherwise identical event definitions, run the full diff gate, and exercise separately compiled old and new codecs against identical retained bytes.
  - id: AC-2
    statement: A Haskell type change has its own consumer-build verdict and the fold comparison still reports effects on guards and replay.
    verification: Read the six-surface report and run a fixture that also changes a fold guard.
  - id: AC-3
    statement: A changed wire representation or narrower decoder domain still receives the applicable breaking verdict.
    verification: Run negative controls for a changed representation and a binding that excludes an old valid value.
reviews:
  - kind: model
    reviewer: codex-cli
    reviewed_at: 2026-11-28T22:27:03Z
    document_timestamp: 2026-11-28T22:27:03Z
    scope: technical-accuracy
    outcome: approved
    provider: openai
    model: gpt-6.2-sol
    effort: unspecified
    context: >-
      Author review based on the released comparator, strict DSL validation
      and the independently compiled old and new Keiei event codecs.
---

# Classify representation-preserving event field refinements

Keiei's pre-use scalar audit needs distinct Goal title and intent types. Released
`keiro-dsl 0.26.0.0` accepts total mapped nominal types over `Text` under
`check --min-language 6 --deny-warnings`. A comparison of unchanged v1
`OrganizationalGoalDefined` and `OrganizationalGoalRevised` reports four
`EvtFieldTypeChanged` findings and exits 1 when gated on old-binary reads.
The results mark both private-history reads and old binaries reading new
events as breaking and recommend a stop-the-world rollout.

Two separately compiled generated codecs emitted identical v1 bytes for both
events and rejected the same null-title mutation. The new codec uses
`nominalToRepresentation` and `nominalFromRepresentation` over the same
`Text` field. Keiei retained its full compatibility gate and kept the candidate
out of the service. [Consumer friction](mori://shinzui/keiei/okf/friction-log/concepts/FRIC-13) · [Scalar qualification](mori://shinzui/keiei/plans/16-close-the-scalar-audit-and-qualify-the-integrated-service)

Use the checked representation, field label, presence policy, and decoder
domain to classify wire compatibility. Preserve the independent reports for
the generated Haskell type and aggregate fold. Require explicit evidence of
representation equivalence before treating any nominal replacement as safe.
