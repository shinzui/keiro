---
type: Guide
title: Adopting Mapped Consumer Surfaces
description: Adopt Language 5 mapped declaration surfaces through the stable rollout gate.
docId: DOC-12
tags: [keiro, dsl, mappings, adoption]
generated:
  by: openai-codex/gpt-6.1-sol
  at: 2026-10-26T23:15:24Z
timestamp: 2026-12-07T00:15:32Z
---

# Adopting Mapped Consumer Surfaces

For commands run from this repository, enter `nix develop` first. It supplies
the project compiler, PostgreSQL, and Z3 used by the tests.

Published stable `keiro-dsl` Language 5 can carry one mapped declaration through every
supported private consumer surface: aggregate commands, private events and
registers; persisted workqueue payloads; read-model query input/result types;
and inline or catalog projections derived from an aggregate event source.

This is a published contract. Fleet rollout still requires both
[MasterPlan 34](../masterplans/34-make-keiro-dsl-regeneration-semantically-local-and-source-stable-before-wide-adoption.md)
and
[MasterPlan 35](../masterplans/35-make-mapped-types-first-class-across-queues-read-models-and-projections-before-fleet-adoption.md)
to be complete in the Keiro revision you intend to adopt. Passing those
repository gates authorizes adoption; it does not migrate a
service, drain a queue, rebuild a projection, or apply application DDL.

## What Is Covered

| Surface | Generated authority | Persisted or operational consequence |
| --- | --- | --- |
| Private event | Aggregate codec and harness | Old event payloads may require a version bump and upcaster. |
| Snapshot register | Aggregate transducer and structural conformance | Old snapshots may miss their discriminator and full-replay. |
| Workqueue field | `Queue`, `QueueCodec`, and `QueuePolicy` | Queued jobs retain schema-version-1 envelope semantics and may require a drain or transitional codec. |
| Query input/result | Read-model `QueryContract` aliases | Callers and the read-model implementation must recompile; SQL shape is not changed. |
| Aggregate projection | Inline/catalog handler relation and aggregate-source fingerprint | Every affected handler needs review; replayable catalog owners may require a group rebuild. |
| Declaration inventory | Service `StructuralConformance`, semantic-impact report, and ledger | Unused declarations still retain one service-level law and history row. |

Structural mappings generate exact JSON fields and total binding checks. Opaque
mappings retain the application type's `ToJSON`/`FromJSON` authority and finite
fixture evidence. A nested declaration inherits every checked consumer path
that reaches it.

Category and all-history projection sources remain heterogeneous decoder
boundaries. Public integration contracts and arbitrary SQL are not inferred as
private mapped consumers. Coverage reports keep those limits visible instead of
claiming structural proof.

## Establish The Adoption Baseline

Adopt one service at a time:

1. Pin a Keiro revision where both prerequisite master plans are complete.
2. Change the service or every workspace member to `language keiro-dsl 6`, then
   declare the complete queue/query/catalog authority the service actually
   owns. A preamble-only edit is not an adoption.
3. Run `check` with binding and coverage evidence. Resolve every opaque or
   unsupported boundary deliberately.
4. Scaffold once. Reconcile the generated Cabal fragment, fill new create-once
   bindings and holes, and review the Language 6 generated tree. Do not edit
   generated files to make the corpus check pass.
5. Compile and run the generated service conformance target. Persist the new
   semantic-impact ledger as the baseline; a legacy ledger correctly reports
   prior consumer evidence as unavailable.
6. Run `diff` against the deployed revision and assign each reported consequence
   to an owner before rollout.

The Keiro repository qualifies the same sequence with:

```bash
cabal test keiro-dsl:tests
bash keiro-dsl/test/mapped-surface-mutation-test.sh
cabal run -v0 keiro-dsl-corpus-regen -- check
```

The test suites include the locality case "pins exact generated locality and
keeps it constant under unrelated workspace growth", which proves that adding an
unrelated workspace member, aggregate, queue, read model, or projection does not
amplify an existing mapped edit's changed-file set, and the integrated
projections suite. The mutation gate deliberately corrupts every authority and
requires the named conformance boundary to turn red before restoring exact
bytes. `just verify` runs all three.

## Act On A Mapped Change

Treat semantic-impact consequences independently:

- A candidate-Language-6 nominal leaf keeps its declared domain type and
  Keiro-owned admission inside every structural path. Prefix, domain,
  representation, binding, and canonical-type changes inherit the event,
  snapshot, workqueue, or build-only query consequence of each named root;
  fixture-only changes remain evidence-only.

- `private-event-history`: bump the event schema and add/test a contiguous
  upcaster when old event JSON is incompatible. Run the real-log replay audit.
- `snapshot-hydration`: expect old snapshots to miss and full-replay; budget the
  load and use an explicit fold token for semantic changes that preserve shape.
- `workqueue-history`: deploy a backward-reading worker before a new producer.
  If no compatible decoder exists, stop producers and drain the old queue; a
  temporary dual-shape codec is the alternative. Never bless incompatibility by
  updating only a generated golden.
- `query-api`: recompile every caller and the hand-owned query body. Query aliases
  do not alter table columns, row codecs, shape hashes, or migrations.
- `projection-handler-review`: review each named inline/live/replay handler. A
  mapped event edit changes the aggregate-source fingerprint, not application
  SQL by inference.
- `projection-rebuild`: finish or abandon an incompatible active run, deploy the
  matching catalog and replay holes, and rebuild the named group under its
  runtime fence.
- `consumer-build`: rebuild the exact named consumer even when no persisted
  history consequence applies.

An opaque-or-`Text` to nominal migration is a `MappedFieldTypeChanged`, not an
automatic no-op. Run the generated historical codec comparison over committed
old-codec samples to establish valid-byte parity and malformed-ID rejection,
then follow the consequence above for every reported root. Parity can justify a
reviewed migration strategy, but it does not erase event versioning, queued-job
drain, snapshot rebuild, or consumer rollout ownership.

Application teams continue to own queue-drain timing, query caller rollout,
projection verification, read-model DDL and SQL migrations, and release
coordination. See [Evolution And Replayability](../guides/evolution-and-replayability.md),
[Work Queues](work-queues.md), and
[Read Models And Projections](read-models-and-projections.md) for the operational
procedures.

## Candidate construction rollout

Language 6 adds declaration-owned mapped register construction through `initial`
and `mapped(expression)`. Follow the [aggregate construction contract](keiro-dsl-aggregates.md#mapped-register-construction-in-candidate-language-6).
Keep the transition generated-owned and run declared lift cases, default runtime
validation, complementary-guard checks, and complete encoded/full replay. Review
the pure/total consumer function and bump its lift version whenever behavior changes.

Lift metadata is a consumer-build change; actual use independently changes the
aggregate fold and snapshot discriminator. Cases-only edits and unused lifts do
not select replay. Construction-aware replay comparisons resolve each actual
revision separately, including valid lift removal and source replacement, and
conservatively select the affected aggregate's old events and snapshot streams.
A cases table, bumped version, or rebuilt snapshot is finite repository evidence,
not consumer retained-history approval. Compare the required historical observations
before deployment and retain a compatible replay path where needed. No consumer
repository, deployment, or stored data is changed by this feature.


## Qualifying structural enum equality

Candidate Language 6 supports exact `==` and `!=` guards for one mapped structural
enum declaration, including qualified constructor literals. The
[scope example](keiro-dsl-types-and-mappings.md#exact-equality-for-structural-enums-candidate-language-6)
shows the same owner type inside a required record and as a direct command and
register. Generated structural conformance validates the total binding and finite
projection laws; application tests must also pin each owner's expected wire string.

Wait for a package release that includes this capability before replacing a
consumer's native-enum bridge. Re-scaffold and compile using that release, run its
binding/concrete/symbolic tests, and compare retained supported event bytes through
the old and new codecs. Separately compare register layout, fold identity, and the
three snapshot admission discriminators. Replay supported history, rebuild stale
snapshots, and compare full replay with hydration from an admitted compatible
snapshot. If byte parity cannot be established, use an explicit migration or a
fresh supported history baseline. Matching enum strings alone does not make a
bridge removal replay-neutral.

The adopter tracked by
`mori://shinzui/kotei/plans/103-reconstruct-recorded-failure-environments-for-inspection-and-debugging`
can retain its existing adapter until those consumer-owned release and history
checks pass. Keiro implementation evidence does not mark that adoption complete.
