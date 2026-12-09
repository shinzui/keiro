---
type: Improvement Request
title: Generate declarative event output mappings from fields(Command)
description: >-
  Keep identity event copies generated-owned when fields(Command) fully specifies their output,
  reserving hand-owned output holes for explicit transformations and external decisions.
timestamp: 2026-08-01T15:58:47Z
generated:
  by: human:nadeem
  at: 2026-07-31T23:44:22Z
requestId: IR-13
status: completed
origin: mori://shinzui/mori
plan: docs/plans/159-generate-complete-reachable-state-holes-and-spec-behavioral-conformance.md
completedAt: 2026-08-10T04:03:47Z
reviews:
  - kind: model
    reviewer: codex
    reviewed_at: 2026-07-31T23:44:22Z
    document_timestamp: 2026-07-31T23:44:22Z
    scope: technical-accuracy
    outcome: approved
    provider: openai
    model: gpt-5
    effort: unspecified
    context: >-
      Inspected Keiro 0.6.0.0 version-2 scaffold output for Mori and verified that total
      fields(Command) identity mappings remain create-once hand-owned output functions.
  - kind: model
    reviewer: claude-code
    reviewed_at: 2026-09-16T04:45:00Z
    document_timestamp: 2026-08-01T15:58:47Z
    scope: completion-evidence
    outcome: approved
    provider: anthropic
    model: claude-opus-5
    effort: high
    context: >-
      Bundle refresh at Keiro `708aa215`. Plan 159 is complete (8/8 progress items checked, none
      open) and its link resolves; `completed` is the accurate status. `= fields(Command)` still
      parses to `EventFromCommand` in `Keiro.Dsl.Parser.Aggregate`, with `Keiro.Dsl.EventOutput`
      owning the generated mapping. Scope was status, link integrity, and presence of the
      delivered capability in the current tree; the shipped behavior was not re-derived from a
      test run.
---

# Improvement Request: Generate Declarative Event Output Mappings From `fields(Command)`

## Status

**Implemented.**
[Plan 159](../plans/159-generate-complete-reachable-state-holes-and-spec-behavioral-conformance.md)
under [MasterPlan 27](../masterplans/27-repair-the-keiro-dsl-0-6-language-nominal-generation-and-workspace-regressions.md)
now generates total `fields(Command)` event terms directly and reserves named hand-owned output
obligations for behavior the DSL does not specify. The checked ownership model feeds validation,
fingerprints, scaffold records, generated transducers, diffs, and behavior obligations. Compiled
single-spec/workspace reports and restoring mutations prove that stale identity-copy functions are
obsolete and cannot affect runtime execution.

## Context

An event declared as `event Accepted = fields(Command)` completely specifies an identity mapping
from the accepted command payload to the emitted event payload. Keiro 0.6 nevertheless scaffolded
a create-once, hand-owned output function that copied every field from the command term into the
event term. The generated transducer called this hole.

That boilerplate is not a domain decision. Once generated, it can drift from the specification,
survive field evolution incorrectly, or require manual edits merely to restate the schema. It
weakens the claim that version-2 expressions and transducers are authoritative for declared
behavior.

## Requested Change

Generate event output terms directly whenever the event declaration and disposition determine a
total mapping. `fields(Command)` should use the already resolved field identities, selector and
wire aliases, and nominal types. Hand-owned output hooks remain available for explicit field
expressions, transformations, enrichment, generated values, or effectful decisions that the DSL
does not describe.

The generated-vs-hand-owned boundary must be represented in fingerprints, diffs, scaffold records,
and conformance coverage so changing an event from declarative to custom output is visible.

## Acceptance

1. An emitted `fields(Command)` event with compatible fields requires no create-once output hole.
2. The generated transducer constructs the event from the checked command term and compiles with
   direct, aliased, optional, nominal, `Time`, and `Natural` fields.
3. Adding, removing, renaming, or changing a copied field updates generated code and produces the
   appropriate compatibility/replay findings without manual edits.
4. Explicit transformed or externally derived output remains a clearly named hand-owned obligation.
5. Check rejects a disposition whose declarative event output is not total or type-correct.
6. Forward/replay and mutation tests prove the generated mapping is the one used at runtime.
7. Re-scaffolding cannot preserve stale hand-owned identity-copy functions as hidden behavior.

## Requested Deliverables

- A checked event-output mapping model shared by validation, scaffold, diff, and harness code.
- Generated transducer lowering for total declarative mappings.
- An explicit grammar/binding path for genuinely custom outputs.
- Compatibility, scaffold-adoption, and mutation tests, plus released Keiki 0.7 detailed
  forward/replay attribution.
- Documentation of the generated/hand-owned behavior boundary.
