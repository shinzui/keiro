---
type: Improvement Request
title: Guard application transactions against workflow generation changes
description: >-
  Allow an embedded owner to commit its own state only while a bounded set of reviewed
  workflow instances still matches.
timestamp: 2026-12-28T06:07:53Z
generated:
  by: codex-cli/gpt-6.3-astra
  at: 2026-12-27T20:03:27Z
requestId: IR-76
status: completed
completedAt: 2026-12-28T06:07:53Z
resolution: >-
  Plan 372 added Keiro.Workflow.Guard for 1–100 reviewed instances in one
  read-write Read Committed transaction. All 34 PostgreSQL examples in
  keiro/test/WorkflowGuardSpec.hs passed, including replacement, rotation,
  partial collection, rollback, overlapping guards and refusal before
  publication. The full repository verification passed. This change uses
  migration 0036 and is unreleased.
origin: mori://shinzui/shikigami
plan: docs/plans/372-guard-application-transactions-against-workflow-generation-changes.md
targetPlan: mori://shinzui/keiro/plans/372-guard-application-transactions-against-workflow-generation-changes
relatedPlans:
  - mori://shinzui/shikigami/plans/171-control-agent-work-through-attributed-commands-and-durable-receipts
reviews:
  - kind: model
    reviewer: codex
    reviewed_at: 2026-12-27T20:03:27Z
    document_timestamp: 2026-12-27T20:03:27Z
    scope: technical-accuracy
    outcome: commented
    provider: openai
    model: gpt-6.3-astra
    effort: unspecified
    context: >-
      Author check against currentGenerationTx, lookupInstanceSession and lifecycle lock ownership in the journal
      at a44124e4. This proposal has no implementation or independent review yet.
  - kind: model
    reviewer: codex-cli
    reviewed_at: 2026-12-27T20:22:23Z
    document_timestamp: 2026-12-27T20:03:27Z
    scope: technical-accuracy
    outcome: approved
    provider: openai
    model: gpt-6.3-astra
    effort: unspecified
    context: >-
      Verified the gap at d004ceb4 against the lookup, rotation and collection paths.
      In a two-session PostgreSQL 18.6 SQL reproduction, a root lock allowed a generation
      update before the original receipt and effect committed. A missing instance reported
      generation one with retained steps and zero without them. A delete and reinsert
      could reproduce every header field. This verifies the need for the guard only.
acceptanceCriteria:
  - id: AC-1
    statement: A missing or replaced member prevents guarded publication.
    verification: >-
      Use PostgreSQL to replace one member, rotate one, remove one and recreate an id at
      generation zero. Verify each stale set leaves the application receipt and effect
      absent.
  - id: AC-2
    statement: The guard lasts until the caller transaction ends.
    verification: >-
      Pause after a successful check, race a real rotation and removal, then commit or roll
      back. Require a serial outcome and no orphan application writes.
  - id: AC-3
    statement: A bounded set has a deterministic locking contract.
    verification: >-
      Exercise overlapping sets in reverse order, repeated keys, over-limit input and
      missing instances with retained steps. Check bounded refusal and unchanged ordinary
      workflow behavior.
---

# Guard application transactions against workflow generation changes

[ExecPlan 372](../plans/372-guard-application-transactions-against-workflow-generation-changes.md) implements this request.
See [Guarding application writes](../user/durable-workflows.md#guarding-application-writes)
for the transaction example and [ADR-73](../adr/0073-application-publication-holds-shared-workflow-instance-locks.md)
for the lock order.

A resource root belongs to the application. Stopping fresh admissions
requires a locked recheck of all affected runs. The root lock orders
resource reservations but does not order Keiro rotation or removal.
`lookupInstanceSession` gives a point observation. `currentGenerationTx`
uses the maximum retained step generation with zero as its fallback.
Neither establishes a live instance identity through application commit.

Provide a supported transaction guard for expected name, id, generation
and instance identity, including protection against removal and recreation
at generation zero. It must compose with application-owned locks and
receipt publication, without exposing internal lock strings. Document lock
ordering, applicable isolation levels and the behavior of unsupported or
ambiguous identities. A transaction may need to inspect selected journal
facts while the guard holds.

The application remains responsible for enumerating members, fencing new
members, checking permissions and auditing the decision. The guard itself
does not cancel, wake or change any workflow.

The consumer is `mori://shinzui/shikigami/plans/171-control-agent-work-through-attributed-commands-and-durable-receipts`.
Keep the database boundary in [ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md).
