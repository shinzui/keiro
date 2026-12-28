---
type: Runbook
title: Database Migrations
description: Install, upgrade, and verify Keiro framework database migrations.
timestamp: 2026-12-28T05:19:42Z
docId: DOC-14
tags: [keiro, migrations, database, operations]
generated:
  by: human:nadeem
  at: 2026-10-14T03:37:57Z
---

# Database Migrations

For commands run from this repository, enter `nix develop` first. It supplies
the project compiler, PostgreSQL, and Z3 used by the tests.

Keiro uses two framework-owned PostgreSQL schemas:

- Kiroku owns the event store in `kiroku`.
- Keiro owns snapshots, read-model metadata, timers, inbox/outbox state,
  workflow state, projection deduplication, and dispatch dead letters in
  `keiro`.

Every framework object is schema-qualified. Application projections and read
models belong to the application and should live in a separately owned schema;
see [Migration Ownership](migration-ownership.md).

## Native migration plan

The supported path is the `keiro-migrate` executable from `keiro-migrations`.
It uses `pg-migrate` and embeds two immutable components into the binary:

1. Kiroku's `kiroku` component;
2. Keiro's `keiro` component, which declares a dependency on `kiroku`.

`frameworkMigrationPlan` validates that concrete dependency order before a
database connection is opened. The checked-in
`keiro-migrations/migrations/manifest` is the authoritative order of Keiro SQL
files. Runtime code contains no second copy of the framework DDL.

The old timestamped Codd files, expected-schema snapshot, and lock manifest are
retained as historical cutover evidence.

## Reviewed workflow cancellation and collection

Migration `0036` brings the composed plan to 53 migrations (17 Kiroku and
36 Keiro). It gives every existing and newly inserted workflow a fresh
`incarnation` UUID, adds collection state and creates
`keiro.keiro_workflow_cancellation_receipts`. Runtime roles using reviewed
cancellation need SELECT and INSERT on that table. Receipts have no cascading
foreign key and survive collection. Retain them for as long as callers can retry.

Back up the database and rehearse on a restored copy. Drain writers and
collectors and resolve partial deletions from earlier versions first. Budget an
exclusive lock, downtime and enough disk space for the table rewrite and
index rebuilds. The volatile UUID default runs once per existing row.
The five-second local lock timeout bounds lock acquisition. A timeout rolls
back the migration. Clear contention and retry the same migration unchanged.

Apply the full migration plan and verify both the ledger and the live
PostgreSQL schema before starting the new binaries. The
[application transaction guard](durable-workflows.md#guarding-application-writes)
uses these same columns. Keep it disabled until every writer understands
the reservation and every collector uses exclusive ownership. Drain any
one-shot jobs and older collectors that set only the boolean marker. Never
reseed existing UUIDs. Repeat previews that lack an incarnation.

Upgrade every collector, revival path, child link writer and resume worker
before enabling
[reviewed cancellation](durable-workflows.md#cancelling-a-reviewed-execution).
Old collectors can delete streams without marking the row. To roll back,
disable new requests, preserve the schema and recover outstanding requests
with a compatible binary. Check live schema verification before downgrading.

Collection commits `gc_started` and a unique `gc_owner` before deleting any
snapshot or stream. A confirmed cleanup failure releases the owner so a
later pass can retry. Never clear `gc_started`. If a collector dies or a
database call has an uncertain outcome, the owner claim can remain. Drain all
collectors, verify that no deletion is still executing on any connection,
and inspect the exact name, ID, incarnation and claim. Only then may the
database administrator clear **only** `gc_owner` on that reserved row, matching
all four values and checking one row changed. Restart collection to finish.
Never expire claims on a timer. A delayed collector could delete a replacement
stream with the same name.

For an abandoned claim, establish that the original worker cannot resume.
If uncertain, leave the claim in place. Once drained, bind the observed
name, ID, incarnation and owner in that order in a maintenance transaction.

```sql
UPDATE keiro.keiro_workflows SET gc_owner = NULL
WHERE workflow_name = $1 AND workflow_id = $2
  AND incarnation = $3 AND gc_started AND gc_owner = $4;
```

Commit only for exactly one affected row. A zero count means state changed.
Roll back and investigate. Repair the cause before restarting collectors.
A shortfall between scanned and deleted counts can also reflect a lost
claim or changed eligibility. Check outstanding claims before assuming a
later pass will finish cleanup.


## Outbox enqueue order in 0.28.0.0

Migration `0034` adds the outbox enqueue sequence. The composed
plan has 51 migrations (17 Kiroku and 34 Keiro).

Migration `0034` takes an exclusive lock on `keiro.keiro_outbox` with its first
statement. It holds the lock while it rewrites every retained row and rebuilds three
indexes. Meanwhile every transaction that enqueues an outbox row waits: command handlers,
and process managers and routers that publish. Publishers, the maintenance pass and
`outbox` inspection reads wait too. Before applying it:

- stop publishers and let in-flight sends finish;
- either stop the services that enqueue, or accept that their commands stall and may
  time out;
- run `keiro-ops outbox gc-sent --force` to shrink the table.

The migration waits at most five seconds for the lock. If it cannot get the lock it
fails with PostgreSQL error `55P03` and changes nothing; find the open transaction and
run it again. Start 0.28.0.0 publishers afterwards, never a mix of versions: mixed
publishers disagree on the head of an ordered group.

## Durable tracing migration

Migration `0033` adds nullable timer `traceparent` and `tracestate` columns and a nullable
workflow `trace_awaited_step` attribution hint. It does not rewrite timer payloads, change
workflow readiness, or alter journal replay. Apply it before enabling the new timer/workflow
tracing APIs. Old inserts and reads name their columns and remain compatible; existing rows
start with null trace fields.

Before resuming tracing after an old-code rollback, stop workflow workers and clear trace hints
as described in [Operations](operations.md). The hint is advisory and older binaries cannot
maintain its lifecycle. Never edit an already-applied migration.

## Upgrading to 0.22.0.0

The framework plan contains **48 migrations**: 16 from
[kiroku-store-migrations](mori://shinzui/kiroku/packages/kiroku-store-migrations)
and 32 from Keiro. PGMQ is a separately composed component and is not included
in that count. Inspect the embedded plan rather than using the count as a
substitute for ledger verification.

For an existing deployment:

1. Stop affected subscription workers before applying Kiroku migration 0016.
2. Apply the complete framework plan with the 0.22.0.0 migrator, then verify its
   ledger and live schema.
3. Restart with the Kiroku Store 0.12 cohort before creating namespace bindings.
   Older binaries must not manage those bindings.
4. If the service uses PGMQ, apply its released migration 0007 through the
   application's composed plan before queue traffic. Partitioned queues no
   longer emit insert notifications; retain polling.

An upgrade from an older cohort can also include Kiroku 0012's backfill/write
cutover, 0013/0014's subscription topology/binding changes, and 0015's
transactional name-index build. Review every intervening release rather than
applying only the latest namespace instruction. The
[upgrade blueprint](../../blueprints/keiro-upgrade/README.md) and
[Deploy Ordering](deploy-ordering.md#framework-cohort-upgrades) describe these
boundaries. Rehearse data-bearing upgrades on a restored clone.

## Inspect and apply

Set the standard connection string and run the read-only inspection commands
before applying:

```bash
export DATABASE_URL='host=/tmp port=5432 dbname=service user=service_owner'

cabal run keiro-migrate -- plan
cabal run keiro-migrate -- status
cabal run keiro-migrate -- verify
cabal run keiro-migrate -- verify-schema
cabal run keiro-migrate -- up
cabal run keiro-migrate -- verify
cabal run keiro-migrate -- verify-schema
```

- `plan` prints the embedded component and migration order without changing the
  database.
- `status` compares declared migrations with the durable `pgmigrate` ledger.
- `verify` is the strict plan-versus-ledger gate. It rejects pending, changed,
  reordered, repaired, or unknown migration history.
- `verify-schema` compares live tables, columns, constraints, indexes, and ordered
  view column signatures in `keiro` and `keiro_read` with the embedded PostgreSQL
  18 expected snapshot. Binding views recorded in
  `keiro.keiro_managed_read_objects` with `managed_by = 'keiro'` are allowed
  runtime additions when the verifier has table `SELECT` and schema `USAGE`.
  Consumer-managed and unregistered additions remain drift, as do missing or
  changed migration-owned objects. A missing or unreadable registry preserves
  the previous comparison. Run this after restores and cutovers, and alongside
  `verify` in deployment, so a clean ledger cannot conceal live object drift.
- `up` acquires the shared advisory lock and applies the complete pending plan
  in dependency order. Do not select a subset during deployment.

Database-backed commands accept `--database-url`; otherwise `keiro-migrate`
reads `DATABASE_URL`. The pg-migrate commands accept `--json` for
machine-readable output; `verify-schema` currently emits text. The `up` and
`repair` commands also accept `--no-wait`, `--lock-timeout`, and
`--statement-timeout`; use them only as explicit deployment-policy choices. The
defaults preserve serialized migration execution.

`pg-migrate` commits transactional SQL and its ledger row atomically.
Nontransactional migrations use durable running/applied/failed states. If one
has an ambiguous outcome, inspect the database and use the explicit `repair`
command with `--confirm` and an audit reason; never edit ledger rows directly.

## Application startup

Run migrations as a deployment job before starting application processes. Every
service replica should also call `missingMigrations` at boot and refuse to serve
until the database carries the complete migration plan expected by that binary:

```haskell
import Keiro.Migrations

guardMigrations :: ConnectionProvider -> MigrationPlan -> IO ()
guardMigrations provider plan = do
  result <- missingMigrations defaultRunOptions provider plan
  case result of
    Right handshake | handshakePassed handshake -> pure ()
    Right handshake -> fail ("refusing startup: " <> show handshake)
    Left err -> fail ("migration handshake failed: " <> show err)
```

This closes the deployment gap where an application replica starts before the
migration job has reached its database. After the handshake passes, open Kiroku
with schema initialization disabled:

```haskell
withStore
  (defaultConnectionSettings connString
    & #schemaInitialization .~ SkipSchemaInitialization)
  app
```

The deployment job keeps schema ownership deterministic instead of depending on
whichever replica starts first; the per-replica handshake proves that the job's
result is present before serving traffic.

## Authoring a migration

Append migrations through the ordered manifest:

```bash
cabal run keiro-migrate -- new \
  --manifest keiro-migrations/migrations/manifest \
  --description "add workflow lookup index"

cabal run keiro-migrate -- check \
  --manifest keiro-migrations/migrations/manifest
```

Review the SQL file and manifest append together. Never edit, rename, remove, or
reorder a migration that may have reached a shared database. Correct mistakes
with a new forward migration. Qualify every object with its owner schema and do
not rely on `search_path`.

The manifest embedder checks ordering, missing entries, unlisted sibling SQL,
duplicate names, and payload validity at build time. Production executables do
not need the SQL files on disk.

## Existing 0.1.0.0 databases

The native ledger uses stable component-local identities such as
`keiro/0001-keiro-bootstrap`. It must not replay SQL merely because an older
database recorded the equivalent timestamped names in Codd.

For a database created by `keiro-migrations 0.1.0.0`:

1. follow [Upgrading To The Keiro Schema](upgrading-to-the-keiro-schema.md) if
   its `keiro_*` tables still live in `kiroku`;
2. quiesce legacy migration writers;
3. import the combined Kiroku/Keiro Codd history through
   `Keiro.Migrations.History.Codd`;
4. run `keiro-migrate verify`, then `up`.

The importer checks the selected legacy rows, manifest checksums, and exact SQL
payloads before recording native history. See
[Migration Ownership](migration-ownership.md#importing-existing-codd-history)
for the API shape and safety constraints.

## Databases that applied Kiroku `0010` under `kiroku-store-migrations` 0.3.2.x

`kiroku-store-migrations` 0.4.0.0 corrects the payload of Kiroku migration
`0010`, which changes its checksum. `pg-migrate` verifies the exact SHA-256 of
each applied migration's payload, so a database that already applied `0010`
from 0.3.2.0 or 0.3.2.1 fails every `keiro-migrate up` and `keiro-migrate
verify` with `MigrationChecksumMismatch` until its ledger row is re-baselined.

Who needs the re-baseline:

| Database | Action |
|---|---|
| Applied `0010` under 0.3.2.x — every PostgreSQL 18 database, and a fresh PostgreSQL 17 install performed by 0.3.2.x | Run the fixup once, before the next `up` |
| Never reached `0010` — every ordinary PostgreSQL 17 upgrade, the path this Kiroku release fixes | Nothing. `0010` is still pending and applies from the corrected payload |
| Ephemeral or template-per-suite test databases | Nothing. They apply the whole plan from scratch |

The fixup ships with
[mori://shinzui/kiroku/packages/kiroku-store-migrations](mori://shinzui/kiroku/packages/kiroku-store-migrations) as
`ledger-fixups/2026-08-16-rebaseline-0010-checksum.sql`. It rewrites one
checksum, touches no schema, and is idempotent — a second run, or a run against
a database that applied the corrected payload, matches no rows. It assumes
`pg-migrate`'s default ledger schema `pgmigrate`; edit the `to_regclass` call if
your application configured a different one through `ledgerConfig`.

```bash
psql "$DATABASE_URL" \
  --set ON_ERROR_STOP=on \
  --file=<kiroku-store-migrations>/ledger-fixups/2026-08-16-rebaseline-0010-checksum.sql
keiro-migrate verify
keiro-migrate up
```

Kiroku's forward migration `0011` then converges the schema through the
ordinary runner: it publishes `kiroku.uuidv7()` where missing and binds
`history_retention_leases.lease_id`'s stored default to it. It is a no-op on a
database that applied the corrected `0010`.

For a data-bearing database, rehearse the fixup and the following `up` on a
restored clone first, exactly as
[Upgrading To The Keiro Schema](upgrading-to-the-keiro-schema.md) prescribes for
the 2026-07-05 realignment.

## Runtime role privileges

Use an owner/admin role for migrations. Grant the runtime role only the access
it needs:

```sql
GRANT USAGE ON SCHEMA kiroku, keiro TO your_app_role;
GRANT SELECT, INSERT, UPDATE, DELETE
  ON ALL TABLES IN SCHEMA kiroku, keiro TO your_app_role;
GRANT USAGE, SELECT
  ON ALL SEQUENCES IN SCHEMA kiroku, keiro TO your_app_role;
```

Past `GRANT ... ON ALL` statements do not automatically cover objects created
later. Reapply grants after an upgrade or configure appropriate default
privileges for the migration owner.

## Repository verification

The migration tests exercise the native embedded plan, ledger, schema snapshot,
and upgrades from earlier native schemas. They also cover a database created
under Codd: the preflight that stops `keiro-migrate up` from starting a fresh
native ledger over a `codd.sql_migrations` or `codd_schema.sql_migrations`
ledger, `import-codd-history` for both ledger shapes (including the refusal of a
partial or, in strict mode, unselected source row), and recovery from a ledger
poisoned by running `up` before the import. The rule that
`--allow-fresh-ledger-over-codd` applies only to `up` lives in the executable
and is not covered by the suite.

```bash
cabal test keiro-migrations:keiro-migrations-test
```

After an intentional PostgreSQL 18 schema change, regenerate the native
expected snapshot explicitly and review its diff:

```bash
KEIRO_REGENERATE_EXPECTED_SCHEMA=1 \
  cabal test keiro-migrations-test \
  --test-options='--match "checked-in snapshot"'
```

The default suite never regenerates the file; it fails on drift.

Back up persistent databases and prove restore procedures before framework
upgrades. Migration recovery is forward-only: restore or append a reviewed
repair migration; never bypass checksum or history mismatches.
