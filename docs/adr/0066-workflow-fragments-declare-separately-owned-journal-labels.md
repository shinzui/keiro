---
type: Architecture Decision Record
title: Workflow fragments declare separately owned journal labels
description: Fragment packages declare their journal labels independently and composing executables check those labels against the host workflow.
timestamp: 2026-12-03T23:01:00Z
docId: ADR-66
status: Accepted
date: 2026-12-03
originatingPlan: docs/plans/350-declare-workflow-fragments-from-separate-packages.md
---

# Workflow fragments declare separately owned journal labels

## Context

A workflow journals its result under a stable key. A package can run in a
workflow owned by another package and add keys to the same journal. Each
package needs a place to declare and evolve the keys it owns.

## Decision

Candidate Language 6 adds a fragment node to ordinary DSL sources. A fragment
names its host by the workflow's stable name and attaches to a top-level
extension point. The host owns rotation. Each package checks its own body
without the host. A separate composition file records the host unit and the
fragment units linked by an executable. When the host is present, the DSL
checks the point, the prefix rule, injected sleep fields, and uniqueness
across the whole journal. The composition can select external paths for
checking. Historical diff reconstructs the selected units from one Git commit.

| Change | Evolution verdict |
| --- | --- |
| Extension point added | Additive |
| Extension point removed or moved | Breaking |
| Extension prefix rule changed | Advisory |
| Fragment added | Additive |
| Fragment declaration removed or moved to another host or point | Breaking |
| Fragment stable name changed | Advisory, with independent body findings |
| Fragment body edited | The same classifier as a workflow body |
| Fragment unit selected or dropped, or host unit path changed | Advisory |

The runtime keeps the `Workflow` effect abstract. A recording interpreter
runs a body with an in-memory journal and returns the ordered operations it
reaches. Store-backed wake sources retain their effect constraints. The
recorder skips arming actions and ends at an await whose result is absent.

## Consequences

A package can compare the recorder's ordered trace with generated
`FragmentFacts` in a unit test. The composing executable owns its active
patch set, call sites, and fragment await signals.

Service topology publishes extension points and fragments under schema `/3`.
The performance gate uses a pre-recorder reference for the durable interpreter.
[Topology contract](0062-the-service-topology-is-a-versioned-keiro-owned-contract-emitted-under-the-lowest-sufficient-schema-id.md),
[benchmark release gates](0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md).
