---
type: Reference
title: Keiro DSL Workflows and Operations
description: Declare Keiro DSL durable workflows and command, query, signal, and workflow-run operations.
docId: DOC-31
tags: [keiro, dsl, workflows, operations, reference]
generated:
  by: anthropic-claude-code/claude-opus-5
  at: 2026-09-28T00:00:00Z
---

# Keiro DSL Workflows and Operations

This page covers durable workflows and the named operation entry points. The
reference lists the clauses of [`workflow`](keiro-dsl-reference.md#workflow),
[`fragment`](keiro-dsl-reference.md#fragment) and
[`operation`](keiro-dsl-reference.md#operation) in order; this page explains how
to use them.

## Workflows

```keiro
language keiro-dsl 6
context hospital-capacity

workflow HospitalTransferReservation
  name "hospital-transfer-reservation"
  in ReservationWorkflowInput {
    reservationId:Id
    coolingOffDelay:Duration
  }
  out ReservationWorkflowSummary
  id from input.reservationId via idText
  body
    step create-transfer-hold -> ReservationHold
    patch fraud-check-v2 {
      step fraud-check -> FraudCheckResult
    }
    await reservation-confirmation -> ReservationConfirmation
    sleep cooling-off after coolingOffDelay
    child ship-order id input via shipChildId -> Text
    continueAsNew RolloverSeed
```

`name` is the stable workflow identity and follows the same rules and
cross-family uniqueness constraint as process and router names. `in` declares
an input type and optional field inventory; `out` declares the output type.
`id from input via fn` derives from the whole input, while
`id from input.field via fn` requires that field to exist.

The body is ordered, but replay matches journal records by label. Labels across
steps, waits, sleeps, children, and nested patches must be unique. A sleep's
delay names an input field, so time is injected rather than sampled. Child IDs
come from the named hand-owned derivation function.

`patch id { ... }` journals a durable branch decision for an in-flight
evolution. Patch IDs are unique across nested blocks and cannot contain `:`.
Do not reuse an old ID. Use a patch for a coordinated multi-step change; a
single changed step can usually receive a new label.

`continueAsNew SeedType` rotates an unbounded workflow to a new journal
generation. It may appear only as the final top-level body item, never inside a
patch.

Workflow behavior remains hand-owned. The scaffold generates durable facts and
runtime wiring, not the workflow's business body.

## Workflow fragments

A host workflow can declare named extension points, and separate packages can
declare the labels their code journals there.

```text
workflow AgentRun
  name "agent.run"
  in RunJob
  out RunResult
  id from input via runJobId
  body
    step open-session -> SessionId
    extension flows prefixed
    step finish -> RunResult
```

The fragment lives in the package that implements it. The string after `of`
matches the host's stable `name`.

```text
language keiro-dsl 6
context examples-pack

fragment ExamplesFlows
  name "examples"
  of "agent.run" at flows
  body
    step examples-classify -> Classification
    await examples-review -> ReviewDecision
    patch examples-audit-v1 {
      step examples-audit -> AuditRecord
    }
```

A fragment may declare steps, awaits, sleeps, children and nested patches.
The host owns rotation. For a `prefixed` point, each declared label and patch
ID starts with the fragment's stable name followed by a hyphen. An open point
allows any valid label. Every fragment of a workflow shares its journal, so
labels and patch IDs must be unique across all of that workflow's points.

The composing executable calls fragment code at the indicated point, checks
its composition with `keiro-dsl check`, includes the selected fragments'
patches in `WorkflowRunOptions.activePatches`, and signals their awaits in
application code. A DSL `signal` operation targets an await declared by the
host workflow. When it names an await that a fragment declares instead, `check`
reports `AwaitSignalMismatch` naming that fragment; signal fragment awaits from
application code. Generated `FragmentFacts` lists the declared body and each
kind of label in order. Use the facts with the recording interpreter to test
a hand-written body. [Composition files](keiro-dsl-cli.md#composition-files),
[recording journal keys](durable-workflows.md#record-journal-keys-in-unit-tests).

## Operations

Operations name application entry points. Four shapes are supported. Operation
declarations are validated and diff-classified but produce no generated module
today; the command/query/signal/run implementation boundary is hand-owned.

### Command operation

<!-- keiro-example: fragment -->
```keiro
operation ConfirmReservation
  command on Reservation
    stream from reservationId via reservationStream
    project [ transferDecision ]
```

The aggregate, stream field, and projections must resolve. `via` names the
hand-owned stream derivation.

### Query operation

<!-- keiro-example: fragment -->
```keiro
operation QueryTransferDecision
  query transferDecision
    input TransferReservationId
    result Maybe TransferDecision
    consistency Strong
```

The read model must resolve. Consistency is `Strong`, `Eventual`, or
`PositionWait`; omitted consistency defaults to `Strong`. The result is kept as
a Haskell type phrase and can contain multiple identifiers.

### Signal operation

<!-- keiro-example: fragment -->
```keiro
operation SignalReservationConfirmation
  signal reservation-confirmation of HospitalTransferReservation
    key from reservationId via reservationWorkflowId
    value ReservationConfirmation
```

The workflow and await label must resolve, and `value` must equal the await's
result type. A mismatch would create a different awakeable identity or payload
and leave the workflow waiting.

### Run operation

<!-- keiro-example: fragment -->
```keiro
operation RunReservationWorkflow
  run HospitalTransferReservation
    input ReservationWorkflowInput
    outcome -> ReservationWorkflowRun
```

The workflow must resolve. The input and outcome names define the hand-owned
application boundary.
