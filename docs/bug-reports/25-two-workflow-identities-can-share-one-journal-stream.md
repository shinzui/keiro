---
type: Bug Report
title: Two workflow identities can share one journal stream
description: "A workflow's journal stream is wf:<name>-<id>, and both a definition name and an id may contain '-', so (order-fulfillment, x) and (order, fulfillment-x) write one stream. Each replays the other's step results, and collecting one deletes the stream the other still uses."
generated:
  by: process:claude-code
  at: "2026-12-11T05:26:06Z"
bugId: BUG-25
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 365 adds migration 0035: a unique index over workflow_name || '-' || workflow_id admits one live identity per journal stream, so a second identity's start fails with WorkflowStreamShared and writes nothing. Pre-existing groups are marked by stream_share and their active members parked; marked rows are never run, and collection deletes the stream only with the group's last member."
severity: data-loss
origin: mori://shinzui/keiro
affects: mori://shinzui/keiro/packages/keiro
affectedVersion: "0.27.0.0"
environment: "keiro master at 84b3c48c (keiro 0.28.0.0 candidate), in the project Nix shell, GHC 9.12.4, PostgreSQL 18.6, aarch64-darwin. Found while drafting plan 365 on 2026-12-09 and reproduced on 2026-12-11 (UTC) under plan 365 milestone M1."
observed: "runWorkflow for (order-fulfillment, x) with one step reserve returning 1 completes with 1. runWorkflow for (order, fulfillment-x) with a step of the same name returning 2 then completes with 1, the first workflow's result, because replay reads wf:order-fulfillment-x and finds reserve. After both complete, one collection pass that collects only (order-fulfillment, x) deletes wf:order-fulfillment-x, while the row of (order, fulfillment-x) remains."
expected: "At most one live workflow identity per journal stream: the second identity is refused with a named error and writes nothing, and collection never deletes a stream that another identity still uses."
reproduction:
  - "Run nix develop -c cabal test keiro:test:keiro-test --test-options='--match \"workflow stream collision\"' with the two cases of keiro/test/WorkflowStreamCollisionSpec.hs not pending; both fail as in evidence/BUG-25-master-shared-workflow-journal-stream.txt."
workaround: "Do not register two definition names where one is the other followed by '-' and more text, or ensure ids of the shorter name never start with the rest of the longer name. Names built with mkWorkflowName cannot contain '-' and cannot collide."
reviews:
  - kind: model
    reviewer: process:claude-code
    reviewed_at: "2026-12-11T05:26:06Z"
    document_timestamp: "2026-12-11T05:26:06Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: claude-opus-5-5
    effort: unspecified
    context: "Reproduced with the plan 365 M1 test module. The step index and instance rows are keyed by (id, name) and do not collide; only the journal stream and its snapshot are shared. Whether 0.27.0.0 behaves the same was established by reading: workflowStreamName and the identity rules for '-' are unchanged since 0.27.0.0."
---

# Two workflow identities can share one journal stream

Found while drafting plan 365 and reproduced on master under its milestone M1. The
transcript is in
[evidence/BUG-25-master-shared-workflow-journal-stream.txt](evidence/BUG-25-master-shared-workflow-journal-stream.txt).

## Observed behaviour

```text
  1) workflow stream collision keeps each identity's own step results when two identities name one stream
       expected: Right (Completed 2)
        but got: Right (Completed 1)
  2) workflow stream collision keeps the shared stream while another identity still uses it
       expected: 1
        but got: 0
```

`workflowStreamName` (`keiro/src/Keiro/Workflow/Types.hs`) builds `wf:<name>-<id>`.
`mkWorkflowDefinitionName` and `mkWorkflowId` both admit `-`, so the boundary between
name and id is not recoverable from the stream name. `loadJournal` folds every
`StepRecorded` event of the stream into a map keyed by step name alone, and
`deleteWorkflow` (`keiro/src/Keiro/Workflow/Gc.hs`) hard-deletes the stream of the
identity it collects.

## Resolution

Planned by
[plan 365](../plans/365-prevent-two-workflow-identities-from-sharing-one-journal-stream.md),
under MasterPlan 49: a unique index on the instance table admits one live identity per
stream, and collection keeps a shared stream until its last member is gone.

Fixed on master by plan 365. Both cases of the reproduction now pass in
`keiro/test/WorkflowStreamCollisionSpec.hs`. The first case is replaced by "refuses a second
identity for an occupied stream and writes nothing", because the second start is now
refused. The second is seeded the way migration `0035` marks a pre-existing pair, because
0.28 can no longer create one. `keiro-ops preflight stored-data` reports shared streams
before an upgrade.
