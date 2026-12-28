---
type: Improvement Request
title: Resolve a pending awakeable under its reviewed workflow guard
description: >-
  Let an embedded resolver atomically bind one decision receipt to a still eligible wait
  and the winning wake.
timestamp: 2026-12-28T04:16:03Z
generated:
  by: codex-cli/gpt-6.3-astra
  at: 2026-12-27T20:03:27Z
requestId: IR-78
status: completed
completedAt: 2026-12-28T04:16:03Z
resolution: >-
  Plan 371 added reviewAwakeable and prepareGuardedAwakeableSignal in
  Keiro.Workflow.Awakeable with suspension evidence in migration 0037.
  All 54 PostgreSQL examples in keiro/test/GuardedAwakeableSpec.hs passed.
  They exercise lifecycle contention, two identical approvals, rejection,
  timeout, silent rollback, acknowledgement and cleanup in either order,
  and receipt recovery after rotation and restart. Applications own the
  receipt, confirmation and authorization checks. This change is unreleased.
origin: mori://shinzui/shikigami
plan: docs/plans/371-resolve-a-pending-awakeable-under-its-reviewed-workflow-guard.md
targetPlan: mori://shinzui/keiro/plans/371-resolve-a-pending-awakeable-under-its-reviewed-workflow-guard
relatedPlans:
  - mori://shinzui/shikigami/plans/172-list-and-resolve-pending-agent-approvals-under-operator-authority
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
      Author check against signalAwakeableFromTraced and its terminal append refusal handling
      at a44124e4. This proposal has no implementation or independent review yet.
  - kind: model
    reviewer: codex-cli
    reviewed_at: 2026-12-27T20:22:38Z
    document_timestamp: 2026-12-27T20:03:27Z
    scope: technical-accuracy
    outcome: approved
    provider: openai
    model: gpt-6.3-astra
    effort: unspecified
    context: >-
      Verified the gap at d004ceb4 against the signal, journal and suspension paths
      and the consumer's resolver and timeout handler. The existing PostgreSQL test
      for a failed owner returns True with a completed promise and no wake step.
      The pending update checks only id and status. Neither the stored payload nor
      the deterministic event id identifies the winning caller. This validates the
      request. Plan 371 covers the new guard and its race and recovery tests.
acceptanceCriteria:
  - id: AC-1
    statement: Only a currently eligible wait can acquire a winning receipt.
    verification: >-
      Race cancellation, completion and rotation against a guarded signal. Refuse mismatched
      owners, stale generations, expired eligibility and cancelled waits without a new
      signal or receipt.
  - id: AC-2
    statement: All contenders converge on one attributable decision.
    verification: >-
      Race two identical payloads from different operation ids with rejection and a timer.
      Inspect the stored winner, payload, wake and timer identity. Losing requests cannot
      replace or claim the winner.
  - id: AC-3
    statement: Rollback and response loss preserve the decision and wake contract.
    verification: >-
      Inject a failed receipt write and a journal conflict. Then lose a successful reply and
      retry after restart. Verify no partial success and exactly one effective wake from the
      original winner.
---

# Resolve a pending awakeable under its reviewed workflow guard

Approval, rejection, local resolution and a timer can all race for one
wait. [Awakeable.hs](../../keiro/src/Keiro/Workflow/Awakeable.hs) returns
a Boolean from `signalAwakeable`. Its terminal journal refusal deliberately
allows the promise itself to settle. The owner may already have terminated.
`completeAwakeableTx` alone cannot provide the complete wake protocol.
Matching payloads also cannot distinguish two approvers.

Offer an additive guarded signal for an exact awakeable, owner incarnation,
generation and expected wait. Let the application check its deadline,
eligibility and authority in the same transaction and persist the unique
winning operation identity. Preserve the normal journal, wake and timer
event identity semantics. A separately committed wake needs an explicit
recovery path tied to that same decision. Leave ordinary signals and
legacy waits compatible. Application-specific approval data, credentials
and policy stay with the caller.

The consumer is `mori://shinzui/shikigami/plans/172-list-and-resolve-pending-agent-approvals-under-operator-authority`.
Keep the database boundary in [ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md).
