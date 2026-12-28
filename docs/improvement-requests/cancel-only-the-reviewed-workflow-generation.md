---
type: Improvement Request
title: Cancel only the reviewed workflow generation
description: >-
  Provide generation-checked cancellation with a recoverable operation identity for
  top-level and linked workflows.
timestamp: 2026-12-27T23:51:48Z
generated:
  by: codex-cli/gpt-6.3-astra
  at: 2026-12-27T20:03:27Z
requestId: IR-77
status: completed
completedAt: 2026-12-27T23:51:48Z
resolution: >-
  Plan 369 added previewWorkflowCancellation and cancelReviewedWorkflow in
  Keiro.Workflow with a durable operation receipt in migration 0036.
  keiro/test/ReviewedCancellationSpec.hs exercises stale target and parent
  rotations, four competing writers, rollback, and exact replay across
  restart and replacement. This change is unreleased.
origin: mori://shinzui/shikigami
plan: docs/plans/369-cancel-only-the-reviewed-workflow-generation.md
targetPlan: mori://shinzui/keiro/plans/369-cancel-only-the-reviewed-workflow-generation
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
      Author check against the continued-as-new retry and linked-child paths in cancelWorkflow
      at a44124e4. This proposal has no implementation or independent review yet.
  - kind: model
    reviewer: codex-cli
    reviewed_at: 2026-12-27T20:21:46Z
    document_timestamp: 2026-12-27T20:03:27Z
    scope: technical-accuracy
    outcome: approved
    provider: openai
    model: gpt-6.3-astra
    effort: unspecified
    context: >-
      Verified the need at d004ceb4. In PostgreSQL, previewed generation 0 and ran
      continueAsNew before cancelWorkflow for a top-level workflow and a linked child.
      Both wrote the cancellation marker only on generation 1. The child link became
      ChildCancelled and the parent received the cancellation result. Both retries
      returned WorkflowAlreadyTerminal WfCancelled without an operation identity.
      This review covers the request. Plan 369 still needs implementation and race tests.
acceptanceCriteria:
  - id: AC-1
    statement: A stale target cannot affect a successor or its parent.
    verification: >-
      Rotate after preview and again at the append boundary. Test top-level and linked
      children, including changed parent generation. Verify no successor marker or stale
      parent result.
  - id: AC-2
    statement: Cancellation reports the actual winner under contention.
    verification: >-
      Race completion, failure and two cancellations. Check typed terminal, stale, missing
      and accepted outcomes against the journal, child status and parent wake.
  - id: AC-3
    statement: Recovery distinguishes replay from a different command.
    verification: >-
      Lose the reply after commit, restart and retry the same key. Verify one effect, the
      original attribution and refusal on changed coordinates. Another key cannot claim the
      result.
---

# Cancel only the reviewed workflow generation

The existing `cancelWorkflow` in [Instance.hs](../../keiro/src/Keiro/Workflow/Instance.hs)
takes a name and id. Its top-level path retries on a continued-as-new
marker. Its linked-child path can recurse after losing a transition.
Following the current instance is unsafe after a person has reviewed one
specific generation. A caller-side read followed by cancellation leaves
a race, and seeing a cancelled status after response loss cannot identify
which command won.

Add an opt-in operation that checks the exact expected incarnation and
generation at the durable transition. Preserve child result publication
and lifecycle precedence. Give the caller a way to identify the committed
outcome by a stable operation key, either through an owner receipt or an
atomic application receipt in the same transaction. Keep the current API
available for callers that deliberately follow the current generation.
Application authorization, descendant selection and orchestration stay
outside this primitive.

The consumer is `mori://shinzui/shikigami/plans/171-control-agent-work-through-attributed-commands-and-durable-receipts`.
Keep the database boundary in [ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md).
