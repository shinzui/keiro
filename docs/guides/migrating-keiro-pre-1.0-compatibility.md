---
type: Guide
title: Migrate to Keiro Language 6 before 1.0
description: Use Keiro 0.27.0.0 to migrate source, runtime APIs, and stored data for the Language 6 cutoff.
docId: DOC-33
tags: [keiro, dsl, language-6, migration]
generated:
  by: openai-codex/gpt-6.2-sol
  at: 2026-12-06T14:19:05Z
timestamp: 2026-12-13T04:10:00Z
---

# Migrate to Keiro Language 6 before 1.0

This guide was written for 0.27.0.0 (D), the deprecation release. D made
Language 6 stable. Languages 1–5 and source without a language declaration still
ran in D, and `keiro-dsl check` emitted `DeprecatedLanguageVersion` for those
inputs. 0.28.0.0 (R) executes only Language 6 and ends support for the retired
data formats below, so every migration step in this guide runs on D before the
environment moves to R. Read the open bug reports under
[Known Issues](../user/production-status.md#known-issues) before scheduling R.

## Migrate source and generated code on D

Check each input or workspace with D. Update each member, including members
that supply only types or contracts. Compile the generated modules and the
application-owned Holes, and run the service tests after regeneration. These are
0.27.0.0 commands: run them with D's `keiro-dsl`. The `--deny
DeprecatedLanguageVersion` line in particular is a D command; R executes only
Language 6 and no longer emits that warning.

```bash
# keiro-dsl 0.27.0.0
keiro-dsl check service.keiro-workspace
keiro-dsl diff --since <before-migration> service.keiro-workspace
keiro-dsl check service.keiro-workspace --min-language 6 --deny DeprecatedLanguageVersion
keiro-dsl scaffold service.keiro-workspace --out <existing-generated-root>
```

The `--deny DeprecatedLanguageVersion` line is for 0.27.0.0. The next release,
0.29.0.0, accepts the flag on its own `check` and `diff`, prints a notice that
the code is retired, and ignores it. The release after that rejects it as an
unknown code, so remove it from CI files after migrating.

A Language 5 declaration edit can suffice for a source that already uses
current forms. Review check and diff output before treating the edit as a
source-only change. Languages 1–4 and unversioned sources require reviewing
the grammar, generated APIs and reported replay impact across the intervening
contracts. Language 6 requires `reactions` for each process and a `group =`
clause for each read model. Declare catalog targets, a rebuild group and
projection ownership, then derive your read-model query policy from that
catalog. Use D to reconcile old scaffold or workspace ledgers. Record Hole
hashes before and after regeneration, and verify the second scaffold is
idempotent.

Reconcile every output tree on D. Releases after 0.28.0.0 do not migrate
one: their `scaffold` has no `--apply-name-migrations` or
`--apply-generated-haskell-edition`, and it refuses, before writing anything,
a sidecar under a name retired in 0.11.0.0, a ledger whose naming edition is
`legacy-v1` or `idiomatic-v1`, and a `process-reaction` row with no version.
0.27.0.0 is the migration tool for these trees.

## Move hand-written code to current APIs

- Construct read models through `ReadModelBlueprint` and its checked builders.
  Choose `QueryCursorAuthority` and `QueryFreshness`. Use
  `runQueryWithFreshness` and use a concrete position for `WaitForPosition`.
- Register projection catalogs and use `beginGroupRebuild` and
  `finishGroupRebuild` for rebuilds.
- Use `enqueueProducerEventTx` for replay-safe producer identity.
  Use `freshIntegrationEvent` for intentionally fresh envelopes.
  Record projection distance with `recordProjectionGlobalPositionDistance`.
- Construct workflow identities with `mkWorkflowName` and `mkWorkflowId`.
  Use `mkWorkflowDefinitionName` for stable declaration names containing hyphens
  or hashes. Read the original text through `unWorkflowName` and `unWorkflowId`.
  Hand-written positional managers can continue using
  `runProcessManagerOnce` and `runProcessManagerWorker`. Generated DSL
  managers use reactions and target-keyed dispatch.
- Adapt hand-written code to the signatures R changed: `parseSleepPayload`
  returns `Either Text (Maybe (Text, Int))`, `dispatchDeduplicatedCommand` takes
  one `EventId` instead of a probe list, `ResumeLogEvent` gains
  `ResumeWorkflowParked`, `WorkflowGcCandidate` gains `streamShare`, and
  `ReadModel` is read through `readModelName`, `readModelVersion`,
  `readModelShapeHash` and `readModelBlueprint`. The
  [upgrade edge](../../blueprints/keiro-upgrade/migrations/0.27.0.0-to-0.28.0.0.md)
  lists each change with its old form.

## Decide how each environment will adopt R

R supports a fresh environment on the current contract or an application-owned
migration or rebuild into that contract. Inventory events, snapshots,
projections, queue archives and pending jobs, timers, process fan-out, workflow
generations and operator replay sources separately. Finish, migrate, rebuild,
or isolate unsupported work under D before routing it to R. Include old
payloads that could reappear through retry, redrive or operator replay.

The cutoff covers pre-UTF-8 deterministic IDs, the router's former
positional identity probe, deterministic generation-0 awakeable adoption,
gen-less sleep payloads, raw child successes, unmanaged projection registration
and obsolete ledger defaults. The current generation-0 workflow stream and
sleep timer identities remain supported, as do the current UTF-8 positional
manager identity, target-keyed router/reaction identity, and current codec
admission forms such as `keiro-calendar-day-v1`, `keiro-text-set-v1`,
`keiro-base16-bytes-v1` and `keiro-typeid-v5-or-v7-v1`.

Use these current formats when rehearsing recovery and checking the data that
will reach R.

| Data | Current contract |
| --- | --- |
| Aggregate event replay | Language 6 selects `keiro-dsl/runtime-semantics/5`. The generated event codecs still read retained raw direct nominal ID text during replay. New submissions must pass the declared ID admission domain. |
| Aggregate snapshots | The discriminator is the tuple `state_codec_version`, `regfile_shape_hash`, `state_shape_hash`. The default body has `state` and `registers`. The state hash includes the fold fingerprint when configured. A discriminator change calls for replay from events. |
| Integration receipts and queue messages | Integration payload bytes travel with `IntegrationEvent` headers, including `keiro-message-id`, `keiro-event-type`, `keiro-schema-version` and `content-type`. Versioned PGMQ jobs use the `keiroJobCodec` fields `v`, `t` and `data`. Jobs that use `aesonJobCodec` carry application JSON directly. Check the codec assigned to each queue before migrating it or replaying its archive. |
| Workflow journal and timers | Journal codec version 1 uses a `kind` discriminator. `StepRecorded` carries `stepName`, `result` and `recordedAt`. A child await result carries `ok`, `cancelled` or `failed`. A sleep timer has `kind: keiro.workflow.sleep`, a full `sleep:` step name in `step`, and an integer `gen` identifying its owner. Keep the workflow step index used for recovery. |
| Scaffold history | Keep the `keiro-dsl scaffold record v1` context ledger or `keiro-dsl workspace scaffold record v1` workspace ledger with explicit Language 6 and `idiomatic-v2` rows. The workspace ledger records the source language of each member. Preserve the recorded Hole hashes during adoption. |

A sleep timer missing `gen` fails decoding before it can append a completion.
A raw child result fails when the parent resumes. Finish those workflows on D
or migrate their stored data before starting them under R.

## Run the stored-data preflight on D

Before applying R's migrations, run the read-only preflight against the D
database:

```bash
keiro-ops --database-url "$DATABASE_URL" --json preflight stored-data
```

It reports a count and sample rows for each category of stored data R parks,
dead-letters or refuses, and exits 3 when a blocking category matches. Each
statement is a plain `SELECT` taking only `ACCESS SHARE` locks, so it does not
block workers; run it before the migration, not during it. The workflow-identity
statement is a one-off sequential scan of `keiro_workflows` that no index can
serve, and the shared-stream statement scans and aggregates the same table. The
upgrade edge quotes every statement, names what each one scans, and says what to
do on D about each non-empty category; the
[operations guide](../user/operations.md#stored-data-preflight) holds the
command's exact SQL. No figure exists for how long the report takes; measure it
on a copy of your data if the workflow table is large.

## Prepare operators for R

- Migration `0034` takes an exclusive lock on `keiro.keiro_outbox` with its
  first statement and holds it while it rewrites every retained row and rebuilds
  three indexes. Every transaction that enqueues, publishes or inspects the
  outbox waits for that time. Stop publishers, stop the services that enqueue or
  accept that their commands stall, and run `keiro-ops outbox gc-sent --force`
  beforehand to shrink the table. The migration waits at most five seconds for
  the lock and then fails with PostgreSQL error `55P03` having changed nothing.
  How long it holds the lock was not measured; measure it on a copy of your data.
- `keiro-ops outbox list` inserts a `seq` column after `id`
  (`id, seq, source, …`), which moves every later column a script reads by
  position; its JSON form adds `enqueue_seq`.
- The `keiro.projection.lag` gauge is gone; dashboards and alerts read
  `keiro.projection.global_position_distance`.
- Migration `0035` and the workflow processes to stop before it are described in
  the upgrade edge.

Keep the published D package set and its matching `keiro-0.27.0.0` Git tag.
From that tag, `nix develop -c cabal build all` builds the
matching source tree. Keep D isolated with old data until the application's
adoption rehearsal passes. Record source and API readiness separately from the
disposition of stored and in-flight work. Check the release notes for the
published cutoff before scheduling an R rollout.
