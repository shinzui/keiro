---
type: Improvement Request
title: Read current workflow headers and selected steps in one bounded batch
description: >-
  Give embedded readers a set-based lookup of exact workflow identities and named steps
  at each observed generation.
timestamp: 2026-12-28T03:32:27Z
generated:
  by: codex-cli/gpt-6.3-astra
  at: 2026-12-27T20:03:27Z
requestId: IR-75
status: completed
completedAt: 2026-12-28T03:32:27Z
resolution: >-
  Plan 370 added lookupCurrentWorkflowsSession to Keiro.Workflow.Inspection.
  In keiro/test/WorkflowInspectionSpec.hs one statement matched 10, 200 and
  1,000 point reads for 1, 20 and 100 keys with eight labels, including all
  800 slots at capacity. Two independent pools observed only complete old or
  new generations. The tests distinguish missing data from JSON null, verify
  the 256 KiB input and 4 MiB result limits, and exercise read-only success,
  whole-batch refusal and storage errors. This change is unreleased.
origin: mori://shinzui/shikigami
plan: docs/plans/370-read-current-workflow-headers-and-selected-steps-in-one-bounded-batch.md
targetPlan: mori://shinzui/keiro/plans/370-read-current-workflow-headers-and-selected-steps-in-one-bounded-batch
relatedPlans:
  - mori://shinzui/shikigami/plans/168-discover-agents-and-follow-authorized-runs-across-the-deployment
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
      Author check against lookupInstanceSession, lookupStepResultTx and the inspection paging APIs
      at a44124e4. This proposal has no implementation or independent review yet.
  - kind: model
    reviewer: codex-cli
    reviewed_at: 2026-12-27T20:23:20Z
    document_timestamp: 2026-12-27T20:03:27Z
    scope: technical-accuracy
    outcome: approved
    provider: openai
    model: gpt-6.3-astra
    effort: unspecified
    context: >-
      Verified the API gap at d004ceb4 and the two header passes around eight
      point reads in gatherAdmittedBatch at mori://shinzui/shikigami (7b4f5ff5).
      On a fresh migrated PostgreSQL database, the corresponding Keiro calls
      executed 10, 200 and 1000 prepared reads for 1, 20 and 100 nonadjacent
      keys. Inspection pages and counts cannot return this selection. This
      confirms the need. Implementation and acceptance remain open.
acceptanceCriteria:
  - id: AC-1
    statement: >-
      The query count is independent of key and label counts within the supported batch.
    verification: >-
      Measure statements for 1, 20 and 100 nonadjacent workflows with eight labels and
      unrelated large journals. Compare results with the point APIs on stable data.
  - id: AC-2
    statement: Every result uses one consistent snapshot and preserves absence.
    verification: >-
      Race a rotation with the read. Verify a coherent old or new generation, missing
      instances, absent steps, JSON null, duplicates and identical ids under different
      names.
  - id: AC-3
    statement: Request and response costs have documented bounds and typed refusals.
    verification: >-
      Exercise excessive counts and bytes, empty input and storage failure. Verify no silent
      truncation, unrelated payloads, leases, queue activity or journal writes.
---

# Read current workflow headers and selected steps in one bounded batch

[ExecPlan 370](../plans/370-read-current-workflow-headers-and-selected-steps-in-one-bounded-batch.md) covers this request.

Shikigami selects original admissions before applying access policy. A fleet
page may contain arbitrary, nonadjacent keys. The existing inspection pages
in [IR-30](complete-workflow-inspection-primitives-for-http.md) enumerate a
range or one owner. Counts cannot establish membership or lifecycle. A
completed header alone cannot distinguish a successful run from a refused
one.

The consumer currently checks headers with `lookupInstanceSession` and
reads selected steps with `lookupStepResultTx`. Sharing a connection and
a read-only step snapshot still costs one query per coordinate. See
`mori://shinzui/shikigami/okf/friction-log/concepts/FRIC-165`.

Expose an owning-library read taking exact name and id pairs and a small
allowlist of step names. Return the header and only those results for its
current generation together. Keep authorization and interpretation of
step values in the application. The client needs up to 100 keys and eight
labels per detail request. Larger selection windows can use bounded chunks.

The consumer is `mori://shinzui/shikigami/plans/168-discover-agents-and-follow-authorized-runs-across-the-deployment`.
Keep the database boundary in [ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md).
