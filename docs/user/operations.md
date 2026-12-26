---
type: Runbook
title: Operations
description: Deploy and operate Keiro applications, workers, rebuilds, retries, and production checks.
timestamp: 2026-12-25T23:58:47Z
docId: DOC-15
tags: [keiro, operations, deployment, runbook]
generated:
  by: human:nadeem
  at: 2026-10-14T03:37:57Z
---

# Operations

For commands run from this repository, enter `nix develop` first. It supplies
the project compiler, PostgreSQL, and Z3 used by the tests.

This page collects deployment and runtime concerns for Keiro applications.

## Operating Keiro

Install the `keiro-ops` package to get the standalone database operations
console. Point it at PostgreSQL with `--database-url`,
`KEIRO_OPS_DATABASE_URL`, `DATABASE_URL`, or the normal libpq `PG*` variables:

```console
keiro-ops --database-url "$DATABASE_URL" --help
keiro-ops --database-url "$DATABASE_URL" outbox backlog
keiro-ops --database-url "$DATABASE_URL" wf list --json
```

Every invocation verifies the live Keiro schema before opening the command
environment. Read-only commands report drift as warnings. Mutations fail closed
on drift unless the operator explicitly supplies `--allow-schema-drift`, and
they first return an exact preview plus a `--force` reinvocation. Permanent
stream operations also require the stream name to be typed in human mode.
`--json` emits the same result value as the human table and is the stable
automation surface.

Binding views recorded in `keiro.keiro_managed_read_objects` with
`managed_by = 'keiro'`, such as `keiro.external_read_<function>_binding`, are
allowed runtime additions when verification has table `SELECT` and schema
`USAGE`. Consumer-managed and unregistered additions are still drift, and
missing or changed migration-owned objects remain checked. A missing or
unreadable registry preserves the previous snapshot comparison.

The standalone executable can operate only on capabilities whose complete
contract lives in the database. Application-code-dependent commands are
mounted from the candidate application binary with `Keiro.Ops.AppHooks` and
`Keiro.Ops.mainWithHooks` (or by composing `opsCommandTree` and
`runOpsInvocation` into an existing parser):

```haskell
Ops.emptyAppHooks
  { workflowResume = Just (applicationWorkflowRegistry, resumeOptions)
  , timerFire = Just applicationTimerFire
  , replayAudit = Just (Ops.OpsAuditConfig applicationAuditTargets)
  , projectionCatalog = Just applicationCatalogOperations
  , aggregates = Just applicationAggregateInspectors
  , processManagers = Just applicationProcessManagerInspectors
  }
```

A DSL service can take all three read-only values from its generated
`<generated prefix>.Inspection` module: `inspectionAuditTargets` for
`replayAudit`, `projectionCatalogOperations inspectionProjectionCatalog` for
`projectionCatalog`, and `aggregateInspectors` for `aggregates`. That module has
one inspector for every declared aggregate. See
[Generated inspection catalog](keiro-dsl-workspaces-and-generated-code.md#generated-inspection-catalog)
for what it displays and when it is emitted.

A hook-dependent command is absent from help when its hook is absent. The
worked mounting point is `jitsurei/app/Main.hs`; inspect it with:

```console
cabal run jitsurei:exe:jitsurei-demo -- ops --help
```

The CLI is also the discipline behind Keiro's browser-reachable inspection
surface.
[ADR 40](../adr/0040-inspection-surfaces-are-a-bounded-exception-to-the-no-ui-stance.md)
sanctions that surface as a bounded exception to Keiro's no-UI stance: it
lives in sister packages, renders only `keiro-ops` commands and exported
library reads, keeps the preview-then-confirm gate on mutations, and never
grows metrics or trace views, which stay in OpenTelemetry (see
[Observability](#observability)).

### Durable subscription positions

Kiroku completed
`mori://shinzui/kiroku/okf/improvement-requests/concepts/IR-2` in
`kiroku-store` 0.4.0.0. The standalone console now reads that public durable
inventory; it does not query Kiroku's private tables. List every persisted
subscription/member checkpoint, including rows whose worker is no longer
running, in human or JSON form:

```console
keiro-ops stream subscriptions
keiro-ops stream subscriptions --json
```

Human output includes Kiroku's authoritative append frontier (`store_position`)
and Keiro's separately observed reachable event head (`visible_store_head`):

```text
subscription  member  checkpoint_position  checkpoint_updated_at       store_position  visible_store_head  global_position_distance
orders        0       35                   2026-08-09T14:00:00Z         45              42                  7
orders        1       40                   2026-08-09T14:01:00Z         45              42                  2
```

The JSON automation surface is stable:

```json
{
  "store_position": 45,
  "visible_store_head": 42,
  "checkpoints": [
    {
      "subscription": "orders",
      "member": 0,
      "checkpoint_position": 35,
      "checkpoint_updated_at": "2026-08-09T14:00:00Z",
      "global_position_distance": 7
    }
  ]
}
```

Inspect one subscription's members and slowest-member floor with:

```console
keiro-ops projection position --subscription orders
keiro-ops projection position --subscription orders --json
```

Projection JSON uses `members` for the matching rows and adds
`minimum_checkpoint_position` plus `maximum_global_position_distance`. A
missing subscription returns an empty `members` array and `null` summaries; it
does not manufacture member zero or checkpoint zero.

`global_position_distance` is the non-negative subtraction of a durable
checkpoint from `visible_store_head`, clamped at zero. `store_position` is
reported separately and may be higher after deletion. The distance is not an event count:
filtered, category, hard-deleted, and sharded histories may skip global
positions. A true relevant-event lag needs a compatible source frontier and a
definition supplied by the owning library, so there is deliberately no
`projection lag` command.

### PGMQ dead-letter queues

`keiro-ops pgmq dlq` operates a Keiro job's dead-letter queue by its logical
queue name and needs no application hook:

```console
keiro-ops pgmq dlq read --queue billing --limit 20
keiro-ops pgmq dlq read --queue billing --limit 20 --force
keiro-ops pgmq dlq redrive --queue billing --limit 100
keiro-ops pgmq dlq archive --queue billing --entry 42
keiro-ops pgmq dlq archive --queue billing --limit 100
keiro-ops pgmq dlq purge --queue billing
```

`read` reserves visible entries for 30 seconds and changes read counts; it is a
mutation and needs `--force` to execute. Without force it previews queue depth
and exits 1. `--json` includes the
preserved `original_headers`. `redrive`, `archive`, and `purge` are mutations: without
`--force` they preview the affected depth and print the `--force`
reinvocation. Reading, redriving, and count-based archiving hide each
inspected row for 30 seconds. A forced `purge` also asks for the queue name in
human mode, then calls the guarded `purgeDlq`: if a prior inspection left
rows hidden, the command fails and deletes nothing. `--force` authorizes the
purge after preview; it does not bypass that refusal. Archive the inspected
IDs with `archive --entry` or wait for visibility to expire, then retry.

For one listener with multiple owner surfaces, see
[Compose Runtime Inspection Surfaces](../guides/compose-runtime-inspection-surfaces.md).
The `/keiro/ws` socket and HTTP child share the same inspection budget.

## Database Requirements

Keiro runs on PostgreSQL through Kiroku and Hasql.

The Nix shell and Keiro's checked-in expected-schema snapshot use PostgreSQL 18.
Use that baseline for the verification and inspection commands in these guides.
Kiroku's migrations also support PostgreSQL 17: they provide the schema-qualified
`kiroku.uuidv7()` fallback there and an alias to the builtin on 18. A missing
unqualified `uuidv7()` is therefore not an inherent 17-only deployment blocker.
Validate the complete Keiro/application migration and schema-inspection path
before selecting another server major. The owning migration contract is
[mori://shinzui/kiroku/packages/kiroku-store-migrations](mori://shinzui/kiroku/packages/kiroku-store-migrations).

## Schema Initialization

Production deployments should run `keiro-migrate` before starting application
processes. See [Database Migrations](migrations.md) for the command, required
environment variables, and startup guidance.

There is no in-application schema initializer for the framework tables: the
embedded native `pg-migrate` components are the single source of schema truth.
Tests apply the same migrations to a template database (see the
`keiro-test-support` `withMigratedSuite` fixture) rather than creating tables
inline.

Keep in mind:

- user read-model tables are application-owned;
- schema evolution should be reviewed and applied through `keiro-migrate` plus
  your application migration tool;
- production rollouts should coordinate code version, codec version, read-model
  version, and shape hashes.

## Runtime Processes

Typical deployments have:

- web/API processes that call `runCommand`;
- projection workers for async read models;
- process-manager and router workers consuming subscription streams;
- timer workers polling due timers;
- outbox publisher workers that drain `keiro.keiro_outbox` (`claimOutboxBatch` /
  `publishClaimedOutbox`) to the configured destination;
- operational jobs for rebuilds, repairs, and inbox GC
  (`garbageCollectCompleted` pruning completed `keiro.keiro_inbox` rows).
- operator tooling that lists rejected dispatches and replays Kiroku
  subscription dead letters through idempotent handlers.

Keiro does not supervise these OS processes. Use your normal process manager,
container orchestrator, or service framework.

## Command Retries

`runCommand` retries optimistic concurrency conflicts. The command decision is
recomputed after each rehydrate.

Keep command handlers deterministic with respect to stored history. Generate
external ids before calling `runCommand` and pass them through command data or
`RunCommandOptions.eventIds`.

## Replayability Safety

Every command-side stream should be validated before it reaches a runner.
Public write APIs require `ValidatedEventStream`, which is produced by
`mkEventStream` or `mkEventStreamOrThrow` after Keiki checks hidden inputs, head
recoverability, inversion ambiguity, guarded reads, output-free state changes,
guard determinism, and dead edges. Treat validation failures as deploy-time
incidents: a replay-unsafe aggregate can make live state diverge from rebuilt
state after restart or snapshot fallback.

See [Replayability Safety](replay-safety.md) for the exact guarantee and the
application responsibilities that remain outside the type-level boundary.
When the candidate application mounts its audit targets, use the embedded
command as the deployment gate:

```console
yourapp ops replay-audit --target EventTypeChanged --json
yourapp ops replay-audit --full --json
```

Targeted mode accepts one or more affected stored event types. Full mode audits
every configured category. Both accept `--budget`, `--parallelism`, and
`--resume-from`; the process exits nonzero on a decode failure or seed
divergence.

## Idempotency

Use explicit idempotency whenever work may be delivered more than once:

- supply event ids for externally retried command submissions;
- use process-manager (and router) deterministic command ids;
- make async projections idempotent by source event id;
- make timer ids deterministic when scheduled from process-manager state;
- deduplicate inbound integration events through the inbox
  (`runInboxTransaction` keys on `(source, dedupe_key)`);
- keep external outbox-delivery handlers idempotent (delivery is at-least-once).

At-least-once delivery is normal for async workers in v1.

See [Dead Letters And Replay](dead-letters.md) before acknowledging rejected
dispatches or replaying terminal subscription failures.

See [Run And Operate Jitsurei](../guides/run-and-operate-jitsurei.md) for the
guide-backed local verification path and the operational assumptions behind the
example package.

## Read Models

Use `ReadModel.version` and `shapeHash` to force stale readers to fail closed.

For catalog-managed read models, register one validated
`Keiro.Projection.Catalog.ValidatedProjectionCatalog` at startup and operate a
whole rebuild group rather than individual tables. Mount
`ProjectionCatalogOperations` in `AppHooks`, then use the embedded commands:

```console
yourapp ops rebuild list
yourapp ops rebuild preview GROUP
yourapp ops rebuild start GROUP --run-id RUN --requested-by OPERATOR --reason TEXT
yourapp ops rebuild status RUN
yourapp ops rebuild resume RUN
yourapp ops rebuild abandon RUN --code CODE --detail TEXT
yourapp ops rebuild adopt GROUP
yourapp ops rebuild versioned start GROUP --run-id RUN --serving-revision V1 --candidate-revision V2 --page-size 100 --cutover-threshold 10 --cutover-lock-timeout-ms 2000 --retention-seconds 600 --requested-by OPERATOR --reason TEXT
yourapp ops rebuild versioned status RUN
yourapp ops rebuild versioned resume RUN
yourapp ops rebuild versioned abandon RUN
yourapp ops rebuild retired
yourapp ops rebuild drop-retired GENERATION_UUID
yourapp ops rebuild external-read CONTRACT VERSION
yourapp ops rebuild retire-external-read CONTRACT VERSION
yourapp ops rebuild reproject-stream GROUP PROJECTION STREAM --page-size 500 --max-events 1000
```

For a runnable local mount with the real `jitsurei-order-reporting` group, see
[Rehearse A Catalog Rebuild](../guides/run-and-operate-jitsurei.md#rehearse-a-catalog-rebuild).
That walkthrough distinguishes the standalone binary from an application
binary, shows read-only text/JSON inventory and preview, and keeps forced
execution scoped to the disposable example database.

`list`, `preview`, `status`, `versioned status`, `retired`, and `external-read`
are read-only. `start`, `resume`, `abandon`, their versioned counterparts,
`drop-retired`, `retire-external-read`, and `reproject-stream` return a preview unless `--force` is
supplied. The preview comes directly from
the mounted validated catalog and reports its fingerprint, qualified targets,
clear/preserve policy, sources, subscription and dedup resets, verification
hooks, lock scope, and destructive disposition. The runtime then fences the
group, captures one fixed head, prepares every declared target atomically,
replays with durable progress, verifies, and promotes. A failed run stays
fenced; repair the application-owned cause and resume the same run. Abandonment
records explicit failure evidence and does not expose partial data.

`reproject-stream` is the narrow repair path for an explicitly stream-scoped
projection in the persisted serving revision. Its preview reports the exact targets,
dedup identities, stream version/event count, expected dedup claims, reviewed event
limit, deletion/truncation state, and force invocation. The locked stream count must be
within `--max-events` before the group writer fence is acquired; increasing the default
1000-event limit is an explicit operational review. The forced operation then holds the
group writer fence for one transaction, refuses incomplete history or an active rebuild,
replaces only that stream's rows, verifies them, and
backfills dedup evidence without moving a subscription checkpoint. Use a full versioned
rebuild for schema changes or projections whose rows combine several streams.

To recover a rebuild stranded by the 0.12 identity migration, first run each
mutation without `--force` and review its preview. The run table's `group_slice`
column shows `$pre-canonical`, which means the historical run cannot be resumed.
Then execute the supported recovery sequence:

```console
yourapp ops rebuild abandon OLD_RUN --code operator.pre-canonical --detail "discard run stranded by migration 0024" --force
yourapp ops rebuild adopt GROUP --force
yourapp ops rebuild start GROUP --run-id NEW_RUN --requested-by OPERATOR --reason "fresh canonical rebuild" --force
```

Abandon records evidence and keeps the group fenced. Adoption stamps the
reviewed canonical slice but preserves the failed state, so startup registration
continues to fail with `RegisteredGroupStaleFingerprint` until that adoption
succeeds. The fresh start is allowed from `failed` after the slice matches; it
replays and verifies normally, and promotion returns the group to live service.
Use a new run id when retrying a start whose id was already persisted.

These commands wrap `catalogInventoryReport`, `previewRegisteredGroupRebuild`,
`startGroupRebuild`, `inspectGroupRebuild`, `resumeGroupRebuild`, and
`abandonGroupRebuild`, plus the supported versioned-generation and external-read
inspection/retirement APIs. There is no parallel name-to-action rebuild map.
The same boundary exposes `previewStreamReprojection` and
`reprojectCatalogStream`; the CLI does not duplicate their protocol.

`ClearBeforeReplay` uses a single foreign-key-compatible multi-table truncate
without `CASCADE`; undeclared references fail and roll the preparation back.
`PreserveAndReconcile` retains brownfield rows and therefore needs idempotent
replay adapters plus application verification. Application code owns desired DDL;
Keiro owns the schema-versioned staging, replay, validation, atomic promotion, and
retirement protocol described in
[Online Schema-Versioned Projection Rebuilds](../guides/online-projection-rebuilds.md).

## Snapshots

Snapshots are optional acceleration. Monitor hydration latency before enabling
them widely.

Snapshot corruption or shape mismatch falls back to full replay. Event-log
corruption does not.

## Stream Truncation

Keiro never truncates streams itself. Kiroku's per-stream truncation marker is
an operator-controlled visibility boundary, so take a covering Keiro snapshot
before moving it:

1. Inspect the snapshot with `keiro-ops snapshot show --stream STREAM`.
2. Run `keiro-ops snapshot truncation-preflight --stream STREAM --before VERSION`.
   Workflow journals have fixed public discriminators; aggregate streams also
   require `--state-codec-version`, `--regfile-shape-hash`, and
   `--state-shape-hash` from the candidate application.
3. Preview `keiro-ops stream truncate-before set STREAM VERSION` with the same
   discriminator flags, then re-run the emitted invocation with `--force` and
   type the stream name when prompted.
4. Run a command against the stream and monitor command errors before applying
   the same change broadly. Reverse the marker with
   `keiro-ops stream truncate-before clear STREAM`, also previewed before force.

If visible history begins after the hydration seed's next expected version,
Keiro fails closed with `HydrationGapDetected expected observed`. If the marker
is above the stream head and the stream appears completely empty, an append can
repeatedly collide with the still-existing stream and end in `ConflictFixpoint`.
Both operations are reversible: call `clearStreamTruncateBefore` to restore
per-stream visibility.

Truncation hides events; it does not delete them. Kiroku's `$all`, category,
and subscription reads remain unchanged. Keiro snapshots are rows in
`keiro.keiro_snapshots`, not Kiroku's snapshot-event convention; coverage is based on
the snapshot row's recorded stream version. See [Snapshots](snapshots.md) for
the snapshot contract.

## Timers

Timer workers claim one due timer at a time. Multiple workers can run concurrently
because claims use row locking with `SKIP LOCKED` (`claimDueTimer`). The default
worker policy requeues a row left in `Firing` for five minutes; configure that
timeout explicitly with `requeueStuckAfter` when the handler's normal runtime is
longer, or set it to `Nothing` when a separate recovery job owns requeueing.

### Stuck-row recovery runbook

Run this as a periodic operational job:

1. List candidates with `keiro-ops timer stuck list --min-age 5m` and optionally
   `--min-attempts N`.
2. Preview `keiro-ops timer requeue TIMER_ID`, `timer cancel TIMER_ID`, or
   `timer dead-letter TIMER_ID --reason TEXT` according to the row's intended
   disposition, then re-run the emitted command with `--force`.
3. In an application-embedded console, preview and run one bounded worker pass
   with `yourapp ops timer drain-once --limit N`; it is available only when the
   application mounts its timer-fire action.

The commands wrap `findStuckTimers`, `requeueStuckTimer`, `cancelTimer`,
`deadLetterTimer`, and `drainDueTimersWith`. For automatic attempt ceilings,
build validated `TimerWorkerOptions` with `maxAttempts` and
`requeueStuckAfter`; a claimed timer beyond the ceiling is dead-lettered instead
of fired.

A fire action that throws a synchronous exception does not stop the worker. The
row stays `Firing` with the exception text in `last_error`.
`keiro.timer.fire.errors` counts the failure, and the fire span carries an error
status. The pass then continues with the timers behind it. The row is requeued
like any stale claim, and a configured `maxAttempts` eventually dead-letters it.
`keiro-ops timer stuck list` shows these rows; read `last_error` to decide
whether to requeue, cancel or dead-letter them. Asynchronous exceptions still
stop the worker. So does an `Error e` effect that the caller handles outside the
worker, which is now reported on the row instead.

The workflow sleep fire action settles retired sleeps itself. A sleep owned by a
terminal workflow is cancelled. A sleep whose payload has no generation (written
before 0.28), or whose owner's stored identity is parked, is dead-lettered with
the reason in `last_error`. None of these rows reaches a process-manager
fallback action; only rows without the workflow-sleep kind do.

Monitor the `keiro.timer.stuck` gauge (rows still in `Firing` past the threshold; see
Observability) before and after a run to confirm the job is draining the backlog rather
than churning. `Dead` is a distinct terminal state and is not counted by that gauge; track
it with a separate query (`status = 'dead'`) if you want a dead-letter count.

## Durable Workflows

Durable workflows (`Keiro.Workflow`) journal each named step to `wf:<name>-<id>`
and resume by re-invocation. Use the standalone console for database-generic
inspection and repair:

```console
keiro-ops wf list --status failed
keiro-ops wf show NAME ID
keiro-ops wf steps NAME ID
keiro-ops wf journal NAME ID
keiro-ops wf resurrect NAME ID
keiro-ops wf lease release NAME ID
keiro-ops wf gc run-once --retention 30d --batch 100
```

Mutations preview before force. Three application-aware tasks remain:

- **Resume worker.** The embedded
  `yourapp ops wf resume-once --limit N` command runs one bounded pass through
  the mounted application registry; `runWorkflowResumeWorker` remains the
  continuous service loop. Each pass discovers instance rows that are `running`
  or `suspended` with a due `wake_after`, and re-invokes them through the
  application's `WorkflowRegistry`, so suspended workflows resume after their waits
  resolve and after a process restart. Repeat bounded passes while
  `ResumeSummary.advanced > 0`. A stopped pass with `sleep_due > 0` means the
  timer worker is behind, down, or a sleep timer was cancelled; run or repair the
  timer worker rather than issuing more resume passes. The registry must hold a
  `WorkflowDef` for every workflow *name* still in flight; a discovered workflow
  whose name is absent is surfaced as `unknownName` in the `ResumeSummary`, never
  silently dropped.
- **Awakeable repair.** Inspect with `keiro-ops wf awakeable show UUID`. A
  workflow parked on an awakeable that will never be signalled is repaired with
  `keiro-ops wf awakeable cancel UUID`; an operator-supplied completion uses
  `keiro-ops wf awakeable signal UUID --payload JSON`. These commands wrap
  `cancelAwakeable` and `signalAwakeable`, which transition the
  `keiro.keiro_awakeables` row (`awakeable_id`, `owner_workflow_id`, `status`, `payload`)
  to `cancelled` or `completed`; the next resume observes a cancellation and the
  awakeable `await` throws so the workflow author's compensation runs. Repair a
  parent stuck on a never-finishing child by driving or cancelling the child
  (`cancelChild`). The `keiro.workflow.awakeables.pending` gauge counts pending
  rows.
- **Journal snapshots.** For workflows with long journals, run them with
  `runWorkflowWith` and a `snapshotPolicy` (set via the generic-lens label,
  `opts & #snapshotPolicy .~ Every n`) so a resume hydrates from a snapshot plus
  the journal tail instead of replaying every step. The workflow snapshot uses
  `workflowStateCodec` with the fixed shape hash `keiro.workflow.stepmap.v1`
  (distinct from the `regFileShapeHash` used by aggregate snapshots — intentional,
  because step names are dynamic).

See the [Durable Workflows guide](../guides/durable-workflows.md) and the
[user reference](durable-workflows.md).

## Stored-data preflight

Keiro 0.28 parks, dead-letters or refuses some data that earlier releases
stored. Before migrating to 0.28, run the read-only preflight against the
database:

```bash
keiro-ops --database-url "$DATABASE_URL" preflight stored-data [--limit N]
```

It prints one row per category, with its full count, whether the category
blocks an upgrade, and its first sample. `--limit` (default 20, clamped to
1..500) caps the samples read per category, and `--json` lists every
sample read. It exits `3` when any
blocking category has a match and `0` otherwise. Over HTTP the same report is
`GET /preflight/stored-data`, with a `Keiro-Ops-Exit-Code: 3` header when it
blocks. `Keiro.StoredDataPreflight.runStoredDataPreflight` is the library form.

| Category | Blocking | What it finds | Resolve before upgrading |
| --- | --- | --- | --- |
| `parked-workflow-identity-active` | yes | running or suspended rows whose name or id is empty, contains `:`, or whose id ends in `#` and digits | finish or cancel them on 0.27, or cancel them on 0.28 with `wf cancel` |
| `parked-workflow-identity-terminal` | no | terminal rows of those shapes | nothing; collection removes them, except ids ending in `#<digits>`, which it never selects |
| `unconstructible-workflow-name-active` | yes | names of active rows that neither name validator accepts | finish them on 0.27; 0.28 counts them as `unknownName` |
| `sleep-timer-without-generation` | yes | pending sleep timers without `gen` | let them fire on 0.27; 0.28 dead-letters them |
| `child-result-without-envelope` | yes | raw child results an active parent will replay | finish the parent on 0.27; 0.28 raises `WorkflowStepDecodeError` |
| `unrecorded-awakeable` | yes | pending awakeables whose id no `awkid:` step of the owner records | signal them on 0.27; 0.28 allocates a new id and never sees the signal |
| `unmanaged-read-model-registration` | yes | read models migration 0022 adopted as `$legacy-read-model:<name>` | adopt them under the catalog with 0.27 |
| `shared-workflow-journal-stream-active` | yes | journal streams that two or more workflow identities name (`order-fulfillment`/`x` and `order`/`fulfillment-x` both write `wf:order-fulfillment-x`), where a member is running or suspended. Each member has replayed the others' steps. | cancel the active members on 0.27 with `wf cancel`, or accept that migration `0035` stops them |
| `shared-workflow-journal-stream-terminal` | no | such streams whose members are all terminal | nothing; collection keeps the stream until the last member is collected |

The report also lists two categories it cannot detect. A retired dispatch dedupe
id is a one-way UUID, and nothing stored says which rule produced it. A raw
child result that is itself an object with an `ok` key cannot be told apart from
an envelope.

The statements use only columns present at migration 0033, the last migration
of Keiro 0.27.0.0, so the command runs against a 0.27 or 0.28 schema. On a 0.27
schema it first prints schema-drift warnings, which is expected for a read.
Each statement is followed by a matching `count(*)`:

```sql
-- 1. Workflow identities 0.28 parks (active and terminal reported apart).
SELECT workflow_name, workflow_id FROM keiro.keiro_workflows
WHERE (workflow_name = '' OR workflow_id = ''
   OR strpos(workflow_name, ':') > 0 OR strpos(workflow_id, ':') > 0
   OR workflow_id ~ '#[0-9]+$')
  AND status IN ('running', 'suspended')          -- NOT IN for the terminal sample
ORDER BY workflow_name, workflow_id LIMIT $1;

-- 1b. Names of active instances; the Unicode-aware name rule runs in Haskell.
SELECT DISTINCT workflow_name FROM keiro.keiro_workflows
WHERE status IN ('running', 'suspended');

-- 2. Pending sleep timers without a generation.
SELECT process_manager_name, correlation_id, fire_at, status
FROM keiro.keiro_timers
WHERE status IN ('scheduled', 'firing')
  AND payload->>'kind' = 'keiro.workflow.sleep' AND NOT (payload ? 'gen')
ORDER BY fire_at, timer_id LIMIT $1;

-- 3. Child results without an envelope that an active parent will replay.
SELECT s.workflow_name, s.workflow_id, s.generation, s.step_name
FROM keiro.keiro_workflows w
JOIN keiro.keiro_workflow_steps s
  ON s.workflow_id = w.workflow_id AND s.workflow_name = w.workflow_name
 AND s.generation = w.generation
WHERE w.status IN ('running', 'suspended')
  AND s.step_name LIKE 'child:%:result'
  AND NOT (jsonb_typeof(s.result) = 'object'
           AND (s.result ? 'ok' OR s.result->'cancelled' = 'true'::jsonb
                OR jsonb_typeof(s.result->'failed') = 'string'))
ORDER BY s.workflow_name, s.workflow_id, s.step_name LIMIT $1;

-- 4. Pending awakeables whose id no awkid: step of the owner records.
SELECT a.awakeable_id, a.owner_workflow_name, a.owner_workflow_id
FROM keiro.keiro_awakeables a
WHERE a.status = 'pending'
  AND NOT EXISTS (
    SELECT 1 FROM keiro.keiro_workflow_steps s
    WHERE s.workflow_id = a.owner_workflow_id AND s.workflow_name = a.owner_workflow_name
      AND s.step_name LIKE 'awkid:%' AND s.result = to_jsonb(a.awakeable_id::text))
ORDER BY a.created_at, a.awakeable_id LIMIT $1;

-- 5. Read models migration 0022 adopted as unmanaged.
SELECT name, version, status FROM keiro.keiro_read_models
WHERE rebuild_group_id LIKE '$legacy-read-model:%' ORDER BY name LIMIT $1;

-- 6. Journal streams more than one workflow identity names (groups with an active
--    member and groups without one reported apart).
SELECT stream_key, members, active_members, identities FROM (
  SELECT workflow_name || '-' || workflow_id AS stream_key,
         count(*) AS members,
         count(*) FILTER (WHERE status IN ('running', 'suspended')) AS active_members,
         array_agg(workflow_name || ' / ' || workflow_id
                   ORDER BY workflow_name, workflow_id) AS identities
  FROM keiro.keiro_workflows
  GROUP BY 1 HAVING count(*) > 1) AS shared_groups
WHERE active_members > 0                          -- = 0 for the terminal sample
ORDER BY stream_key LIMIT $1;
```

Cost and locking: every statement is a plain `SELECT`. It takes only
`ACCESS SHARE` locks, so it never blocks a worker's writes, and only a schema
change blocks it. Run the preflight before starting the 0.28 migration, not
during it. Each statement and its count run in their own transaction, so no
snapshot is held across the report. Statement 1 and its count read every row of
`keiro_workflows`, terminal rows included; no index can serve a text-shape test,
so the cost grows with table size, not with the number of matches. Statement 3
reads every current-generation step row of every active workflow. Statement 4
runs one step-index probe per pending awakeable. Statement 6 and its count each
read every row of `keiro_workflows` once and aggregate them by stream key. None of this runs on a worker
path. On a very large instance table, choose a quiet moment or run against a
replica.

After the upgrade, a parked row shows its reason in `keiro-ops wf show <name>
<id>`. `keiro-ops wf cancel <name> <id>` (preview, then `--force`) sets it
`cancelled`, records its cancellation in the step index, cancels its pending
sleep timers and awakeables, and wakes a waiting parent with the cancelled
sentinel, all without writing its journal stream. `wf resurrect` refuses a
parked identity with `parked_workflow_identity`. `wf journal` refuses only an
id ending in `#<digits>`, whose stream may belong to another workflow.

Migration `0035` marks every member of a shared stream (`stream_share` 1 for
the member with the smallest `(workflow_name, workflow_id)`, 2 for the others)
and suspends the active ones with `last_error` `parked: shares journal stream
wf:<key> with another workflow identity`. A marked row is never discovered, claimed or resurrected: `wf show`
reports the reason from the column, `wf resurrect` answers
`shared_journal_stream`, and `wf cancel` ends it. Collection deletes a
duplicate's rows without its stream and collects the representative, with the
stream, only after the last duplicate. A start of a new identity whose stream
another identity holds is refused with `WorkflowStreamShared` and writes
nothing; choose a different id. See
[Durable Workflows](durable-workflows.md#stored-identities-written-by-earlier-releases)
and [ADR-70](../adr/0070-stored-data-in-a-retired-format-is-counted-parked-and-reported.md).

## Observability

At minimum, track:

- command success/failure by `CommandError`;
- retry exhaustion;
- hydration latency and stream length;
- durable subscription checkpoints and their explicitly named global position distance;
- async projection duplicate counts;
- read-model wait timeouts;
- process-manager duplicate handling;
- due timer backlog and stuck `Firing` timers;
- outbox backlog, attempt counts, and dead-lettered rows;
- inbox duplicate counts and retained-row growth;
- PostgreSQL connection pool saturation.

Keiro emits OpenTelemetry **spans** through `Keiro.Telemetry`: an `Internal` span around
`runCommand` (opt-in via `RunCommandOptions.tracer`), a `Producer` span around outbox
publishing, and `Consumer` spans correlated via W3C creation contexts.

Process managers, routers and reactions reuse `RunCommandOptions.tracer` to open
`process <worker name>` spans around dispatch and acknowledgement. Their adapter chooses
parent-and-link or link-only correlation; Kiroku subscriptions default to linked roots.
Dispatched command spans are children of the processing span. Missing or malformed context
omits the link and retains the ambient-parent fallback. Settled retry/dead-letter/halt
outcomes record low-cardinality error classifiers; duplicate and handled-skip acknowledgements
remain non-error. The inbox executes inside the transport's span and opens none itself.
Applications consuming Kafka without Shibuya can use `withConsumerSpan` for fixed
parent-and-link behavior.

Command spans use `command <category>` names, such as `command order`; the complete stream
name remains in `keiro.stream.name`. With `RunCommandOptions.tracer` configured, events carry
that command span's `traceparent` and optional `tracestate` in their metadata. Capture happens
once before retries, and an explicit caller `traceparent` wins. With no configured tracer,
metadata stays unchanged even when an application span is active.

Timers persist creation context outside their opaque payload. Set
`TimerWorkerOptions.tracer` to open linked root spans named `timer fire <manager>`;
`fire` and mark-fired execute inside them. Process-manager and reaction schedulers capture
only when their command tracer is configured; supplied `TimerRequest.traceContext` wins.
Application scheduling can use `captureTimerTraceContext` before building its transaction.
Re-arming a scheduled timer without a context keeps the stored creation context, and a
supplied context replaces it together with its `tracestate`. After an untraced re-arm the
fire span therefore links to the last scheduler that supplied a context, which may not be
the one that set the current fire time and payload.
Null legacy rows fire normally, with an unlinked span when tracing is enabled.

`WorkflowRunOptions.tracer` stamps journal appends and opens root workflow spans.
For wake sources, use `signalAwakeableTraced`, `childCompletionHookTraced`, or the
`runWorkflowTimerWorkerWith` / `drainWorkflowSleepTimersWith` variants carrying a timer
tracer. Existing entry points remain untraced. A resume links to the generation's first
persisted event (`origin`) and the exact awaited step (`wake`), even before a snapshot.
Equal contexts produce one `wake` link. Missing or invalid evidence omits a link. These
links arrive after span creation and cannot influence head sampling.

Apply migration `0033` before deploying timer/workflow tracing. Its columns are nullable;
old named-column inserts continue to work. The `trace_awaited_step` hint is attribution only,
written under the existing step lock even when a wake won the race. Same-generation wakes
preserve it; untraced suspension, rotation and terminal transitions clear it. After an old-code
rollback, stop workflow workers and clear hints before re-enabling traced resumes:

```sql
UPDATE keiro.keiro_workflows SET trace_awaited_step = NULL;
```

This does not change readiness or journal replay. See [ADR-59](../adr/0059-durable-trace-correlation-preserves-replay-and-exact-wake-identity.md).

The worked example can export a complete delayed chain to your OTLP backend from a
migrated disposable database:

```bash
OTEL_SERVICE_NAME=jitsurei-tracing \
OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf \
OTEL_EXPORTER_OTLP_TRACES_ENDPOINT=http://localhost:10428/insert/opentelemetry \
PG_CONNECTION_STRING='host=/path/to/postgresql/socket dbname=trace_demo' \
nix develop -c env -u OTEL_EXPORTER_OTLP_HEADERS -u OTEL_EXPORTER_OTLP_TRACES_HEADERS \
  cabal run jitsurei-demo -- tracing
```

The command clears inherited exporter headers for the local backend; supply your backend's headers when it requires authentication or tenancy. The endpoint shown is [VictoriaTraces' OTLP/HTTP endpoint](https://docs.victoriametrics.com/victoriatraces/data-ingestion/opentelemetry/);
the current Haskell SDK appends `/v1/traces` to the configured prefix.
Use your collector's prefix for other backends. Find `jitsurei request`, then follow
creation links through fulfillment processing, its dispatched packing command, `send
jitsurei.traces`, timer firing and workflow resume. The example's outbox transport is a
local success stub; spans are exported by the real SDK. Its producer name/cutoff is
for this new demonstration producer, not an adoption recipe for an existing deployment.

Keiro also emits OpenTelemetry **metrics** through `Keiro.Telemetry`. Metrics are opt-in
and no-op by default: build the instrument set once from an SDK `Meter`
(`Keiro.Telemetry.newKeiroMetrics`) and thread the resulting `KeiroMetrics` handle into the
workers; with no meter configured (`Nothing`) the instruments do nothing. The instrument
names below are the canonical `keiro.*` names; they are defined and reconciled in
[`opentelemetry-semconv-audit.md`](../research/opentelemetry-semconv-audit.md).

Outcome-aware commands expose only the bounded decision class. Successful
spans carry `keiro.command.decision = accepted | rejected | no_op`, and the
`keiro.command.decisions` counter uses that same attribute. Never copy an
application rejection/no-op payload into metric labels, `error.type`, span
status descriptions, structured logs, or dispatch dead-letter reasons. Those
values can be sensitive and high-cardinality. Typed rejection and no-op are
successful span outcomes, not errors.

### Metric catalogue

This is the complete set of instruments `newKeiroMetrics` builds. Every one is a
no-op until the corresponding worker or runner is given the handle.

Outbox publisher (`Keiro.Outbox`):

- `keiro.outbox.backlog` — Gauge, `{event}` — claimable rows waiting in `keiro.keiro_outbox`,
  recorded each poll pass. Alert when it grows without draining.
- `keiro.outbox.published` — Counter, `{event}` — successfully published rows. Watch for
  the rate dropping to zero while backlog rises.
- `keiro.outbox.identity.conflict` — Counter, `{event}` — producer attempts whose
  deterministic identity conflicts with retained content. Call
  `recordProducerEnqueueOutcome` once after the transaction runner returns,
  including a deliberate checkpoint rollback. No payload or identity labels.
- `keiro.outbox.rejected` — Counter, `{event}` — rows intentionally and permanently
  refused by the publisher. It has no code or detail labels; inspect the retained row
  for bounded audit context. Alert according to application policy.
- `keiro.outbox.retried` — Counter, `{event}` — publish attempts that failed and will be
  retried. A sustained rise signals a failing destination.
- `keiro.outbox.deadlettered` — Counter, `{event}` — rows that exhausted their attempts.
  Any increase should page.
- `keiro.outbox.reclaimed` — Counter, `{event}` — rows reclaimed from a crashed or
  stalled publisher by `outboxMaintenancePass`. A sustained rate means workers are
  dying mid-publish.

Inbox (`Keiro.Inbox`):

- `keiro.inbox.processed` — Counter, `{message}` — messages handled to completion.
- `keiro.inbox.duplicates` — Counter, `{message}` — duplicate deliveries short-circuited by
  `(source, dedupe_key)`. A high ratio is expected under at-least-once delivery; a sudden
  spike can indicate an upstream redelivery storm.
- `keiro.inbox.failed` — Counter, `{message}` — handler failures (retried or dead). Alert
  on a rising rate.
- `keiro.inbox.poisoned` — Counter, `{message}` — messages dead-lettered after exhausting
  handler attempts. Any increase should page.
- `keiro.inbox.backlog` — Gauge, `{message}` — unprocessed/retained inbox rows, recorded
  each poll pass. Alert on unbounded growth (also a GC-cadence signal).

Timer worker (`Keiro.Timer`):

- `keiro.timer.backlog` — Gauge, `{timer}` — due `Scheduled` timers not yet claimed,
  recorded each poll pass. Alert when due timers are not being drained.
- `keiro.timer.fire.lag` — Histogram, `ms` — delay in milliseconds between a timer's
  scheduled time and when it actually fired. Alert on a high p99.
- `keiro.timer.attempts` — Histogram, `{attempt}` — number of attempts a timer took to
  fire; a rising distribution indicates repeated re-claims of stuck rows.
- `keiro.timer.stuck` — Gauge, `{timer}` — rows parked in `Firing` past the threshold (the
  recovery runbook's target), recorded each poll pass. Any non-zero value should be
  investigated. (The terminal `Dead` state is distinct and not counted here.)
- `keiro.timer.requeued` — Counter, `{timer}` — timers returned from `Firing` to
  `Scheduled` after a stale claim. A rising rate means `requeueStuckAfter` is shorter than
  real handler runtimes, or workers are crashing mid-fire.
- `keiro.timer.fire.errors` — Counter, `{error}` — fire actions that threw. The row keeps
  the exception in `last_error` and is requeued; any increase means a handler is failing.

Async projection path (`Keiro.Projection` / `Keiro.ReadModel`):

- `keiro.projection.global_position_distance` — Gauge, `{position}` — the
  non-negative global cursor distance between the captured store position and
  the subscription's slowest durable member checkpoint, recorded each drain
  pass. Investigate a steadily growing distance, but do not interpret it as a
  count of relevant events.
- `keiro.projection.wait.timeouts` — Counter, `{timeout}` — position-wait calls that timed
  out before the projection caught up. A rising rate means read-after-write waits are not
  being satisfied in time.

Command runners (`Keiro.Command`, opt in via `RunCommandOptions.metrics`):

- `keiro.command.decisions` — Counter, `{decision}` — successfully selected
  domain decisions partitioned by exactly `accepted`, `rejected`, or `no_op`.
  Alerting may use those three classes; it must not derive labels from
  application payloads.
- `keiro.command.conflicts` — Counter, `{conflict}` — optimistic-concurrency conflicts
  observed.
- `keiro.command.retries` — Counter, `{retry}` — retry attempts started after a conflict.
  Compare against conflicts to spot retry storms on hot streams.
- `keiro.command.duplicates` — Counter, `{event}` — appends rejected as duplicate
  deterministic event ids.

Snapshots (`Keiro.Snapshot`, recorded on the command path):

- `keiro.snapshot.read.hits` — Counter, `{read}` — lookups that yielded a usable seed.
- `keiro.snapshot.read.misses` — Counter, `{read}` — lookups that fell back to full replay.
- `keiro.snapshot.decode.failures` — Counter, `{failure}` — matching rows whose bytes
  failed to decode.
- `keiro.snapshot.encode.failures` — Counter, `{failure}` — post-commit encodes that failed
  and were swallowed.
- `keiro.snapshot.write.failures` — Counter, `{failure}` — post-commit writes that failed
  and were swallowed.
- `keiro.snapshot.apply.divergence` — Counter, `{failure}` — just-appended batches that
  failed to replay from the pre-command state. Any increase should page: the stream is
  poisoned and its next hydration will fail.
- `keiro.snapshot.seed.divergence` — Counter, `{failure}` — sampled seeds whose encoded
  state disagreed with a full replay. Any non-zero value should page (see
  [Snapshots](snapshots.md)).
- `keiro.snapshot.seed.skipped` — Counter, `{verification}` — sampled seed
  verifications skipped because the process-wide in-flight limit was full.
- `keiro.snapshot.seed.verification.failed` — Counter, `{failure}` — sampled
  verification tasks that raised an unexpected exception; the JSON error log
  provides the reason.

Process-manager and router dispatch (`WorkerOptions.metrics`):

- `keiro.dispatch.failed` — Counter, `{command}` — dispatched commands that failed.
- `keiro.dispatch.duplicates` — Counter, `{command}` — dispatches skipped as duplicate
  deterministic event ids (normal under redelivery).
- `keiro.dispatch.poison` — Counter, `{message}` — worker messages classified as poison.
- `keiro.dispatch.deadlettered` — Counter, `{command}` — rejected dispatches handled by the
  dead-letter or skip policy.
- `keiro.subscription.deadlettered` — Counter, `{event}` — Kiroku source events
  dead-lettered by explicit disposition or retry exhaustion (recorded through
  `Keiro.Telemetry.kirokuEventBridge`).

Durable workflows (`WorkflowRunOptions.metrics` / `WorkflowResumeOptions`):

- `keiro.workflow.steps.executed` — Counter, `{step}` — steps that ran their action.
- `keiro.workflow.steps.replayed` — Counter, `{step}` — steps short-circuited to a recorded
  result.
- `keiro.workflow.active` — Gauge, `{workflow}` — runs in progress in this process.
- `keiro.workflow.journal.length` — Histogram, `{event}` — journal length at completion; a
  climbing distribution is the signal to enable snapshots or `continueAsNew`.
- `keiro.workflow.resumed` — Counter, `{workflow}` — re-invocations by the resume worker.
- `keiro.workflow.failed` — Counter, `{workflow}` — instances marked terminally failed.
  Any increase should page; recovery needs `resurrectFailedWorkflow`.
- `keiro.workflow.resume.errors` — Counter, `{error}` — transient store errors in the
  resume worker (these do not consume workflow attempts).
- `keiro.workflow.lease.skipped` — Counter, `{workflow}` — instances skipped because
  another worker holds the lease. A high rate against a small pool suggests `leaseTtl` is
  sized too long.
- `keiro.workflow.awakeables.pending` — Gauge, `{awakeable}` — awakeables awaiting a
  signal, recorded each resume pass.
- `keiro.workflow.parked` — Counter, `{workflow}` — park transitions of stored workflow
  identities whose derived identities are ambiguous (see Stored-data preflight). During
  a rolling upgrade a 0.27 worker can unpark a row and a 0.28 worker parks it again, so
  this counts transitions, not distinct workflows.

These names are owned by the metrics foundation plan
(`docs/plans/33-add-an-opentelemetry-metrics-surface-to-keiro-telemetry.md`) and recorded
by the outbox/inbox plan (`docs/plans/35-instrument-the-outbox-and-inbox-workers-with-metrics.md`)
and the timer/projection plan
(`docs/plans/36-instrument-the-timer-and-projection-workers-with-metrics.md`). If a shipped
instrument name, kind, or unit differs from the list above, update this catalogue and
[`opentelemetry-semconv-audit.md`](../research/opentelemetry-semconv-audit.md) together.

## Production Checklist

Before production:

- Confirm PostgreSQL 18+.
- Confirm `keiro-migrate` runs in staging before application startup.
- Run the Keiro test suite in CI.
- Add codec tests for every event type and old version.
- Use deterministic ids for externally retried writes.
- Make every async projection idempotent.
- Make outbox-delivery and inbox handlers idempotent.
- Decide read-model rebuild and rollback procedures.
- Run the timer stuck-row recovery job (`findStuckTimers` → `requeueStuckTimer` / `cancelTimer` / `deadLetterTimer`); see Timers.
- Decide outbox dead-letter handling and inbox retention/GC cadence.
- Load test command paths that touch long streams.
- Document which APIs are considered stable for your application.


The same application hooks mount the optional HTTP transport; see
[Serve Keiro Ops Over HTTP](../guides/serve-keiro-ops-over-http.md). Mutations
are disabled by default. DLQ `read` is a mutation: PGMQ hides each returned
message for 30 seconds and increments its read count. It now previews unless
`--force` is supplied; HTTP uses POST and explicit confirmation for it.


For bounded workflow browsing use `wf inspect list/header/journal/steps/children/awakeables`
with `--limit` and `--after`. The [workflow inspection reference](durable-workflows.md#inspecting-instances)
documents status classes and owner/generation-bound cursors. `wf list` and
`wf show` instances also include `status_class`; legacy whole reads remain
compatibility operations.

## Inspecting aggregates

The application supplies `AppHooks.aggregates = Just catalog`, with descriptors
from `Keiro.Inspection.Aggregate`. Jitsurei mounts its order and incident catalog.
The standalone database-only executable omits this domain because it cannot
supply application code or a display encoder.

```bash
jitsurei-demo ops aggregate types --json
jitsurei-demo ops aggregate list --name order --limit 50 --json
jitsurei-demo ops aggregate show --name order --id ORDER_ID --json
jitsurei-demo ops aggregate snapshot --name order --id ORDER_ID --json
```

To see the order after placement and before payment, use the ID printed by
`just jitsurei-snapshots` with the [demo host](../guides/serve-keiro-ops-over-http.md#inspect-an-order-before-payment)
and point the CLI at the same database.

```bash
jitsurei-demo ops aggregate show --name order --id "$ID" --at-version 1 --json
curl -fsS "http://127.0.0.1:9092/aggregate/show?name=order&id=$ID&at_version=1"
```

Both return `placed` at version 1. Omit the bound to see `paid` at 2.
A historical read uses today's application code and may replay from the
beginning if the retained snapshot is newer. CLI errors and HTTP 400
responses distinguish four cases.

| Code | What to check |
| --- | --- |
| `invalid_aggregate_version` | Stream versions start at 1. |
| `aggregate_version_above_head` | Check the observed head in the message. |
| `aggregate_version_in_flight` | The command emitted several events. Choose a boundary after the complete output. |
| `aggregate_prefix_hidden` | Truncation hid required events and no eligible snapshot covers them. |

`list` reads one bounded metadata page without hydration. An empty `items` array
can carry `next_cursor` when application membership rejects that raw page;
continue until the cursor is absent. Limits are 1..500 and cursors belong to one
inspector/category. `show` runs the same snapshot-assisted replay as the command
path, with inspection verification and telemetry disabled. It reports the exact
folded `state_version`. `snapshot` reads advisory health without replaying events.
Missing aggregate ids fail explicitly; deleted streams expose metadata with null
state and hydration. Raw history is browsed through Kiroku's surface.

These are observational reads: the folded state, history head and snapshot can
observe concurrent writes at different times. Snapshot age uses the returned
database `observed_at` clock. See the [API reference](api-reference.md#keiroinspectionaggregate)
for the library contract.

## Service topology

An application built with keiro-dsl can mount its committed
[service topology](keiro-dsl-service-topology.md) with
`AppHooks.serviceTopology = Just document`, using `loadServiceTopology` at startup or
`decodeServiceTopology` on embedded bytes. Mounting fails for schema ids other than
`keiro-dsl/service-topology/1` and `/2` and for node kinds or edge relations unknown
to the declared id. An application CLI built with `Keiro.Ops.mainWithHooks` then has
two reads:

```bash
<app-ops> --json topology summary
<app-ops> --json topology show
```

`summary` prints the snake_case header: schema id, service, generator version,
member paths and digests, node and edge counts, and the document's size and
`sha256:` digest. `show` prints the document. The CLI re-encodes the decoded value,
so its key order and whitespace can differ from the file, while the HTTP route
returns the committed bytes. The shipped `keiro-ops` binary uses `emptyAppHooks`
and has no `topology` group. HTTP hosts can also mount a file with
`--topology FILE`; see
[Serve Keiro Ops Over HTTP](../guides/serve-keiro-ops-over-http.md#service-topology).
The host serves the committed document and never checks it against the running
binary. `keiro-dsl topology --check` keeps it fresh in the service's gate.

## Manager, pending-timer and shard inspection

Applications mount `AppHooks.processManagers` for manager reads. Database-only
timer and shard reads are available in the standalone tree too. These commands
are read-only and require no `--force`:

```bash
jitsurei-demo ops pm types --json
jitsurei-demo ops pm show --name jitsurei-fulfillment --correlation order-100 --timer-limit 20 --json
jitsurei-demo ops pm list --name jitsurei-fulfillment --limit 50 --json
keiro-ops timer pending list --manager jitsurei-fulfillment --correlation order-100 --limit 100 --json
keiro-ops shard list --json
keiro-ops shard status --subscription orders-shard --json
```

The HTTP application derives `GET /pm/types`, `GET /pm/show`, `GET /pm/list`,
`GET /timer/pending/list`, `GET /shard/list` and `GET /shard/status` from the same
command grammar and handlers. Use underscore query keys such as `timer_limit`.
Manager routes are present only when the application mounts the catalog.
`pm types` is pure catalog discovery: it reads no store state and reports only
mounted manager descriptors, not instances discovered from history.

Pending timer pages have this shape (the final page omits `next_cursor`):

```json
{"observed_at":"2026-10-21T00:00:00Z","manager":"jitsurei-fulfillment","correlation_id":"order-100","items":[]}
```

`pm show` reports folded `state_version` separately from
`observed_head_version`, nullable state for deleted journals, hydration source,
last persisted reaction, candidate live input shapes and a bounded pending-timer
page. Intended dispatch provenance is explicitly enabled by the host, bounded,
and unavailable for older history and modern reaction identities. Its witnesses
say `event_present` or `not_observed`; missing evidence is not a failure result.

`pm list` examines one raw stream page, so an empty `items` array can have a
continuation. Timer cursors bind manager/correlation filters. Echo cursors on the
same read and restart pagination when changing filters; pages observe current
rows rather than a frozen result set. Limits are 1..500. Timer reads can scan the
pending ledger despite a small page size and remain subject to inspection
budgets and deadlines.

Shard lists include per-subscription shard-count groups, total/live/expired/
unowned buckets and distinct live owners. Shard status preserves `ownership`
and `shard_counts`, adding database `observed_at`, each row's `heartbeat_at` and
`updated_at`, and `lease_age_seconds` (null for unowned rows). Lease expiry uses
the same strict comparison as the worker; observation does not grant ownership.

### Category consumers

Application hosts with a projection catalog or explicit durable-input metadata expose:

```bash
jitsurei-demo ops projection consumers --category order --limit 100 --json
curl -fsS 'http://127.0.0.1:9092/projection/consumers?category=order&limit=100'
```

Jitsurei returns the `projection_group` named `jitsurei-order-reporting`, with an
async binding for `jitsurei-order-audit-subscription` and an inline binding without a
subscription. `--category creditLimit` returns `items: []`. The declaration is visible
before events, checkpoints, or group registration exist. Standalone database-only
executables have no compiled metadata hooks and do not mount this command.

The envelope uses `schema: "keiro/category-consumers/v1"`, the exact `category`,
`scope: "mounted_configuration"`, `coverage`, `items`, and optional `next_cursor`.
Coverage flags `projection_catalog` and `durable_subscribers` distinguish a described
source (including an explicitly empty registry) from an unavailable source. Jitsurei
reports `true` and `false` respectively: its fulfillment demo uses an in-memory adapter,
so there is no durable input subscription to declare. Empty items mean no match within
the declared coverage, not proof that the entire application has no consumers.

Items are ordered by `(kind, name)`, with kinds `durable_subscriber`, `process_manager`,
and `projection_group`. Groups appear once, with only the matching projection/handler
bindings. Each binding identifies delivery (`inline` or `subscription`), nullable
projection, handler and subscription identities, and the actual `source`. Sources are
`{"kind":"category","category":"order"}`, `{"kind":"all"}`, or
`{"kind":"namespace","namespace":"pm"}`. Exact matches are case sensitive; `all`
matches every category; namespace `pm` matches `pm` and `pm:orders`, but not `pmm`.
No wildcard or case normalization is performed. Empty categories and surrounding
whitespace are invalid. A source match describes input selection; it does not inspect
opaque decoders or prove handler relevance, worker liveness, or progress.

Join an item's `group_id` to `projection status` to inspect lifecycle and availability.
Use a binding's `subscription_name` with `projection position --subscription` for global
position distance. Those are separate observations: `feeding_subscriptions` on status
items is the registered cursor authority, while discovery reports compiled declarations.
An unregistered group can have a consumer declaration and no status row.

Page size defaults to 100 and accepts 1..500. Echo `next_cursor` as `--after` or `after`;
it binds the exact category and mounted inventory. Restart at the first page after
changing either. Limits bound items, not a group's nested bindings; an oversized item
returns HTTP 413 `inspection_result_too_large`, without truncating bindings. The lookup
uses no handler SQL. Every HTTP request still occupies an admission slot, verifies the
schema, and obeys the normal deadline and response-byte cap. A screen querying many
categories sends one request per category. The focused store-free measurement retained
with plan 324 produced a 222,221-byte maximum page from a 1,000-consumer registry
with two bindings per consumer; it does not establish a writer-latency or polling-rate
guarantee. Larger responses remain permitted up to the host byte cap.

Hosts can supply process-manager and other durable inputs through
`Keiro.Inspection.Consumers`. For example, derive the description from the same
configuration values passed to the worker builder:

```haskell
import Keiro.Inspection.Consumers

-- These arguments come from the application's worker configuration.
describeFulfillmentInput consumerName subscriptionName inputCategory =
  durableConsumerRegistry
    [ DurableConsumerDescription ProcessManagerConsumer consumerName
        subscriptionName (ExactCategory inputCategory)
    ]
-- After validation, mount: emptyAppHooks { durableConsumers = Just registry }.
```

Reuse the actual input category and subscription name; a manager's journal category and
`pm types` describe its own persisted history and cannot supply its input scope. Multiple
subscriptions per consumer and consumers sharing a subscription are supported. Conflicting
scopes for one subscription and invalid identities are rejected, and duplicates coalesce.
Use `Nothing` for unavailable input metadata, `Just` an empty validated registry for an
explicitly empty set. Omit opaque/custom scopes and document that coverage limitation;
never approximate them from journal names. Metadata adds no worker registration or execution.

### Projection status pages

Each item also carries `feeding_subscriptions`: the sorted durable subscription names
from Keiro's registered cursor authority. For `checkpoint` groups, these subscriptions
feed the asynchronous projections; use each name with `projection position --subscription`.
For inline-only `append` groups the array is empty. For `unmanaged` groups it is also empty
because authority is unknown; keep a manual subscription chooser for those groups.
This metadata travels beside the frozen SQL row and is not a column of
`keiro_read.projection_group_status_v1`. For example, these fields identify jitsurei's
reporting group (the other existing status fields are omitted here):

```json
{"group_id":"jitsurei-order-reporting","serving_position_basis":"checkpoint","feeding_subscriptions":["jitsurei-order-audit-subscription"]}
```

```bash
keiro-ops projection status --limit 100 --json
```

`GET /projection/status?limit=100` uses the same handler and returns
`observed_at`, `items`, `visible_store_head`, and optional `next_cursor`.
Continuations belong to the frozen v1 status contract; limits are 1..500.
The read selects group keys before interpreting their status, preserving the
existing relation and compatibility API without adding writer indexes. A
selected group's models/checkpoints and response bytes still affect read cost.
The visible head is a separate observation, and position differences mean
global position distance rather than event lag or backlog.

The standalone HTTP server also mounts `/ws` for bounded workflow, timer and
projection-group feeds. Configure explicit origins and use the same dedicated
inspection store. Feeds watch first pages and recover through the paired poll
routes; NOTIFY remains a best-effort hint. See
[Stream Keiro Inspection Views](../guides/stream-keiro-inspection-views.md) for
frames, queue limits, timer cadence and shutdown.
