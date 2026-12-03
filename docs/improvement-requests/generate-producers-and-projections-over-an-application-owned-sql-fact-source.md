---
type: Improvement Request
title: Generate producers and projections over an application-owned SQL fact source
description: >-
  Let a checked workspace declare that its facts come from an application-owned SQL
  ledger rather than Kiroku event history, so generated producer drafts, projection
  catalog writers, rebuilds and dispatch stop requiring a hand-written adapter for
  each of them.
timestamp: 2026-12-03T03:49:07Z
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-03T03:49:07Z
requestId: IR-69
status: proposed
origin: mori://shinzui/kawa
acceptanceCriteria:
  - id: AC-1
    statement: An outbound contract can name an application-owned row type as its source, and scaffold emits the typed draft mapping for it, including a nested contract body.
    verification: Scaffold a fixture whose publisher reads a SQL row type with a nested body field, compile the generated module, and observe a conformance case that produces the expected wire record from a sample row.
  - id: AC-2
    statement: A projection catalog can declare a non-Kiroku fact source on a shared preserve target, and the generated catalog supplies a writer and a projection-scoped rebuild hook that the application feeds with its own rows.
    verification: Generate a catalog for two logical projections over one preserve target backed by a fixture SQL source, rebuild one, and observe that the other projection's rows and checkpoint survive.
  - id: AC-3
    statement: A dispatch declaration either emits a runtime routing artifact or is reported by check as producing none.
    verification: Run check and scaffold on a fixture with a dispatch declaration and observe either a generated routing module used by a compiled test, or a located check diagnostic.
  - id: AC-4
    statement: The user documentation states which generated producer, catalog, rebuild and dispatch pieces require Kiroku event history.
    verification: Read the projection catalog and integration guides and confirm each generated piece names its source requirement.
reviews:
  - kind: model
    reviewer: claude-code
    reviewed_at: 2026-12-03T03:49:07Z
    document_timestamp: 2026-12-03T03:49:07Z
    scope: technical-accuracy
    outcome: commented
    provider: anthropic
    model: claude-opus-5-5
    effort: unspecified
    context: >-
      Author review while reviewing Kawa MasterPlan 6. The observations are taken from
      Kawa's accepted adoption evidence and from the Surprises sections of Kawa plans 33
      and 34, recorded by another agent on 2026-11-23 against keiro-dsl 0.26.0.0; they
      were not re-run. A search of keiro-dsl and keiro-core at b23957d5 and of the user
      documentation found no SQL-owned source declaration. No Keiro source was changed
      or executed for this request.
---

# Generate producers and projections over an application-owned SQL fact source

## Status

Proposed. No plan implements it.

## Observation

Kawa records incoming activity as facts in its own PostgreSQL ledger,
`public.activity_log`, and does not store them as Kiroku events. Its adoption of the
Keiro 0.26.0.0 runtime and Language 6 DSL drove two aggregates, intake, publication,
three PGMQ jobs and six read models from one checked workspace. Two independent slices
of that adoption met the same boundary: the generated code assumes that the facts come
from Kiroku event history.

On the publication side
(`mori://shinzui/kawa/plans/33-drive-kawa-intake-and-publication-from-checked-integration-contracts`),
scaffold emitted the `activity.v1` topic constant and the publisher policy, but no draft
for a SQL source, because the producer draft generator expects an aggregate or category
event. Keiro 0.26 also emits no nested C1 mapping for an application-owned source, so
Kawa encodes the nested envelope body with its own codec. The generated contract checks
scalar fields and scalar containers only.

On the projection side
(`mori://shinzui/kawa/plans/34-wire-checked-projection-queues-and-read-models-into-kawa`),
Language 6 requires a catalog owner to generate a read model, and the generated owner
interface consumes Kiroku event history. The catalog's event-store writers and its
rebuild API therefore cannot read the SQL ledger. Kawa's three logical projections share
one physical table, so a whole-target reset would delete another projection's rows.
Dispatch declarations also emit no runtime module.

Kawa kept every generated piece it could use: the catalog registration, the queue codecs,
provisioning and policies, and the publisher's ordering and retry policy. It wrote
application adapters for the SQL tail, the outbound draft, the fan-out and the
projection-scoped rebuild. Each adapter is tested, but these are the places where the
checked workspace stops describing what runs.
[Kawa adoption evidence](mori://shinzui/kawa/masterplans/6-adopt-the-keiro-runtime-and-dsl-across-kawa)
· the feature register in `mori://shinzui/kawa` at `docs/evidence/keiro-adoption.md`
(artifact-level URI pending)

## Why this is a Keiro request

A service whose facts arrive from other producers, and are recorded rather than decided,
has no aggregate to own them. Writing those facts into Kiroku only so that the generated
code can consume them would create a second authority for the same fact. Kawa's adoption
plan rejected that explicitly. Only Keiro can widen the generated source shapes. Each
consumer can otherwise only add another adapter outside the checked contract.

## Requested outcome

A workspace can declare that a fact source is an application-owned relational source with
a typed row and an ordering coordinate, and the generated pieces accept it:

- The producer draft mapping, including nested contract bodies.
- Catalog writers, and a projection-scoped rebuild for logical projections that share a
  preserve target.
- A runtime artifact for dispatch declarations, or a check diagnostic that states none
  is produced.

The application still owns the SQL, its transactions and the reading of rows. The
generated code owns the mapping and the identity checks. Separate outcomes are
acceptable, and the order is the owner's choice. AC-3 and AC-4 are useful on their own,
because they make the current limits visible at check time and in the documentation.

## Out of scope

Generating SQL schema or queries for the application's ledger, and any change to how
Kiroku-backed sources behave.
