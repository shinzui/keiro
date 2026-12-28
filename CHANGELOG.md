# Changelog

All notable changes to the Keiro package set are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/), and the published
packages follow the [Haskell Package Versioning Policy](https://pvp.haskell.org/).

## [Unreleased]

## 0.29.0.0 — 2026-12-27

### Breaking Changes

- **keiro**, **keiro-core**, **keiro-ops** and **keiro-dsl** require
  `keiki >=0.10 && <0.11` (and `keiki-codec-json` from the same series where
  used). The previous bounds excluded 0.10.
- **keiro-dsl** freezes the Language 6 front end:
  - The language registry, grammar and diagnostic codes lose their predecessor
    and lifecycle machinery, and the ID-domain selectors are total.
  - `--deny` of a retired diagnostic code prints a notice and is ignored for
    one release.
  - Generated code and every committed corpus are byte-identical.

  See the [keiro-dsl changelog](keiro-dsl/CHANGELOG.md) and
  [ADR-71](docs/adr/0071-the-language-6-surface-is-frozen-and-its-capabilities-are-the-profile-floor.md).
- **keiro-dsl** `scaffold` no longer migrates output trees from before
  0.15.0.0. `--apply-name-migrations` and `--apply-generated-haskell-edition`
  are removed. A retired ledger format or sidecar name is refused before
  anything is written, with its line and reason and a pointer to 0.27.0.0.
  Twenty named modules form the supported library interface. See
  [ADR-72](docs/adr/0072-the-keiro-dsl-library-is-a-named-module-list-and-scaffold-ledgers-are-a-frozen-row-contract.md).
- **keiro-dsl** adds constructors and fields to exported types for the feature
  below, including `LanguageFeature.NaturalWrapperSyntax` and `Expr.EWriteAs`.
  The [keiro-dsl changelog](keiro-dsl/CHANGELOG.md) lists them.
- **keiro** adds `atVersion` to `AggregateView` and new constructors to
  `AggregateInspectionError`, `FullReplayReason` and `HydrationReplayReason`.
  **keiro-ops** adds `ShowAt` to `Keiro.Ops.Aggregate.Command`. Update
  exhaustive matches and set `atVersion = Nothing` when constructing a head
  view. See the [0.29.0.0 upgrade edge](blueprints/keiro-upgrade/migrations/0.28.0.0-to-0.29.0.0.md).

### New Features

- **keiro-dsl** aggregate writes can add and subtract one-field `Natural`
  records that declare `natural-arithmetic`, and can write a difference as a
  second declared type with `as Type(...)`. Differences are floored at zero.
  This is one addition to Language 6: earlier releases refuse a source that
  uses it, and other sources keep their output. See
  [Natural wrapper arithmetic](docs/user/keiro-dsl-aggregates.md#natural-wrapper-arithmetic).
- **keiro**, **keiro-ops** and **keiro-ops-http** can inspect an aggregate at
  a settled stream version through `inspectAggregateAt`, mounted
  `aggregate show --at-version N` or `GET /aggregate/show?at_version=N`.
- **keiro** adds bounded current workflow reads, reviewed cancellation with
  durable receipts, application transaction guards for reviewed generations
  and atomic delivery to a reviewed awakeable suspension. **keiro-migrations**
  adds `0036` and `0037` for workflow incarnations, exclusive collection
  claims, cancellation receipts and exact awakeable bindings. Rehearse the
  upgrade and drain old collectors and writers before enabling the guarded
  APIs. See the [migration runbook](docs/user/migrations.md#reviewed-workflow-cancellation-and-collection).

### Bug Fixes

- **keiro** reports resume failures after the durable marker commits and
  refuses new child links to terminal or collecting workflows. Collection
  claims one workflow incarnation before deleting streams.
- **keiro-dsl** accepts bindings, fixtures and initial values in the same
  module that defines the consumer type. `check` and `scaffold` used to fail
  with `HaskellSelfImport`.

### Other Changes

- Release verification retains reviewed concurrency and performance
  evidence. The optional Buck2 developer workflow must use current inputs
  and preserve proof coverage. See the [performance policy](docs/adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md).

## 0.28.0.0 — 2026-12-12

### Breaking Changes

- **keiro** fixes same-transaction outbox claim order (IR-71). Code constructing `OutboxRow` must supply the new `enqueueSeq :: EnqueueSeq` field after `outboxId`.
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

- **keiro-dsl** executes Language 6 only. Every source and workspace member
  requires `language keiro-dsl 6`. Use Keiro 0.27.0.0 to check and diff
  predecessor source before migrating it. [Migration guide](docs/guides/migrating-keiro-pre-1.0-compatibility.md)
- **keiro** makes read models abstract. Use the checked `ReadModelBlueprint`
  builders and `runQueryWithFreshness`. Register and rebuild through a
  projection catalog and rebuild group. Migrate or rebuild unmanaged
  registrations before adoption.
- **keiro** makes workflow names and IDs abstract. Use `mkWorkflowName`,
  `mkWorkflowDefinitionName` for stable declaration names, and `mkWorkflowId`.
  Accepted workflow names and IDs retain their stream and step identities.
- **keiro** requires an explicit arming generation on workflow-sleep timer
  payloads and an envelope on parent-journal child results. Finish or migrate
  work written with earlier formats before upgrading from Keiro 0.27.0.0.
- **keiro** removes `mintIntegrationEvent` and `recordProjectionLag`. Use
  `enqueueProducerEventTx` for replay-safe producer enqueue or
  `freshIntegrationEvent` for a new envelope. Record projection distance with
  `recordProjectionGlobalPositionDistance` and update dashboards to
  `keiro.projection.global_position_distance`.
- **keiro** retires pre-UTF-8 positional manager IDs, the router's positional
  fallback IDs, and deterministic generation-zero awakeable adoption. Finish
  or migrate affected in-flight work using 0.27.0.0 before upgrading.
- **keiro-dsl** requires explicit language, semantic contract, and naming
  provenance in scaffold ledgers. Use 0.27.0.0 to migrate incomplete ledgers,
  historical context records before workspace adoption, and historical
  conformance records before scaffolding.
- **keiro-dsl** `check` resolves every reference and bound of a reaction
  process and refuses sources whose generated code failed to compile, failed at
  run time or differed from the source (BUG-20). Three refused cases change
  code (`ProcessUnresolvedRef`, `ProcessFireAtNotInjected`,
  `ProcessBindingUnscoped`), and the `ProcessBenignInversion`,
  `PolicyDeadLetterUnused` and `AmbiguousFollowsRejectedPolicy` warnings return
  for reaction processes, so `--deny-warnings` fails for a process service.
  [keiro-dsl changelog](keiro-dsl/CHANGELOG.md)
- **keiro-dsl** scaffold reports lose `queryContractBaselineUnavailable` and
  the "baseline unavailable" line; the first query contract is reported as
  drift with an absent previous value. `language keiro-dsl 06` and
  `--min-language 06` are refused. [keiro-dsl changelog](keiro-dsl/CHANGELOG.md)
- **keiro** parks a stored workflow whose identity has an ambiguous derivation
  (an empty name or id, a `:` in either, or an id ending in `#<digits>`) instead
  of running it. `ResumeSummary` gains `parked`, `JournalAppendOutcome` gains
  `JournalRefusedParked`, and `ResumeLogEvent` gains `ResumeWorkflowParked`. A
  timer fire action's synchronous exception no longer propagates out of the
  worker, including an `Error e` effect the caller handles outside it.
  `ReadLegacyProvenance` is renamed `ReadPositionalProvenance`.
  [ADR-70](docs/adr/0070-stored-data-in-a-retired-format-is-counted-parked-and-reported.md)
- **keiro** admits at most one live workflow identity per journal stream
  `wf:<name>-<id>`: a start whose stream another identity holds fails with
  `WorkflowStreamShared` and writes nothing. **keiro-migrations** `0035` adds
  `stream_share` and the index that enforces it, and stops every active member
  of a stream already shared; stop every workflow process before applying it.
  `WorkflowInstanceRow` and `WorkflowGcCandidate` gain `streamShare`, and
  `ResurrectOutcome` gains `WorkflowSharesJournalStream`.
- **keiro-ops** and **keiro-ops-http** no longer refuse workflow references
  with `invalid_workflow_identity`. A reference the 0.28 constructors refuse is
  looked up by its stored text and is "not found" when no row exists.
- **keiro-ops-http** refuses every request whose `Host` is not allow-listed
  with `421 host_not_allowed`, before routing, CORS or a WebSocket upgrade.
  `OpsHttpConfig` gains `allowedHosts` (default `localhost`, `127.0.0.1`,
  `[::1]`), `ComposeConfig` becomes a record with `allowedHosts`, and
  `Cors.originAllowed` takes the host list first. Hosts reached by another name
  pass `--allow-host`.
- **keiro-ops-http** `/health` is liveness outside admission and no longer
  reports the schema; readiness, with the former body, is `/ready`. Database
  failures answer 500 `store_error` with a fixed message. **keiro-ops**
  `OpsOutcome` gains `InternalFailure`; `outbox list` and `inbox list` page in
  SQL, their `ListOptions` gain `after`, and `inbox list` orders by
  `dedupe_key`.
- **keiro** outbox finalize functions take an `OutboxClaim` instead of an
  `OutboxId`; build it with `outboxClaim` from the claimed row.
- **keiro** removes `Keiro.Workflow.Awakeable.Compatibility`, the
  single-read-model rebuild and status functions of `Keiro.ReadModel.Rebuild` and
  `Keiro.ReadModel.Schema`, the unmanaged read-model registration, and the
  positional dedupe-id probes of `Keiro.DeterministicId` and `Keiro.ProcessManager`.
  `parseSleepPayload` and `dispatchDeduplicatedCommand` change type. The
  [keiro changelog](keiro/CHANGELOG.md) names each removal and its replacement.
- **keiro-dsl** removes the exports that served Languages 1 to 5 and the
  unversioned form, and makes `EffectiveLanguageContract` abstract; the
  [keiro-dsl changelog](keiro-dsl/CHANGELOG.md) lists them.
- **keiro-test-support** removes `Keiro.Test.ReplayCompatibility`; its
  normalization law moves to the new `Keiro.Test.Normalization`.
- **keiro-ops** `outbox list` and `outbox show` print `seq` as the second column
  (`id, seq, source, …`), so every later column moves one place; scripts that
  read columns by position must be updated. Their JSON adds `enqueue_seq`.

### New Features

- **keiro** adds `listOutboxPage` and `listInboxPage`; **keiro-ops** adds
  `outbox list --after SEQ` and `inbox list --after KEY`.
- **keiro-ops** adds `preflight stored-data`, which counts and samples stored
  data 0.28 parks, dead-letters or refuses, and exits 3 when a blocking category
  matches. Run it before upgrading from 0.27.0.0. **keiro** adds
  `Keiro.StoredDataPreflight`, `lookupStoredWorkflow`, `cancelParkedWorkflow`,
  and the `keiro.workflow.parked` and `keiro.timer.fire.errors` counters.
  The preflight also reports journal streams that more than one workflow
  identity names.

- **keiro-dsl** adds the diagnostic codes `ProcessBindingDuplicate`,
  `ProcessCommandBindingIncomplete` and `ProcessTimerPayloadDuplicateField`.
- **keiro-dsl** `new` accepts `readmodel`, `target`, `rebuild-group`,
  `projection-owner` and `fragment`.

### Bug Fixes

- **keiro-ops-http** a page whose DNS name was re-pointed at loopback can no
  longer read inspection data or run a mutation through the same-origin
  fallback (F22). Error bodies no longer carry database error text (F24), and
  liveness and a slow confirmation no longer contend for admission (F25).
  **keiro-ops** `outbox list` and `inbox list` no longer load every row of a
  source (F23).
- **keiro** a reclaimed outbox publisher's late finalization no longer changes
  the row's newer claim (BUG-5).
- **keiro-migrations** schema verification reports a dropped identity on
  `keiro_outbox.enqueue_seq` as drift, and migration `0034` fails with `55P03`
  after five seconds instead of waiting indefinitely for its lock (F26).
- **keiro** a stored workflow identity 0.28 refuses no longer stops the resume
  pass, collection, or the signal, child and cancel paths that wake it (F17). A
  throwing timer fire action no longer stops the drain (F18). A sleep timer
  without a generation is dead-lettered once instead of failing on every
  attempt (F20). Two workflow identities that split one string at different
  hyphens no longer share a journal stream (BUG-25).
- **keiro-dsl** `check` no longer accepts reaction processes with unresolved
  references and unsafe values (BUG-20).
- **keiro-dsl** declarations parse in any order (BUG-21); `pretty` keeps
  validity (BUG-22); an all-accepted `domain-outcomes` aggregate compiles
  (BUG-23); `ClockSampled`, duplicate-name and fragment-await diagnostics are
  exact; every source refusal writes `--report-out`; a leading byte-order mark
  parses; and `scaffold --topology-out` can no longer replace the comparison
  module or leave a temporary file behind.
- **keiro** ordered outbox groups enqueued in one transaction reach a serial
  publisher in enqueue order across claim batches (IR-71). This entry was
  recorded under 0.27.0.0 by mistake; the fix ships in 0.28.0.0.

### Other Changes

- **keiro-migrations** removes the opt-in `keiro-migrations-legacy-test` suite;
  `keiro-migrations-test` covers the native plan and the Codd cutover.
- **keiro-core** and **keiro-pgmq** change only their version and the cohort
  dependency bounds.

## 0.27.0.0 — 2026-12-05

### Breaking Changes

- **keiro-dsl**: Language 6 becomes stable and `keiro-dsl new` emits Language 6
  starters. Language 6 processes require `reactions` and read models require
  `group =`. Languages 1–5 and unversioned input remain executable during
  deprecation and emit `DeprecatedLanguageVersion`.
- **keiro-dsl**: A projected field in a `write` expression now fails validation.
  The DSL library adds grammar and diagnostic constructors and a language
  lifecycle field. Update exhaustive matches and direct construction when
  upgrading a DSL library consumer.

### New Features

- **keiro-dsl**: Compose separately owned workflow fragments through declared
  extension points. Topology schema `/3` describes fragments and their host
  edges, and **keiro-ops** can mount that topology.
- **keiro**: Record workflow step, await, and patch encounters with an in-memory
  journal using `Keiro.Workflow.Recording`.
- Add Seihou guidance for adopting Keiro and mounting DSL-generated aggregate
  inspectors and service topology in keiro-ui.

### Bug Fixes

- **keiro**: Re-arming a scheduled timer without a trace context keeps its stored
  `traceparent`/`tracestate` pair instead of clearing it, so the `timer fire` span
  keeps its creation link; a supplied context still replaces the pair (BUG-14).
  Binaries built before this fix still clear the context when they re-arm, so during
  a rolling deployment the stored context is safe only from schedulers that carry it.
- **keiro-dsl**: Fix generated imports and harnesses for mapped queues,
  command outcomes, multiple guarded initial edges, and reaction timers. Check
  ambiguous timer outcomes before generation and report a removed replay body
  without aborting the compatibility report.

### Other Changes

- This is the pre-1.0 deprecation release. The planned breaking release
  0.28.0.0 ends support for retired source, runtime APIs and data formats.
  Use `keiro-dsl check --deny DeprecatedLanguageVersion` to check the source
  transition and the [pre-1.0 migration guide](docs/guides/migrating-keiro-pre-1.0-compatibility.md)
  to decide how to handle old stored and in-flight work.
- Workflow raw constructors and unmanaged projection registration and rebuild
  direct applications toward checked identity construction and catalog APIs.
- Release verification reuses isolated conformance builds and gates workflow
  runtime performance. The native database migration sequence stays the same.

## 0.26.0.0 — 2026-11-18

### Breaking Changes

- **keiro-dsl**: `ContractType` gains `COptional`, `ContractNode.discriminator` becomes
  `ContractDiscriminator`, and `InputDecl` gains `source`. `DiagnosticCode`,
  `LanguageFeature` and `DiffReport.Remedy` gain constructors. Generated modules for
  existing sources are byte-identical.
- **keiro-ops**: `AppHooks` gains `serviceTopology`, and `Keiro.Ops.Command` gains
  `Topology`.
- **keiro-ops-http**: `HostOptions` gains `topology :: Maybe FilePath`.

### New Features

- **keiro-dsl**, **keiro-core**: Integration contracts can mirror events owned by other
  producers: candidate Language 6 adds `Optional <scalar>` contract fields and
  `discriminator from envelope`, and keiro-core adds `decodeJsonIntegrationEventWith`.
  `diff --explain` renders `producer-first` rollouts from the finding's vector. (IR-64)
- **keiro-dsl**: `keiro-dsl topology` exports a versioned, digest-stamped service
  topology (`keiro-dsl/service-topology/1` and `/2`) with keiki-verified aggregate
  machines, stream categories and dispatch dedupe read models. `scaffold --topology-out`
  writes it atomically and `topology --check` detects a stale committed copy. Candidate
  Language 6 input sources (`from intake … event …`) export as `feeds` edges.
- **keiro-ops**, **keiro-ops-http**: Mount a committed topology document through
  `AppHooks.serviceTopology` or `--topology FILE` and read it with `topology show` /
  `topology summary` or `GET /topology/show` and `/topology/summary`.
- **keiro**: `Keiro.Inbox.Delegated.delegatedDomainCommand` lets delegated intake
  acknowledge a typed `DomainNoOp` with a completed inbox receipt row, keeping accepted
  decisions on their first-event marker. `Keiro.Inbox.Schema.insertCompletedStrictTx`
  distinguishes an insert, an existing row and a vanished conflict. (IR-65)
- **keiro-dsl**: The generated conformance runner accepts `--behavior-complete`, which
  fails on pending, missing, duplicate or stale behavior keys and failed witnesses.

### Bug Fixes

- **keiro-dsl**: Generated contract encoders for fieldless events no longer fail to
  compile under `-Wall -Werror`.

### Other Changes

- `keiro-pgmq`, `keiro-migrations` and `keiro-test-support` carry no source changes;
  their versions and internal dependency bounds align with the shared release.
- Release tooling: `just verify` runs `release-static` first, the published-consumer
  proof waits up to 30 minutes for Hackage's index, and `just topology-schema-validate`
  checks golden topology documents against their JSON Schema.

## 0.25.1.0 — 2026-11-16

### New Features

- **keiro-dsl**: Scaffolding emits a `<generated prefix>.Inspection` module per service
  context with one validated aggregate inspector per declared aggregate, the replay-audit
  targets, and the projection catalog, ready to mount through `Keiro.Ops.AppHooks`.

### Other Changes

- The other seven packages carry no source changes; their versions and internal
  dependency bounds align with the shared release.

## 0.25.0.0 — 2026-11-14

### Breaking Changes

- Durable tracing: category-based command span names, explicit producer trace policy,
  batch send attribution, Shibuya 0.13.0.1 adapter telemetry, timer trace fields and
  `TimerWorkerOptions.tracer` (the options record no longer derives `Eq`).

### New Features

- Creation context in command events, linked subscription processing and outbox sends,
  configurable PGMQ parent/link policy, linked root timer fires, and exact workflow
  wake/origin links across snapshots. Migration `0033` stores timer context and workflow
  attribution hints. Untraced paths remain opt-in-free; replay identities stay unchanged.

### Bug Fixes

- **keiro**: Release typed command outcome payloads before retained-span attribute inspection.

### Other Changes

- Acquire tracing benchmark fixtures only when selected. Compare fixed performance
  workloads with their immutable recording source on the current machine, retaining
  historical diagnostics, unchanged limits and checksum-bound measurement evidence.

## 0.24.0.0 — 2026-11-05

### Breaking Changes

- **keiro**: `ProjectionStatusPage.items` now holds `ProjectionGroupStatusRow`, with
  the frozen v1 row under `status` and registered names under `feedingSubscriptions`.

- **keiro-ops**: `AppHooks` gains `durableConsumers`; direct constructors must
  supply it. Exhaustive matches must handle `Keiro.Ops.Projection.Consumers` and
  `Keiro.Ops.Workflow.InspectCounts`.

### New Features

- **keiro**: Add category-to-projection discovery and validated durable-consumer
  declarations with exact, all-category and namespace scopes. Embedded CLI and
  HTTP hosts expose bounded category-consumer discovery with coverage flags.
- **keiro**: Add exact seven-class workflow-status counts with optional workflow
  name filtering, shared by `wf inspect counts` and `GET /wf/inspect/counts`.
  Counts require no schema or writer changes.
- **keiro-ops-http**: Export the shared host lifecycle through `Keiro.Ops.Http.Host`
  and `Keiro.Ops.Http`, allowing application hosts to supply their inspection hooks.
- **keiro-test-support**: Add `withFreshResourceStoreWithConnection` for fixtures
  needing the database connection string and configurable resource-aware runner.

- Projection status JSON and `projection_groups` feeds carry sorted
  `feeding_subscriptions` beside the unchanged frozen SQL contract.

- **jitsurei**: Expose named registers in aggregate displays and add the
  snapshot-enabled `credit-limit` example, `just jitsurei-registers`, and a
  current-versus-stored JSON walkthrough using the existing inspection routes.
  Order and incident displays retain their state text and add `registers: {}`.

- **jitsurei**: Add `jitsurei-ops-http` and `just jitsurei-ops-http` to serve
  the example database with aggregate and process-manager inspection. Share the
  complete application hooks with the embedded CLI through `Jitsurei.Ops`.

### Other Changes

- Bound dedicated HTTP inspection queries to one PostgreSQL backend per query,
  retaining existing admission and deadline limits and ordinary writer settings.
- Publish the `domain-scalar-identity-decoder-audit` blueprint for consumer audits.
- Add the 0.23.0.0 → 0.24.0.0 upgrade edge for projection page items, application
  hooks and exhaustive command matches. The upstream cohort, database migrations
  and DSL language policy stay unchanged; no service regeneration is required
  beyond established provenance updates.

## 0.23.0.0 — 2026-10-30

### Breaking Changes

- Require [Kiroku Store](mori://shinzui/kiroku/packages/kiroku-store)
  `^>=0.13.0.1`, migrations `^>=0.7.3.0`, metrics `^>=0.4.0.1`, and the
  Shibuya adapter `^>=0.7.0.1` where used. Exhaustive custom Store interpreters,
  StoreError matches, and KirokuEvent observers must handle the new compaction
  constructors; follow the entailed Kiroku 0.12.0.0 → 0.13.0.0 upgrade edge.
- The composed migration plan now contains 49 migrations, including Kiroku
  migration `0017` (store identity and compaction ledger). Apply it through the
  existing migration runner and update migration-count/schema-comment fixtures.
  Compaction adoption is optional. The new Keiro 0.22.0.0 → 0.23.0.0 upgrade
  edge records this cutover and entails the upstream guidance.

### Bug Fixes

- Close accepted HTTP sockets even when shutdown prevents their Warp connection
  workers from starting, avoiding idle connections surviving server shutdown.

### Other Changes

- Treat concurrent compaction mutations as retryable process-manager failures.
- Refresh guides and user documentation for the released runtime, DSL,
  inspection, migration, snapshot, and workflow replay contracts.
- Prepare release versions and generated inventories before verification, preflight
  registry/blueprint/package prerequisites, and serialize workspace build writers.
  Release gates stop after failed correctness and retain resumable stage receipts;
  prebuilt archives are checked with isolated HTTPS consumers before and after upload.

## 0.22.0.0 — 2026-10-27

### Breaking Changes

- Direct DSL API clients must handle `AggregateStructuralEnum` and
  `StructuralEnumEqualityGuards`, supply `StructuralProjection.rootEnum` and
  `ScaffoldRecord`/`WorkspaceRecord.structuralEnumEqualities`, and preserve the
  new declaration-specific fold evidence when adopting structural enum equality.
  `AggregateMapped` remains a bundled bidirectional compatibility pattern.

- Require [Shibuya Core](mori://shinzui/shibuya/packages/shibuya-core)
  `^>=0.12.0.0` and the [Kiroku Store](mori://shinzui/kiroku/packages/kiroku-store)
  `^>=0.12.0.0` cohort, including
  [kiroku-store-migrations](mori://shinzui/kiroku/packages/kiroku-store-migrations) `^>=0.7.2.0`,
  [shibuya-kiroku-adapter](mori://shinzui/kiroku/packages/shibuya-kiroku-adapter) `^>=0.7.0.0`, and
  [kiroku-metrics](mori://shinzui/kiroku/packages/kiroku-metrics) `^>=0.4.0.0`
  where used. Direct Shibuya `Ingested` constructors must supply
  `deliveryStatus`; `pure DeliveryCurrent` preserves existing delivery behavior.
  Construct `AppConfig` from `defaultAppConfig` to retain basic metrics.
- Require [the PGMQ adapter](mori://shinzui/shibuya-pgmq-adapter/packages/shibuya-pgmq-adapter)
  `^>=0.18.0.0` and the [PGMQ family](mori://shinzui/pgmq-hs)
  `>=0.7.0.0 && <0.8`. Apply PGMQ migration 0007 before queue traffic;
  partitioned queues no longer emit insert notifications, so retain polling.
  Custom PGMQ interpreters and exhaustive reconciliation-action matches must
  handle the new inspection operations and refusal constructors; remove
  conflicting orphan JSON instances. Adapter-produced DLQ envelopes add
  `original_queue`; existing Keiro DLQ browsing and redrive remain compatible.
- Stop affected subscription workers before applying Kiroku migration 0016.
  Restart with Store 0.12 before using namespace targets; older binaries must
  not manage namespace bindings. The composed migration plan now has 48 entries.

- Direct `RunCommandOptions` records must supply `inspectionProvenance`; updates of `defaultRunCommandOptions` retain the disabled policy. Direct `AppHooks` records must supply `aggregates` and `processManagers`; `emptyAppHooks` leaves both unmounted.
- `OpsOutcome` adds `InspectionFailed`, requiring exhaustive matches in embedders to handle structured inspection failures. `wf show`, `wf steps` and `wf journal` now use it for typed inspection errors.
- Direct `InspectionLimits` records must supply `deliveryDeadlineSeconds` (default 30). Direct `ProcessManagerInspector` records must supply `provenanceMode`.

### New Features

- Candidate Language 6 supports exact mapped structural enum equality and
  qualified constructor literals, with generated finite-domain projections,
  owner/key conformance laws, and declaration-specific fold evidence. Structural
  and nominal enum harnesses sample literal guards by canonical key.
- Add pure mounted process-manager discovery through `pm types` and
  `GET /pm/types`, with bounded on-demand HTTP encoding and no store reads.

- Compose allocated inspection applications under stable `/keiro`, `/kiroku`,
  `/shibuya` and `/pgmq` prefixes with preserved raw paths, shared CORS policy
  and a flag-guarded example using released Kiroku metrics.

- Add shared `/ws` first-page feeds for workflow, timer and projection status,
  backed by the same bounded reads and encoders as polls. Drivers share the
  HTTP budget; idle handles own no wake cursor. Count/byte-bounded queues,
  in-flight accounting, overflow recovery, upgrade policy checks and scoped
  cleanup protect runtime resources. The standalone HTTP server mounts feeds.

- Add bounded projection-status pages and `projection status`, preserving the
  frozen v1 relation and complete-list compatibility API. Page keys precede
  correlated status reads; no writer index is added. HTTP feed protocol and
  canonical view definitions are available as foundations for live feeds.

- Add process-manager persisted-state inspection and bounded raw stream listing,
  pending-timer pages with filter-bound cursors, and database-clock shard
  ownership/listing. Reads add no worker queries, polling tasks or migrations.
  Embedded `pm show/list` uses the additive `AppHooks.processManagers` field;
  `emptyAppHooks` leaves this optional catalog off.


- Explicit, bounded legacy manager provenance through
  `RunCommandOptions.inspectionProvenance` (default `NoInspectionProvenance`).
  Capture records intended source/target evidence under `keiro.pm`, capped at
  64 targets, 64 timer ids and 16 KiB, with an explicit truncation marker.
  Existing updates of defaultRunCommandOptions remain disabled.

- Application-owned aggregate inspection catalogs, source-reporting hydration, bounded aggregate pages and embedded read-only ops commands.

- Add bounded workflow pages and `wf inspect`, canonical status classes, and the shared cursor codec.
- Add `keiro-ops-http`, an opt-in HTTP transport with bounded inspection, per-request schema verification, and preview/confirm mutations.


- `reactiveProcessManagerInspector` mounts reaction state, live input candidates and timers through the existing `pm show/list` commands. Modern reaction provenance is explicitly unavailable; `legacy-positional-v1` capture remains positional-only and that legacy API retires with Languages 1–5 before 1.0.
- `wf list/show` JSON adds `status_class`; `wf steps` entries add `recorded_at`. `wf show` orders awakeables by `(created_at, awakeable_id)` and children by `(created_at, child_id, child_name)` from their owning tables.
- `shard status` adds `observed_at`, `heartbeat_at`, `updated_at` and `lease_age_seconds` from database-clock observations.
- `Keiro.Migrations.SchemaCheck.verifyExpectedSchemaSession` enables fail-closed verification on an existing inspection pool.

### Bug Fixes

- Preserve multiline generated/default expressions in schema fingerprints so
  pooled and full-snapshot comparisons agree.

- Fail oversized workflow continuations explicitly instead of returning a cursor
  that the next request cannot decode.


- `pgmq dlq read` reserves messages for 30 seconds. It previews and exits 1 without `--force`; HTTP uses POST and explicit JSON confirmation.
- Default workflow inspection follows `(workflow_id, workflow_name)` with `wf-key2` cursors, rejecting old default tokens and removing the obsolete wide-key split/refusal. Legacy listing and creation-order cursors retain their contracts. Sparse/absent filters and creation sorting still require host deadlines and measured cadence.
- HTTP mutations reject foreign/malformed/multiple origins with 403 `origin_not_allowed` before body reads, and nonempty non-JSON confirmations with 415 `unsupported_media_type`. HTTP, CORS and sockets share normalized scheme/host/effective-port comparisons; TLS proxies explicitly allow-list the public HTTPS origin.
- Delivery expiry terminates an incomplete response and returns shared admission without a second response. Health recovers after cancellation. Feeds retain fresh schema checks and clock-bearing snapshots; retiring views return `view_retiring` until cleanup joins.

### Other Changes

- Keep workflow classification and browsing on the read side. No inspection-specific generated column, index, or migration changes ordinary writer work.


- Bound workflow header presentation reuse while checking the complete current row and live schema on every request.

- Compare live schema observations in PostgreSQL, bound pure read parsing reuse,
  and reuse request threads for inspection deadlines.


- `just release-gate` runs correctness and all six benchmark guards with retained per-guard statuses. Benchmark setup is selected and isolated, sources are fixed, and durable PostgreSQL settings are explicit; replacement baselines require attributed recording evidence.
- The 0.21.0.0 DSL upgrade guidance now describes all regenerated behavior contracts and previously omitted API changes; see the Unreleased erratum in `keiro-dsl/CHANGELOG.md`.

## 0.21.0.0 — 2026-10-14

### Breaking Changes

- `keiro-dsl` splits `ContractType` into `CScalar ContractScalarType` and
  `CList ContractScalarType`; scalar constructors now belong to
  `ContractScalarType`. Library clients must wrap scalar fields in `CScalar`.
- Mapped construction adds public expression constructors, optional lift fields
  on raw/checked mapped declarations and mapping identities, diagnostic codes,
  and binding obligation kinds. Record construction and exhaustive matches must
  handle the new fields and cases.
- Regenerated workqueue and read-model declarations derive names from whole
  logical names. Reserved segments retain word boundaries: `jobtype…` becomes
  `jobType…`, and `thingtypeWitness`/`thingtypeGet` become
  `thingTypeWitness`/`thingTypeGet`. Update consumer references and create-once
  read-model holes while preserving application bodies.

### New Features

- Candidate Language 6 supports scalar list fields in integration contracts,
  with ordered JSON arrays, required-field and per-element decoding, and rejection
  of list-valued outbox or dedupe keys.
- Candidate Language 6 generated transitions can clear or construct mapped
  registers through target `initial` and a pure, total, versioned scalar
  `write-lift` with finite cases. Used-lift provenance enters fold/snapshot identity
  and replay analysis; unused lifts and cases-only edits are build advisories.
  A compiled lifecycle service and mutation proof run in `just verify`.
- `keiro-migrations` adds `managedObjectSnapshotKeys` and
  `compareSchemaSnapshotWithManaged`, retaining the original pure comparison.

### Bug Fixes

- Schema verification allows runtime binding views recorded with
  `managed_by = 'keiro'` in `keiro.keiro_managed_read_objects`, fixing
  [BUG-12](docs/bug-reports/12-ops-schema-verification-flags-keiro-managed-binding-view.md).
  All-rows external-read contracts no longer trigger drift warnings or mutation
  refusal in `keiro-ops`. Missing table `SELECT` or schema `USAGE` preserves the
  previous comparison; migration-owned differences and unregistered additions
  remain drift.
- Generated read-model definitions, query contracts, holes, and harness imports
  share one whole-name stem, fixing
  [BUG-11](docs/bug-reports/11-read-model-harness-imports-inconsistent-keyword-segment-name.md).
  Scaffolding also checks provably missing imports between generated modules
  before writing.
- Generated aggregate harnesses prove hole-owned live initial transitions using
  the consumer's history-backed `LiveWitness` through `BehaviorContract`, which
  exports `behaviorObligationReport`. Pending or invalid witnesses fail
  whole-service conformance, fixing
  [BUG-10](docs/bug-reports/10-initial-hole-harness-requires-acceptance-from-empty-registers.md).
  Existing wire shapes, replay semantics, fold fingerprints, and snapshot identity
  remain unchanged for this fix.
- `diff --since` classifies command/event/state removals and writes compatibility
  and replay-impact reports before its breaking gate exits nonzero. Replay
  analysis resolves each revision against its own declarations.
- Contract parsing accepts declared IDs named `List`, `Optional`, `Map`, and `Set`,
  including adjacent fields without semicolons. Literal/declared contract ID
  comparisons include resolved admission, so same-prefix widening or narrowing
  is classified as public breaking.

### Other Changes

- All seven packages advance together to 0.21.0.0; upstream dependency bounds
  retain the 0.20.0.0 cohort. Language 5 remains stable and Language 6 remains
  a candidate. No language publication or database migration is required.
- The `keiro-upgrade` blueprint adds a 0.20.0.0 → 0.21.0.0 edge for DSL API
  adaptations, generated-name updates, and witness-backed harness regeneration.
  No upstream edge is entailed because the dependency cohort is unchanged.

## 0.20.0.0 — 2026-10-12

### Breaking Changes

- Adopt the published hardening cohort from
  mori://shinzui/kiroku/masterplans/12-harden-the-kiroku-event-store-and-subscription-machinery-surfaced-by-the-2026-07-kiroku-review:
  store `^>=0.11.0.0`, migrations `^>=0.7.1.0` and adapter `^>=0.6.0.1`.
  Stop subscription workers before applying Kiroku migrations 0013 and 0014.
  The latter replaces legacy `stream_name` checkpoints with typed target binding.
  Sharded configuration uses validated constructors, and startup refusals share
  `SomeSubscriptionStartupFailure`.
- `ShardWorkerError` gains `ShardReaderStartupFailed`; extend exhaustive
  matches in consumer diagnostics and supervision code.
- The inspection cohort from mori://shinzui/kiroku/packages/kiroku-store
  adds five constructors to the closed `Store` effect; exhaustive custom
  interpreters must handle them. Complete `Subscriber` record construction
  must supply `subDropped`. The composed plan includes migration 0015 from
  mori://shinzui/kiroku/packages/kiroku-store-migrations, adding the stream
  browsing index. Its transactional index build can block writes; schedule
  a write pause for large persistent stores.

### New Features

- `runDomainCommandWithCatalogProjectionsGuarded` admits an opt-in relational
  precondition after catalog fencing and tentative append. Typed refusal rolls
  back the whole batch; accepted events use the protected serving bindings.
- `keiro-test-support` provides same-database resource fixtures for contention
  tests and a durable benchmark fixture with optional external PostgreSQL.
- `resizeShardCount`/`resizeShardCountTx` atomically equalize public Kiroku
  checkpoints and Keiro lease rows for stopped, fully relinquished groups.
  Same-size resize is supported and can replay already handled events.

### Bug Fixes

- Refuse mismatched shard startup before writing rows and classify typed
  decode failures as deterministic. Existing projections retain the default
  stop-on-undecodable policy.

### Other Changes

- Require [`shibuya-core`](mori://shinzui/shibuya/packages/shibuya-core)
  `^>=0.10.0.1` and the [pgmq-hs libraries](mori://shinzui/pgmq-hs)
  `>=0.6.1.1 && <0.7`, retaining the PGMQ adapter at `^>=0.16.1.0`.
  This tested release cohort supports random 1.3, Effectful 2.7, and
  pg-migrate 1.2 with the existing queue APIs and migration SQL.
- Upgrade guidance declares the 0.19.0.1 → 0.20.0.0 edge and entails
  the Kiroku hardening and inspection edges in order.
- Clarify asynchronous query models as the default and reserve synchronous
  catalog projections for the minimal command-authority index. Document
  configurable bounded retries for Kiroku-backed routers and process managers.
- Guarded catalog correctness is validated; the owner deferred exhaustive
  performance validation. Retained partial and failed measurements do not
  establish a full performance pass.

## 0.19.0.1 — 2026-10-05

### Other Changes

- Admit effectful 2.7 alongside 2.6: `effectful <2.8` and
  `effectful-core >=2.6 && <2.7 || >=2.7.1.1 && <2.8`. Exclude the
  effectful-core 2.7.0.0–2.7.1.0 performance regression. Bounds only; no source changed.
- No upgrade blueprint edge: existing consumers retain admitted plans; no source, fixture or database intervention is required.

## 0.19.0.0 — 2026-09-25

### Breaking Changes

- Upgrade the Kiroku dependency cohort to
  [`kiroku-store`](mori://shinzui/kiroku/packages/kiroku-store) `>=0.9.0.1 && <0.10`
  and
  [`kiroku-store-migrations`](mori://shinzui/kiroku/packages/kiroku-store-migrations)
  0.6.0.0. Its new migration (`mori://shinzui/kiroku` at
  `kiroku-store-migrations/migrations/0012.sql`; artifact URI pending) backfills
  the category on every `$all` junction row and adds the index used by category
  reads. For persistent databases, stop all processes that append with Kiroku
  0.8 before applying the migration, then start the new binaries. Old writers
  cannot append after `0012`, and new writers cannot append before it; the backfill
  blocks appends while it runs. Rehearse on a restored database to size the
  maintenance window, and run `VACUUM (ANALYZE) kiroku.stream_events` after
  migration. Keiro's composed migration plan includes it before its own
  migrations, which grows the plan from 43 to 44 entries.
- Upgrade to [`shibuya-core`](mori://shinzui/shibuya/packages/shibuya-core)
  0.10.0.0 and
  [`shibuya-pgmq-adapter`](mori://shinzui/shibuya/packages/shibuya-pgmq-adapter)
  0.16.1.0. Shibuya 0.10 is a breaking release: `ShutdownConfig` gains
  `totalShutdownTimeout`, `ConfigError` and `PolicyError` gain constructors,
  `ProcessorState.Processing` gains a last-progress field, and a permanent
  framework-owned finalization failure now throws `ProcessorFailure` instead of
  halting gracefully. Consumers that construct or match these types directly
  must adapt; Keiro's own public API is unchanged by the upgrade.
- `keiro`: `RunCommandOptions` gains `seedVerifyInFlightLimit`, and
  `KeiroMetrics` gains `snapshotSeedSkipped` and
  `snapshotSeedVerificationFailed`. Code that constructs either record directly
  must supply the new fields.

### New Features

- `keiro` bounds sampled snapshot-seed full replays to one in-flight task per
  process by default, with new counters for skipped samples and unexpected
  verification failures.

### Bug Fixes

- Category reads and category subscriptions now use Kiroku's category index,
  avoiding work proportional to the number of streams in the category.
- Kiroku 0.9.0.1's idle-publisher retention fix removes the worker and command
  heap growth reported as BUG-1 and BUG-2.
- Shibuya 0.10 and `shibuya-pgmq-adapter` 0.16.1.0 bring lifecycle and
  acknowledgement fixes to every Keiro worker: exception-safe startup and
  shutdown bounded by a total deadline, wake-ups for idle intake after a halt or
  finalization failure, a single failure delivery under `StopAllOnFailure`,
  exactly-once dead-letter movement across ambiguous commits, and serialized,
  cancellation-safe acknowledgement handles.

### Other Changes

- `keiro-migrations` and `keiro-test-support` move to the
  [`pg-migrate`](mori://shinzui/pg-migrate/packages/pg-migrate) 1.2
  package family required by the new Kiroku migrations. Test suites require
  [`pgmq-migration`](mori://shinzui/pgmq-hs/packages/pgmq-migration)
  `>=0.6.1.1`, the first release that accepts `pg-migrate` 1.2. `cabal.project`
  drops every `allow-newer` exception except `haxl:time`.
- New `keiro-retention` test suite in `just verify` measures post-major heap
  across store, adapter, process-manager, router, projection, command,
  hydration, and tail-read workloads.
- New `keiro-reexports` verification policy fails the build when generated code
  imports a `keiro-core` module that `keiro` does not re-export. The in-repo
  conformance suites depend on `keiro-core` directly and structurally cannot
  catch that omission, which shipped in 0.7.0.0 and was caught only at the
  0.18.0.0 release gate.

## 0.18.0.0 — 2026-09-20

### Breaking Changes

- `keiro-core`: `IdDomainContract` gains an explicit closed `IdAdmission`
  selector, and `IdDomainFailure` gains failures for a value outside an
  admitted UUID version set or RFC variant. Exhaustive matches and positional
  construction must handle the new constructors and field.
- `keiro-dsl`: the public grammar and resolved ASTs widen for candidate
  Language 6's checked value mappings and explicit ID admission. `TypeExpr`
  gains `TDay` and `TTextSet`; `MappedShape` gains `ShapeBare` and
  `ShapeRefined`; `RefinedWirePolicy` is a new exported type; the ID
  declaration and resolved nominal ASTs carry an `IdAdmission`; and
  `LanguageFeature` and `RuntimeCapability` each gain one constructor per
  mapping family plus the admission constructors. Exhaustive matches must be
  extended.
- `keiro-test-support`: the library requires `ephemeral-pg >=0.3.1 && <0.4`,
  up from `>=0.2 && <0.3`. A consumer whose build plan also pulls in
  `pg-migrate-test-support 1.1.0.0` needs
  `allow-newer: pg-migrate-test-support:ephemeral-pg` in its `cabal.project`
  until a Hackage revision widens that cap.

### New Features

- `keiro-dsl`: candidate Language 6 adds four checked value mapping families,
  each lowered to a frozen `keiro-core` wire policy rather than a consumer
  validation callback — bare containers (`wire Optional Text`, `wire List Text`,
  `wire Map Text Text`, with transitive nullability), calendar days
  (`wire Day`), text sets (`wire Set Text`), and refined base16 bytes (the new
  `mapped refined` declaration with `wire base16-bytes`). Each reports its own
  runtime capability, carries generated conformance coverage with committed
  replay history, and is inert for a spec that does not use it. A root `Optional`
  mapped event field accepts an omitted key and decodes it exactly as an
  explicit `null`, matching historical Aeson decoding; non-optional mapped roots
  remain strict.
- `keiro-core`: four new exposed modules publish those policies —
  `Keiro.Codec.CalendarDay`, `Keiro.Codec.TextSet`, `Keiro.Codec.Base16Bytes`,
  and `Keiro.Codec.Refined`. Each is a total codec with an explicitly stated
  accepted-input set and a single canonical writer.
- `keiro`: re-export `Keiro.Codec.Base16Bytes`, `Keiro.Codec.CalendarDay`, and
  `Keiro.Codec.TextSet`, so a consumer of a generated service that uses these
  mappings still needs only a single direct `keiro` dependency.
- `keiro-dsl`: candidate Language 6 ID declarations accept
  `domain=typeid-v5-or-v7`, propagating the selected domain through direct and
  nested aggregate fields, structural and keyed-map codecs, workqueues,
  read-model query types, router identities, and declared public-contract
  fields. Admission changes alter fold/replay identity and raise a
  direction-specific `IdDomainContractChanged` finding. Omitting the option
  keeps released TypeID-v7 behavior.
- `keiro-test-support`: new exposed module `Keiro.Test.ReplayCompatibility`
  defines the versioned, build-bound replay capture report and the
  independently derived inventory contract that gate mapping evolution. A
  report that is missing, unverified, empty, duplicated, or divergent from its
  required observations is rejected.
- `keiro`: serialized aggregate, workflow, and process-manager replay
  comparisons run as part of the test suite, and a versioned report comparator
  (`scripts/check-replay-compatibility.py`) is wired into routine verification.

### Other Changes

- Publish Keiro's controlled vocabulary as `docs/terminology`, an OKF v0.2
  bundle of 27 Term concepts governed by okf-profiles v0.17.0's
  `documentation.terminology` profile, bound in `mori.dhall` and validated by a
  `terminology-validate` recipe wired into `just verify`. Per ADR-22 the
  catalog records "sidecar" as the current umbrella word and retires "scaffold
  record" and "conformance record"; the guides and API reference now say
  scaffold ledger and Cabal fragment.
- `keiro-migrations`: both test suites require `ephemeral-pg >=0.3.1 && <0.4`
  and start their clusters under a stable per-user temporary root. No migration
  payload changed, so no recorded checksum moves and no ledger fixup is
  required to cross this release.
- The mori automation that signals `mori://shinzui/keiro-syntax` now watches
  `keiro-dsl`'s `Parser/` modules, which own `reservedWords` and the lexer
  since they moved out of `Parser.hs`.

## 0.17.0.0 — 2026-09-17

### Breaking Changes

- `keiro`: `enqueueProducerEventTx` now takes a recorded source event and
  emission index, derives deterministic UUIDv8/opaque message IDs, and returns
  inserted, identical replay, or typed identity conflict directly in the transaction.
  Missing source provenance defaults from the recorded event. Replays preserve
  retained publication/audit state and reject content drift without payload disclosure.
  Canonical producer message IDs change from TypeIDs to opaque
  `<namespace>_v1_<sha256-hex>` text. Historical random IDs require a drained
  checkpoint cutover or an application-owned mapping before replay (ADR-42).
  No schema migration is required.
- `keiro-pgmq`: adopt the released 0.6.0.0 family from mori://shinzui/pgmq-hs and
  `shibuya-pgmq-adapter` 0.16.0.0 across PGMQ consumers, completing normal
  Cabal solver support. The re-exported `QueueMetrics` record gains nullable
  `defaultPartitionLength`. Partitioned job provisioning explicitly retains the
  server's default premake with `Nothing`.
- `keiro-pgmq`: every `Job` now requires `jobOrdering`. Explicit tuning must
  match it, raw invalid tuning fails before consumption, and legacy
  `FifoThroughput`/`FifoRoundRobin` modes reject batch sizes greater than one.
  Default worker and drain wrappers inherit the job's ordering.
- `keiro-pgmq`: `DlqEntry` gains `originalHeaders`, and `purgeDlq` returns
  `PurgeDlqResult`. Callers must handle `PurgeDlqBlocked` rather than assuming
  deletion after inspection.
- `keiro-ops`: forced `pgmq dlq purge` now uses the guarded library operation
  and fails without deleting when inspected rows remain hidden; `--force`
  authorizes the mutation but does not bypass this refusal.
- `keiro-dsl`: public AST, validation, language-profile, diff, scaffold-ledger,
  and check-report types grow for candidate Language 6. `ProcessNode` replaces
  its legacy body fields with `ProcessBody`; intake, workqueue, contract, and
  type-expression records gain the delegated, grouped-head, declared-ID, and
  keyed-map alternatives. Exhaustive matches and positional construction must
  handle the new constructors and fields.
- `keiro-dsl`: `ordering fifo-heads` belongs to candidate Language 6. Sources
  that used it under Language 4 or 5 during the unreleased window must move to
  Language 6 or retain a published legacy ordering with batch size one.

### New Features

- `keiro-pgmq`: add `FifoHeads`, the strict per-group failure barrier backed by
  PGMQ grouped-head reads. It safely batches one absolute head from each
  independent group and requires `shibuya-pgmq-adapter ^>=0.16.0.0`.
- `keiro-dsl`: add `ordering fifo-heads` parsing, pretty-printing, breaking diff
  classification, and scaffolding to `FifoHeads` plus FIFO-index provisioning
  in candidate Language 6.
- `keiro-pgmq`: add `archiveDlqEntries` for exact inspected IDs,
  `purgeDlqForce` as the explicit unconditional escape hatch, and
  `mkPartitionSpec` with typed validation before database access.
- `keiro`: add no-Store `runInboxDelegated` wrappers and
  `Keiro.Inbox.Delegated` for consumers whose downstream state transition owns
  the durable idempotence receipt.
- `keiro-dsl`: candidate Language 6 adds `idempotence delegated` intake and first-class
  process reactions while Languages 1 through 5 remain published and frozen.
  It also adds nominal IDs and enums across structural mapped surfaces,
  declared contract IDs, nested nominal expressions, and identifier-keyed maps.
- `keiro-test-support`: add `withFreshResourceStorePrepared` for privileged
  database preparation before opening a resource-aware application store.

- `keiro`: add `Keiro.ProcessManager.Reaction`, an additive typed process-manager
  API with explicit no-advance and accepted-only follow-ups, atomic saga/timer
  mutation, target-keyed dispatch identity, exact accepted-witness recovery,
  detailed one-shot results, and strict worker integration. Switching an existing
  manager name to the reaction runner is an identity migration; existing
  process-manager APIs and identities are unchanged.
- `keiro`: add `Keiro.Timer.cancelTimerTx`, the transaction-level form of guarded
  timer cancellation.
- `keiro`: add `Keiro.Outbox.Identity`, a post-transaction identity-conflict metric
  (`keiro.outbox.identity.conflict`), and producer replay/performance coverage.

### Bug Fixes

- `keiro-pgmq`: DLQ redrive preserves the wrapper's original FIFO group,
  trace, and application headers. Missing or JSON-null legacy headers remain
  headerless instead of inheriting the DLQ row's transport headers.

### Other Changes

- `keiro`: deprecate `mintIntegrationEvent` in favor of explicitly named
  `freshIntegrationEvent`; caller-owned envelope enqueue remains.
- `keiro-core`: `IntegrationEvent.messageId` is documented as opaque text rather
  than a time-ordered UUID.
- `keiro`: outbox reads preserve non-canonical stored `content_type` text in
  the published header; inbox decoding still normalizes accepted forms.
- `keiro-dsl`: guard diffing cancels exact siblings before classification,
  reports ambiguous remainders as `AggGuardRelationUnknown`, suppresses an
  unproved remedy as `AggGuardRemedyUnavailable`, and lets CI promote selected
  advisories with repeatable `diff --deny`.
- `keiro-dsl`: existing legacy processes gain an informational
  `custom-unverified` reaction-ledger row, check reports append
  `processReactions`, and generated `QueuePolicy.hs` comments change without
  altering published-language behavior or fold identity.
- `keiro-dsl`: candidate Language 6 reaction timers and fired events derive
  UUIDv5 ids from length-prefixed fields under a frozen fingerprint encoder,
  reaction evolution advisories carry `drain-required`, and
  `keiro-dsl new <kind>` writes the published stable language even while a
  candidate is registered.
- `keiro-dsl`: the runtime-vocabulary test and structural-codec benchmark now
  bound their internal `keiro` and `shibuya-core` dependencies.
- Fix parser-scaling benchmark access to the current scaffold `path` and `text`
  fields, discovered by the full PGMQ 0.6 component build.
- Reformat cabal files with cabal-gild and migrate to nix-haskell-flake v0.21.0.

## 0.16.0.0 — 2026-09-07

### Breaking Changes

- Timer workers recover expired foreground claims independently of ordinary
  requeue settings. ID-only mutations refuse guarded claims. Existing row and
  callback signatures are unchanged; external execution remains at-least-once.
- **Rollout requirement:** stop/drain old timer writers, apply migration 0032,
  deploy all upgraded writers, then enable resume. Mixed-version writers are unsafe.
  Disable resume and drain/recover guarded claims before rolling back writers.

### New Features

- Add atomic guarded Dead timer resume with exact owner/reason guards, explicit
  total attempt ceilings, opaque expiring ownership, renewal, completion, parking,
  cancellation, and recovery directly to Dead. Preserve original work and reasons.

- Add `Keiro.Timer.lookupTimerInspection` with full nullable stored reasons and
  `findDeadTimers` with exact owner/literal reason filters, 1–100 row bounds,
  and exclusive UUID pagination. Existing timer rows and worker APIs remain
  compatible; callers own payload authorization before rendering.

### Other Changes

- Add the 0.15.0.0 → 0.16.0.0 upgrade blueprint edge for migration 0032 and
  coordinated timer writer rollout. The upstream dependency cohort is unchanged.
- Record release facts from observed tags through repository automation.

## 0.15.0.0 — 2026-08-30

### Breaking Changes

- **keiro-dsl**: package and generated product records adopt concise repeated labels
  without selector functions. Package callers migrate to record dot or constructor
  patterns; every recorded pre-v2 scaffold ledger, including legacy ledgers without an
  edition row, requires explicit, backup-backed adoption of the `idiomatic-v2`
  generated-Haskell edition. Legacy sidecar/name migration composes with edition
  adoption in one run requiring both flags. `.keiro` syntax, serialized identities, and
  runtime behavior are unchanged. See the
  [package API guide](docs/guides/migrating-keiro-dsl-record-api-0.15.md) and
  [generated edition guide](docs/guides/adopting-keiro-dsl-idiomatic-v2.md).

### Other Changes

- **keiro**, **keiro-pgmq**, **keiro-ops**: the `keiro-test-support` dependency in
  the test-suite and benchmark stanzas now carries the lockstep bound. The
  `keiro-dsl` conformance suites are left unbounded, as they are for every
  internal dependency.
- **Repository**: `keiro-upgrade` gains the 0.14.0.0 → 0.15.0.0 migration edge
  for record-selector removal and explicit `idiomatic-v2` generated-Haskell
  adoption. It entails no upstream edge because the Kiroku, Keiki, and Shibuya
  cohorts are unchanged.

## 0.14.0.0 — 2026-08-21

### Breaking Changes

- **keiro**: `PublishOutcome` gains `PublishRejected`, `OutboxStatus` gains
  `OutboxRejected`, `OutboxRow` gains rejection audit fields, and
  `OutboxPublishSummary` gains `rejected`. Exhaustive matches and direct record
  construction must handle the new terminal outcome.
- **keiro**: `KeiroMetrics` gains the `outboxRejected` counter field. Direct record
  construction must initialize it; `newKeiroMetrics` users are unaffected.
- **keiro**, **keiro-pgmq**, **keiro-dsl**, **keiro-ops**: require the lockstep
  0.14.0.0 Keiro package family through PVP-compatible internal bounds.

### New Features

- **keiro-test-support** is now published to Hackage, starting at the shared
  version 0.14.0.0. It was previously repository-internal, which meant the
  `keiro`, `keiro-pgmq`, `keiro-ops`, and `keiro-dsl` test-suites could not be
  built from their Hackage tarballs at all. Its own dependencies gained PVP upper
  bounds and it ships a `LICENSE`.
- **keiro**, **keiro-migrations**, **keiro-ops**: add bounded terminal outbox
  rejection. Publishers return a validated stable code and optional detail; Keiro
  persists one conditional `rejected` transition, releases ordered successors,
  records an unlabelled counter, retains audit rows, and exposes them through operator
  table and JSON output.
- **keiro**: finalize all sent, rejected, failed, and skipped marks for one claimed
  batch atomically. Summaries count committed conditional updates, preserving the
  visible selected-versus-completed gap when stale-claim recovery wins a race.

### Other Changes

- **Repository**: `blueprints/keiro-upgrade/` gains the 0.13.0.0 → 0.14.0.0 edge,
  covering the new terminal outbox rejection constructors and record fields and
  the `0031` migration consumers must apply. It entails no upstream edge — this
  release absorbs no upstream breaking change.
- **keiro-dsl**: the `keiro-dsl-test` suite's `keiro-core` dependency, which
  shipped with no version bound, now carries the lockstep bound. Library
  consumers are unaffected.

## 0.13.0.0 — 2026-08-17

### Breaking Changes

- **keiro**, **keiro-pgmq**, **keiro-dsl**, **keiro-ops**: require the lockstep
  0.13.0.0 Keiro package family through PVP-compatible internal bounds.

- **keiro-core**, **keiro**, **keiro-migrations**, **keiro-ops**,
  **keiro-test-support**, **keiro-dsl**, and **jitsurei** now require
  `kiroku-store >=0.8 && <0.9`; migration consumers require
  `kiroku-store-migrations ^>=0.4.0.0`. `kiroku-store-migrations` 0.3.2.0 and
  0.3.2.1 are deprecated on Hackage.

- **keiro**: `kiroku-store` 0.8.0.0 types PostgreSQL's class-40
  transaction-rollback codes (`40001`, `40P01`) as a new `StoreError`
  constructor, `TransientTransactionFailure`, rather than as
  `UnexpectedServerError`. Exhaustive matches over `StoreError` need a new arm,
  and any consumer that matched `UnexpectedServerError "40001"` or
  `UnexpectedServerError "40P01"` must adopt the new constructor. Keiro
  classifies it as transient, so a serialization failure or deadlock now
  finalizes `AckRetry` on the process-manager and router workers where it
  previously halted them.

- **keiro-migrations**: Kiroku migration `0010`'s payload is corrected, which
  changes its checksum. A database that already applied `0010` under
  `kiroku-store-migrations` 0.3.2.x must have its ledger row re-baselined once,
  before the next `keiro-migrate up`, or every `up` and `verify` fails with
  `MigrationChecksumMismatch`. See `keiro-migrations/CHANGELOG.md` for which
  databases are affected and the fixup to run. This is the release that makes
  Keiro's migration plan apply on PostgreSQL 17: under 0.3.2.x, `0010` failed
  with SQLSTATE 42883 on every ordinary PostgreSQL 17 upgrade.

### New Features

- **Repository**: `blueprints/keiro-upgrade/` publishes Keiro's upgrade
  knowledge as a Seihou blueprint migration — one agent-guided edge per released
  version window that needs judgement work, run with
  `seihou agent migrate keiro-upgrade`. The first edge is 0.12.0.0 → 0.13.0.0,
  and it **entails** `kiroku-upgrade` 0.7.0.1 → 0.8.0.0, so a project that
  depends only on Keiro and has never heard of Kiroku still crosses Kiroku's
  edge — under Kiroku's own guidance, before Keiro's, and exactly once, because
  the receipt is filed under the entailed blueprint's identity. A project that
  also uses Kiroku directly therefore does not cross it twice, in either order.
  The blueprint declares a read-only version probe that reads what this
  project's Cabal build plan actually resolved, so `--to` need not be typed.
  Published through the new root `seihou-registry.dhall`; the entailed blueprint
  must be installed, and a run that cannot resolve it refuses rather than
  leaving a project half-migrated with no signal.

  Adding the edge is now a step in the release skill. The alternative has
  already failed: `migrate-keiro-stack` in `agent-seihou` describes "the current
  cohort" rather than a sequence of edges, nothing forced it forward at release
  time, and it still pins `kiroku-store` 0.3.1.0 against today's 0.8.0.0.

### Bug Fixes

- **keiro-migrations**: picks up Kiroku BUG-1. Migration `0010` no longer
  defaults `history_retention_leases.lease_id` to an unqualified `uuidv7()`,
  which resolved only through the `search_path` Kiroku's `0001` installs and so
  failed with SQLSTATE 42883 on every upgrade of a database already
  bootstrapped through `0009`. Keiro's own suites run on PostgreSQL 18 and
  never observed this; PostgreSQL 17 deployments did.

### Other Changes

- **Documentation**: the capability catalog in `docs/capabilities/` is
  reconciled against the published 0.12.0.0 package set — CAP-16
  (schema-aware operational console), CAP-17 (guarded external read-model
  contracts), and CAP-18 (typed domain command outcomes) are recorded, and the
  existing records' `since:` fields and package mappings are corrected.
  `docs/user/migrations.md` documents the ledger re-baselining procedure this
  release requires.

## 0.12.0.0 — 2026-08-14

### Breaking Changes

- **keiro**, **keiro-pgmq**, **keiro-dsl**, **keiro-ops**: require the
  lockstep 0.12.0.0 Keiro package family through PVP-compatible internal
  bounds. `keiro-ops` joins the public package set for the first time.
- **keiro**: `Keiro.Workflow.Awakeable` no longer exports deterministic
  generation-0 id derivation. Compatibility inspection moves to
  `Keiro.Workflow.Awakeable.Compatibility`; ordinary callers must retain the
  opaque `AwakeableId` returned by allocation.
- **keiro-dsl**: generated workflow runtimes replace the pure
  `awaitAwakeableId` coordinate helper with abstract `AwaitBinding` values and
  effectful `allocateDeclaredAwait` allocation.
- **keiro-dsl**: publishes Language 5 as the sole stable and default authoring contract;
  `currentStableLanguageVersion`, new skeletons, and standard new-service CI guidance now select
  version 5. Language 4 remains published and byte-compatible under explicit compatibility
  ownership, so existing Language-4 services may retain `--min-language 4` until an intentional
  migration.
- **keiro**: `Keiro.Workflow.Instance.claimInstance` now returns
  `ClaimOutcome` instead of `Bool`, distinguishing acquired, lease-held, paced,
  and unavailable outcomes. `ResumeSummary` adds `advanced`, `paced`, and
  `unregisteredNames`; direct record construction and exhaustive field
  handling must adopt the expanded resume-pass contract.
- **keiro-dsl**: candidate language 5 catalog-bound read models now reject
  read-model-local `table`/`schema` coordinates, treat observed `targets` as an
  unordered set, and require `backing = <target>` when that set has more than
  one member. `DiagnosticCode` gains `CatalogReadModelPhysicalOverride`,
  `CatalogReadModelBackingRequired`, and `CatalogReadModelBackingUnobserved`;
  exhaustive consumers must be extended. Regenerated grouped read-model
  harnesses import the generated `ProjectionCatalog`, assert real catalog and
  async-registration identities, and export `catalogFactsAgainst` for negative
  controls instead of emitting the vacuous `catalog-managed` fact.
- **keiro-dsl**: regenerate each mapped service once, reconcile the generated Cabal fragment with
  the new context `StructuralConformance` and `BehaviorSourceMap` modules, compile the runtime
  package, and run its generated service conformance target. Scaffold ledgers gain an additive
  `semantic-impact` baseline. This changes generated layout and evidence only; wire, fold,
  snapshot, and behavior-key identities remain stable.
- **keiro-core**, **keiro**, **keiro-migrations**, **keiro-ops**,
  **keiro-test-support**, **keiro-dsl**, and **jitsurei** now require
  `kiroku-store >=0.7 && <0.8`; migration consumers require
  `kiroku-store-migrations ^>=0.3.2.0`. In addition to the 0.5 checkpoint and
  0.6 visible-head surfaces, Kiroku 0.7 supplies the renewable history-retention
  lease used to protect schema-versioned replay and cutover.
- **keiro-dsl**: candidate language 5 extends the exported semantic graph with
  projection target, rebuild group, and projection owner nodes and adds catalog
  bindings to `ReadModelNode`. `DiagnosticCode` gains the corresponding
  validation and evolution codes, including distinct target-dependency and
  handler-order changes; exhaustive consumers must be extended. Languages 1–4
  retain their published parse and runtime meaning.

### New Features

- **keiro**, **keiro-ops**: add bounded, group-fenced targeted stream
  reprojection against the exact serving revision, with preview/force operator
  workflows, dedup backfill, verification, and explicit admission limits.
- **keiro**, **keiro-migrations**, **keiro-dsl**, **keiro-ops**: add versioned
  external-read contracts, guarded `keiro_read` SQL surfaces, Language 5
  declarations and generated bindings, and dependency-aware inspection and
  retirement operations.
- **keiro**, **keiro-migrations**: publish the frozen owner-rights
  `keiro_read.projection_group_status_v1` contract with typed Haskell accessors. It
  separates read/write availability and serving revision/epoch/checkpoint progress from
  active candidate revision/progress, while catalog registration and adoption reconcile
  cursor authority without granting readers private-schema access.
- **keiro**: add online schema-versioned projection rebuilds. Catalog revisions bind
  application provisioners, schema evidence, physical-target-parametric live/replay
  handlers, verification, and canonical promotion-object names. Keiro persists target
  generations and serving epochs, keeps V1 readable and writable during converging V2
  replay, protects history with a renewable Kiroku lease, reconciles async dedup and
  checkpoints, and atomically promotes every target under one bounded lock phase.
- **keiro**: add restricted exact-shape cloning plus dependency-aware retired-generation
  preview/drop. Unsupported PostgreSQL features return typed clone findings; destructive
  drop refuses active runs, compatible read contracts, and ordinary database dependencies.
- **keiro-ops**: add embedded `rebuild versioned start|status|resume|abandon`, read-only
  `rebuild retired`, and preview/`--force` `rebuild drop-retired`, with versioned JSON
  envelopes backed by `ProjectionCatalogOperations`.
- **jitsurei**: make the order-reporting V1/V2 revision bridge executable. Its database
  test replays into an incompatible `state`-based schema beside live V1, atomically
  promotes three targets, writes through V2, and retains three V1 generations.
- **keiro-dsl**: candidate Language 5 projection revisions generate typed application
  holes for transaction-local provisioning, validation, revision-aware live/replay SQL,
  and verification while preserving published Languages 1–4.

- **keiro-ops**: `wf resume-once` reports `advanced`, `paced`, and sorted
  `unregistered_names` in JSON and corresponding human columns, making a
  blocked bounded drain actionable.
- **keiro**: make absent subscription checkpoints explicit catalog identity.
  `SubscriptionDeclaration`, inventory, async registration, fingerprints, and
  operator JSON carry `FromBeginning`, `FromCurrentHead`, or `FailIfMissing`.
  Validation rejects future-only initialization for a replayable owner that
  clears its target before replay.
- **keiro**: replace private Kiroku checkpoint updates during rebuild with the
  public reset transaction. Group rebuild reports exact persisted member keys
  and rolls back its fence, target preparation, dedup deletion, and matched
  resets if any declared subscription has no durable member.

- **keiro**: add typed domain command outcomes for handwritten aggregates.
  `DomainCommandHandler` classifies an exact selected silent edge as typed
  rejection or no-op, while accepted results retain the exact non-empty event
  batch and ordinary persistence metadata. Parallel SQL, projection, catalog,
  router, and process-manager APIs preserve retry/atomicity behavior; workers
  acknowledge typed silent decisions normally and drop handled payloads through
  strict summaries. Telemetry uses only the bounded `accepted`, `rejected`, and
  `no_op` dimension. Existing command/coordinator APIs remain unchanged.
- **jitsurei**: demonstrate exhaustive accepted/rejected/no-op handling with
  the order aggregate. Paid cancellation is a typed rejection, repeated
  cancellation is a typed no-op, and the database-backed example proves only
  accepted events invoke its inline projection.
- **keiro-dsl**: make mapped regeneration semantically local. Aggregate harnesses now follow only
  checked command, private-event, register, workqueue, read-model query, and
  aggregate-derived projection reachability, while one service structural
  module owns declaration-wide laws. Scaffold and diff reports distinguish
  checked semantic consumers from generated bytes; source movement is isolated
  to `BehaviorSourceMap`. Public contracts and heterogeneous category/all
  projection sources remain explicit unsupported boundaries rather than
  inferred consumers.
- **keiro-dsl**: qualify candidate language 5's complete mapped consumer surface
  with one compiled event/queue/query/projection service, exact single/workspace
  locality under unrelated growth, and byte-restoring mutations for every
  semantic authority. Adoption guidance separates event upcasting, queue drains
  or transitional codecs, query caller recompilation, projection review/rebuild,
  snapshot hydration, and application-owned SQL migration.
- **keiro-dsl**: generate one context `BehaviorSourceMap` that resolves frozen behavior keys to
  exact current file, line, and column. Aggregate behavior contracts and fresh create-once witness
  comments no longer embed volatile lines; source movement changes the map while failures and
  `behavior-obligations` still report the current exact position.

- **keiro**: replace the private subscription-checkpoint read with Kiroku's
  public one-statement durable inventory. The inventory's authoritative append
  counter remains available for operator reporting, while consistency waits
  and telemetry use the newest visible event. Add the preferred
  `recordProjectionGlobalPositionDistance` API and
  `keiro.projection.global_position_distance` gauge; the historical lag API and
  gauge remain a deprecated 0.11 compatibility alias with the same
  position-unit value.
- **keiro-ops**: add read-only `stream subscriptions` and
  `projection position --subscription NAME` commands. They preserve durable
  consumer-group member rows, report both the authoritative `store_position`
  and reachable `visible_store_head`, and compute the derived
  `global_position_distance` from the visible head rather than claiming an
  event count.
- **keiro**: add `Keiro.Projection.Catalog`, a pure typed projection inventory
  that separates query models, physical targets, atomic rebuild groups, and
  ordered projection owners. Validation accumulates stable multi-site
  diagnostics and produces typed inline views, heterogeneous registration and
  replay metadata, deterministic inventory rendering, and SHA-256
  fingerprints. Reset policy is independent from replay policy, prior-inventory
  removal comparison remains a separate gate, and legacy read-model/projection
  values have explicit unmanaged compatibility wrappers.
- **keiro**: make catalog rebuild groups the durable lifecycle and writer-fence
  unit. Catalog registration persists group fingerprints and query bindings;
  `beginGroupRebuild` atomically fences the group, clears all declared
  clear-before-replay tables with one foreign-key-compatible `TRUNCATE`,
  preserves reconcile targets, and derives async dedup/checkpoint resets from
  the catalog. `runCommandWithCatalogProjections` and
  `applyAsyncProjectionFromCatalog` use the same sorted group locks and return
  typed fenced outcomes without committing append, dedup, or target writes.
  Existing single-read-model rebuild functions remain as an unmanaged bridge.
- **keiro**: add the catalog history runner and native migration 0023. Rebuilds
  capture an immutable Kiroku head, k-way merge category history in global
  order, commit target writes with per-source and per-adapter progress, resume
  only an exact `keiro/projection-replay/v1` contract, persist structured
  failure/verification evidence, and atomically promote only after complete
  source exhaustion, adapter participation, and catalog verification. New
  rebuild metrics cover starts, resumes, committed pages/events, failures,
  promotions, and page duration.
- **keiro**: add `Keiro.Projection.Catalog.Operations`, an operator-neutral
  adapter with versioned JSON inventory, pure and registered-state preview,
  and start/inspect/resume/abandon actions that accept no caller-supplied fleet
  lists. Catalog abandonment now records durable group and run failure evidence.
- **jitsurei**: adopt one validated order projection catalog for managed inline
  and async application, startup registration, query binding, and a normalized
  clear/preserve rebuild. The executable test proves verification failure keeps
  appends fenced, application repair resumes the same run, a no-history
  brownfield root survives, derived targets rebuild, and replay suppresses a
  live-only side effect.
- **keiro-dsl**: register unreleased candidate language 5 with checked physical
  targets, atomic rebuild groups, projection ownership/order, typed aggregate
  or category sources, independent reset/replay policies, and query-model
  bindings. Scaffolding emits one validated context catalog with typed live
  views, catalog-derived registration and rebuild functions, aggregate-codec
  replay adapters, and create-once live/replay/category/idempotency holes.
  Diff, replay-impact JSON, scaffold ledgers, and workspace records carry the
  same catalog identities. A dedicated compiled conformance service exercises
  inline multi-target, async, clear, and preserve paths. Language 5 is amended
  in place until publication; no language 6 contract is allocated.

### Bug Fixes

- **keiro**: `Keiro.version` is now derived from Cabal's generated package
  metadata, eliminating the stale hand-maintained literal.
- **jitsurei**: the durable order-fulfillment example now publishes the opaque
  `AwakeableId` returned by allocation through an idempotent application
  callback, signals that exact id, and fails closed unless the parent and child
  complete and remain terminal after restart. Its PostgreSQL regression covers
  retry in the publication action-to-journal crash window.
- **keiro**: awakeable cancellation and suspension now arbitrate under the same
  awaited-step advisory lock. A stale suspend write observes a terminal
  awakeable row and leaves its owner running, so cancellation can no longer
  strand an exact-discovery workflow as permanently invisible suspended work.
- **keiro**: bounded resume drains now continue on durable `advanced` work,
  rather than the repeatedly discoverable pool size. Paced retries,
  unregistered workflow names, foreign leases, and transient errors stop and
  report honestly instead of making a drain-until-zero loop spin forever.
- **keiro**: Strong and `WaitForHead EntireVisibleLog` read-model queries now
  target the newest visible event instead of Kiroku's authoritative append
  counter, so a caught-up query no longer times out after workflow garbage
  collection hard-deletes the newest journal events. Projection position
  distance uses the same reachable head and returns zero when no visible work
  remains.

### Other Changes

- All six published source distributions now carry their BSD-3-Clause license
  file explicitly.
- **keiro-dsl**: refreshes the checked-in conformance corpus provenance from
  0.11.0.0 to 0.12.0.0; regeneration is otherwise byte-identical.
## [0.11.0.0] - 2026-08-05

### Breaking Changes

- **keiro-dsl**: scaffold sidecars now use role-bearing names:
  `keiro-dsl-scaffold-record.<context>.txt` becomes
  `keiro-dsl-ledger.context.<context>.txt`, the workspace form becomes
  `keiro-dsl-ledger.workspace.<service>.txt`, the conformance record becomes
  `keiro-dsl-conformance-ledger.txt`, and both generated `keiro-dsl-manifest.*`
  files become explicit `keiro-dsl-cabal-fragment.context.*` or
  `.workspace.*` files. An existing old-name tree now refuses without writing;
  review the listed moves and rerun `scaffold --apply-name-migrations` to rename
  them losslessly or preserve duplicate old files under
  `.keiro-dsl-name-migrations/sidecar-v1/`.
- **keiro-dsl**: `Refusal` gains `SidecarMigrationRequired` and
  `SidecarMigrationRefusal`, while `ScaffoldReport` and
  `WorkspaceScaffoldReport` gain their applied-sidecar-move fields; exhaustive
  consumers must be extended. The renamed conformance ledger also moves from
  whitespace rows to the versioned `keiro-dsl conformance ledger v1` format
  with typed JSON file rows. Its parser now ignores unknown row kinds and JSON
  keys while retaining service-key, malformed-record, unsafe-path, and
  case-folded duplicate-path refusals; legacy conformance records are converted
  only by the explicit name-migration apply path.
- **keiro-core**, **keiro**, and **keiro-dsl** now require
  `keiki >=0.9 && <0.10`; **keiro** also requires
  `keiki-codec-json >=0.9 && <0.10`. Keiki 0.9 seals `InCtor` and `WireCtor`
  construction behind read-only patterns: manual constructors must use
  `unavailableInCtor` / `unavailableWireCtor`, while constructors that need
  trusted structural evidence must use Keiki's Generic or Template Haskell
  producers. Keiro's generated aggregates already use the trusted TH path.
- Keiki 0.9 classifies replay head identity structurally and can suppress a
  default inversion-ambiguity warning when exact integral register/literal
  constraints prove the candidates disjoint. Consequently,
  `validateEventStream`, `mkEventStream`, generated validation harnesses, and
  consumers that inspect Keiki warnings may report a different conservative
  warning set after recompilation. Runtime event execution and the
  `keiki-codec-json` wire format are unchanged.
- **keiro-dsl**: generated Haskell now uses one checked UpperCamelCase/lowerCamelCase
  naming edition. Compound module and create-once paths move (for example,
  `Service_oncall` → `ServiceOncall`), and public diagnostic, refusal, report, and
  additive scaffold-history surfaces expose normalization, collision, and migration
  evidence.
- **keiro-dsl**: `DiagnosticCode` gains `FieldWireKeyCollision`,
  `FieldWireKeyInvalid`, and `EvtFieldWireKeyChanged`; exhaustive matches must be
  extended.
- **keiro-dsl**: `DiagnosticCode` appends `LanguageVersionBelowMinimum` and now
  derives `Ord`, `Enum`, and `Bounded`; exhaustive matches must be extended. `check`,
  `scaffold`, and the working-tree side of `diff` now add a stderr language-contract
  notice for compatibility-only sources, which changes exact-stderr consumers.
- **keiro-dsl**: `DiagnosticCode` appends `AggregateEmpty`, `ContractEmpty`,
  `GeneratedPathCollision`, `GeneratedImportCycle`, `BehaviorDerivationInvalid`,
  `ConformanceFactKeyCollision`, and `GeneratedPlanningInvariantViolation`;
  exhaustive matches must be extended. Specs that scaffold already could not lower
  now fail earlier during `check`.
- **keiro-dsl**: `DiagnosticCode` appends thirteen accepted-surface warning and
  language-4 error codes, including process/router resolution, bounded windows,
  queue payload types, derived IDs, projection/outbox fields, and the distinct
  `RouterBenignInversion`; exhaustive matches must be extended. The never-emitted
  `DuplicateUpcasterSource`, `IdentHaskellKeyword`, `IdentNotConstructorSafe`, and
  `MappedGuardUnsupported` constructors are removed.
- **keiro-dsl**: `IdExpr` gains the parsed `ideField`, and `ScaffoldReport` gains
  `reportInertNodes`; callers constructing or exhaustively matching these exported
  records must be updated.

### New Features

- **keiro-dsl**: `scaffold --apply-name-migrations` performs an explicit,
  backup-backed and digest-journaled source move with token-aware Haskell module
  rewriting and crash recovery. Generated-only renames are consumer-build advisories;
  external and replay identities remain unchanged.
- **keiro-dsl**: language 4 direct aggregate and integration-contract fields may
  declare independent `haskell <selector>` and `as "<wire-key>"` aliases. Records
  use selectors, codecs and goldens use wire keys, and `fields(Command)` copies the
  resolved three-namespace identity.
- **keiro-dsl**: `check --min-language N` enforces a released language floor, while
  `--deny-warnings` and repeatable/comma-separated `--deny CODE` make warnings
  CI-failing without changing their severity. `check --report-out` writes the
  append-only `keiro-dsl/check-report/1` source/workspace schema through the new
  `Keiro.Dsl.CheckReport` module.
- **keiro-dsl**: language 4 now resolves every internally decidable process,
  router, projection, publisher, queue, pgmq source-key, read-model identity, and
  timer-ID surface, and rejects duration values that cannot fit the runtime `Int`
  seconds representation. Released languages 1–3 keep their prior acceptance.

### Other Changes

- **keiro-dsl**: generated behavior contracts and harnesses now carry complete
  signatures, annotated behavior cells, named sample constants, runtime-backed
  read-model facts, evidence-rich failures, and usage-conditional imports. The
  `keiro/behavior-conformance/1` JSON failure object adds the append-only
  `subject` field. The conformance corpus was regenerated under `-Wall` and now
  has a clean-tree regeneration policy gate; consumers should re-scaffold and
  recompile. Behavior keys, wire data, shape hashes, fold identity, and replay
  semantics are unchanged.
- **keiro-dsl**: adds record-derived conformance-corpus regeneration and golden
  acceptance tooling. The driver replays the public CLI without forced overwrites,
  preserves create-once files, checks record/disk and Cabal/disk consistency, and
  reports every resulting Git diff for review.
- The development project pins `mori://shinzui/keiki/repos/keiki` at the commit
  behind `v0.9.0.0` for both `keiki` and `keiki-codec-json` until the coordinated
  0.9 packages are published to Hackage.
- **keiro-dsl**: language 4 now selects syntax profile 3 for field aliases. The
  generated occurrence reserved set narrows to the 23 words GHC actually rejects;
  previously refused contextual identifiers such as `family`, `via`, and
  `qualified` now check and compile.
- **keiro-dsl**: generated aggregate conformance now uses one source-wide transition
  layout. Replay-only initial edges remain available to detailed replay witnesses but
  no longer emit live acceptance helpers; predicate verification, behavior attribution,
  and Keiki runtime edges share the same cumulative outgoing index. Residual duplicate
  generated declarations are refused before any scaffold write.
- **keiro-dsl**: source and workspace checking and both scaffold planners now share
  one pure gate order: fold surface, lowering, module construction, conformance-package
  planning, then module-plan refusals. Workspace planning therefore reports a lowering
  refusal before a simultaneous facade-key refusal. Valid generated output is unchanged.
- **keiro-dsl**: accepted but inert intake flags, emit derivations, optional queue
  markers, and inline subscriptions now warn; scaffold reports list emit, pgmq
  dispatch, and operation nodes that contribute no modules. Timer dead-letter text,
  pgmq fanout functions, and pgmq top-level dedupe keys are explicitly
  descriptive-only. Existing valid generated output remains byte-identical.

## 0.10.0.0 — 2026-08-03

All published packages move to 0.10.0.0 together. The cycle is entirely
`keiro-dsl` work: generated Haskell gains an explicit, checked compilation
contract, consumer-owned types are imported idiomatically instead of being
flattened into module-qualified text, and a configured service now scaffolds a
runnable conformance package behind one runtime-owned facade.
`keiro-core`, `keiro`, `keiro-pgmq`, and `keiro-migrations` have no source
changes; they move only to keep the set on one version.

### Breaking Changes

- **keiro-dsl**: `Keiro.Dsl.AggregateType` replaced `aggregateHaskellType` and
  `aggregateImports` with the typed `AggregateHaskellSource` surface
  (`aggregateConsumerHaskellSource`, `aggregateSourceReferences`,
  `aggregateSourceStaticImports`, `renderAggregateHaskellSource`).
- **keiro-dsl**: `Refusal` gained `DuplicateConformanceFactKeys` and
  `ConformancePackageRefusal`; `ScaffoldReport` gained
  `reportConformancePackage`; `WorkspaceManifest` gained `wmfRuntimePackage`
  and `wmfRuntimePackageLoc`.
- **keiro-dsl**: the generated build manifest now emits the complete Cabal
  fragment, including `default-language`, `default-extensions`, and an
  `exposed-modules` block for the conformance facade. Consumers must repaste
  the fragment.

### New Features

- **keiro-dsl**: a configured service generates at most one local conformance
  package, whose runner imports a single generated
  `<Generated prefix>.Conformance` facade compiled in the consumer's runtime
  package (ADR 20).
- **keiro-dsl**: the runtime Cabal package is explicit build metadata — an
  optional `runtime-package <cabal-name>` workspace clause and a
  `scaffold --runtime-package PACKAGE` override, validated against Cabal's
  package-name grammar and never inferred. New modules
  `Keiro.Dsl.RuntimePackage`, `Keiro.Dsl.ServiceHarness`, and
  `Keiro.Dsl.ConformancePackage`.
- **keiro-dsl**: generated Haskell has an explicit language contract — the
  manifest owns the `GHC2024` + `OverloadedStrings` baseline while
  overwriteable modules declare specialized pragmas locally, only when needed,
  from a closed checked set (ADR 19).

### Other Changes

- **keiro-dsl**: generated event codecs derive one named event-type allow-list
  per aggregate and render unknown-event diagnostics from that same value, so
  the diagnostic text cannot drift from the accepted set.
- **keiro-dsl**: generated structural record fields and union payloads now use
  minimal precedence-correct parentheses without changing schema or wire
  semantics.
- **keiro-dsl**: generated Haskell plans consumer-owned imports once per
  module. Unique type names use explicit unqualified imports; collisions,
  external values, constructors, generated shapes, and binding APIs use
  deterministic short qualified aliases. Imports are merged, deduplicated,
  and sorted without changing semantic identities or create-once ownership.

## 0.9.0.0 — 2026-08-02

All published packages move to 0.9.0.0 together. The cycle designates
`language keiro-dsl 4` as the sole stable authoring contract, closes the
accepted-but-unenforced spec surfaces behind check-time diagnostics, and
tightens the generated runtime API. The whole set also moves to the Keiki 0.8
line.

### Breaking Changes

- **keiro-core**, **keiro**, **keiro-dsl**: require `keiki >=0.8 && <0.9` (and
  `keiki-codec-json >=0.8 && <0.9` in `keiro`), replacing the `>=0.7 && <0.8`
  bounds. Consumers must solve for the same Keiki major; verification results
  and rendering may differ from the 0.7 line.
- **keiro-dsl**: aggregate fold fingerprints widen from 16-hex-digit
  FNV-1a-64 to 32-lowercase-hex-digit FNV-1a-128, intentionally invalidating
  snapshots created with the earlier discriminator. Generated transducers must
  be refreshed; unrelated read-model, mapped-wire, and behavior-key 64-bit
  identities do not move.
- **keiro-dsl**: aggregate fold, diff, replay-impact, and workspace-diff
  service APIs now return `Either FoldSurfaceError`; scaffold planning refuses
  the same error before module generation. The misleading `Spec`-only
  `aggregateFoldFingerprint`, `aggregateFoldSurface`, `diffSpecs`,
  `replayImpact`, `nominalEqualityContract`, `nominalEqualityIdentity`, and
  `nominalEqualityIdentities` legacy/version-1 wrappers are removed. Callers
  must retain and pass a `CheckedService` (or explicitly construct one with
  `legacyCheckedService`).
- **keiro-dsl**: `DiagnosticCode` gains append-only constructors for contract
  TypeID admission and for closed policy, numeric, duplicate, identity,
  external-name, intake-coupling, topic-alias, and wire-clause validation;
  `RolloutConstraint` gains `RolloutProducerFirst`. Exhaustive matches must be
  extended.
- **keiro-dsl**: removes the unreachable exported grammar types `Derivation`,
  `DerivStrategy`, `Disposition`, `DispAction`, `EnvelopeBinding`, and
  `EnvelopeLayer`, which no parser, renderer, validator, or generator ever
  constructed.
- **keiro-dsl**: generated runtime surfaces close over `Text`. Workqueue
  `jobOutcomeFor` takes a queue-named closed outcome sum; inbox generation
  exposes closed outcome and detailed disposition sums; aggregate stream
  categories are fixed to their generated event-stream phantom (`PMCommand`
  and router consumers use the new `<aggregate>CommandCategory`); and
  `workflowFacts` becomes the generated `WorkflowFacts` record.
- **keiro-dsl**: structural projection witnesses are renamed from hex-mangled
  identifiers to deterministic owner-and-JSON-pointer names. Re-scaffold and
  update hand-owned imports; witness values and semantics are unchanged.

### New Features

- **keiro-dsl**: adds `language keiro-dsl 4` (syntax profile 2,
  `keiro-dsl/runtime-semantics/3`) and designates it the sole stable authoring
  contract. `inspect` reports language 4 as `stable` and 1–3 as
  `compatibility-only`; every `new <kind>` skeleton starts at language 4.
  Historical and unversioned sources keep their released semantics and are
  never silently upgraded.
- **keiro-dsl**: closes accepted-but-unenforced service surfaces. Values that
  cannot lower to working generated code are rejected under every language
  version; language 4 additionally enforces numeric floors, duplicate and
  shadowing rules, stable runtime identity uniqueness, Kafka and PostgreSQL
  naming, intake envelope and schema coupling, contract topic aliases, and the
  aggregate wire convention.
- **keiro-dsl**: language-4 public contract fields declared `typeid "inc"`
  scaffold as `KindID "inc"`, with field-path-aware decoders enforcing Keiro's
  frozen TypeID-v7 admission policy. Diffing an unchanged such field from
  language 3 to 4 emits `ContractTypeIdDomainChanged` with producer-first and
  drain-required rollout.
- **keiro-dsl**: runtime semantics is selected by private monotone capability
  profiles rather than consumer-maintained identifier lists. Fold identity and
  replay transition comparison use a total frozen canonical encoder
  independent of presentation pretty-printing, and replay pairing of
  guard-disambiguated sibling transitions is declaration-order invariant.
- **keiro-dsl**: adds service-aware `scaffoldContractForService`,
  `manifestDependenciesForService`, and `renderManifestForService`; exports
  generated contract topic constants; reports the rejected value, complete
  expected set, and Aeson field path from generated decoders; and stamps
  package version, effective language version, and node origin into the
  generated provenance banner.
- **keiro-core**: adds `parseKindIdV7Text` and `parseKindIdV7Value` to
  `Keiro.Codec.IdDomain`, constructing a prefix-indexed `KindID` only after the
  frozen TypeID-v7 policy succeeds and preserving the owning JSON field path on
  failure.
- **keiro**: `Keiro.Inbox.Types` re-exports `RetryDelay` from
  `Shibuya.Core.Ack`, so generated inbox dispositions carrying retry delays
  need only the `keiro` import.

### Other Changes

- **keiro-dsl**: moves the primary conformance baseline to language 4 — 226
  stable fixtures and 30 stable-primary compiled suites enforced against 14
  named source exceptions, two compatibility suites, and one version-independent
  suite. `keiro-dsl-conformance-contract` owns the typed TypeID contract proof,
  the permissive target is renamed `keiro-dsl-conformance-contract-v1-compat`,
  and the redundant `keiro-dsl-conformance-contract-typeid` target is removed.
- **keiro-pgmq**, **keiro-migrations**: no user-facing changes beyond the
  lockstep version and `keiro-core ^>=0.9.0.0` bound.

## 0.8.0.0 — 2026-08-01

All published packages move to 0.8.0.0 together. The cycle is entirely `keiro-dsl`: the `.keiro`
grammar is split into internal concern modules behind the stable `Keiro.Dsl.Parser` facade, a new
located surface frontend is published as an advanced API, and the released-language registry now
selects syntax profiles and runtime-semantics identities explicitly rather than inheriting them from
numeric version ordering. `keiro-core`, `keiro`, `keiro-pgmq`, and `keiro-migrations` are unchanged
and move with the set.

### Breaking Changes

- **keiro-dsl**: `LanguageDefinition` gains `definitionSyntaxProfile` and
  `definitionRuntimeSemantics`. It is exported as `LanguageDefinition (..)`, so positional
  construction and non-wildcard record patterns no longer compile. `definitionBodyParser` remains as
  a compatibility projection but no longer drives parser dispatch.

### New Features

- **keiro-dsl**: publishes `Keiro.Dsl.Source`, `Keiro.Dsl.Syntax`, and `Keiro.Dsl.Frontend`.
  Source-aware tooling can parse an ordered, located `SurfaceSource`, inspect exact half-open spans,
  and lower explicitly to the existing `ParsedSource`/`Spec` semantic boundary.
- **keiro-dsl**: structured frontend failures carry source-selection, body-parsing, and lowering
  phases; stable codes; exact primary spans; messages; expected items; and supported-version
  metadata. Megaparsec types remain internal.
- **keiro-dsl**: adds `syntaxProfileIdentifier`, `syntaxProfileSupportsFeature`,
  `languageVersionsSupportingFeature`, and `sourceLanguageDiagnosticMessage` to
  `Keiro.Dsl.LanguageVersion`.

### Other Changes

- **keiro-dsl**: organizes the `.keiro` grammar into internal concern modules behind the stable
  `Keiro.Dsl.Parser` compatibility facade. CLI and workspace members still parse once through that
  facade; semantic checking, scaffolding, diffing, fingerprints, and replay consume only lowered
  semantic values.
- **keiro-dsl**: every released registry entry now selects an immutable syntax profile and
  runtime-semantics identity. Version 3 deliberately reuses version 2's syntax profile; adding a
  future version no longer inherits syntax or runtime behavior from numeric ordering.
- **keiro-dsl**: `parseSource`, `parseSpec`, `parseSpecText`, their rendered diagnostics, the
  complete 0.7 acceptance matrix, and generated Haskell bytes are unchanged. Canonical pretty
  printing remains non-lossless: the located surface layer does not retain comments or whitespace.
- **keiro-core**, **keiro**, **keiro-pgmq**, **keiro-migrations**: no changes; version moves with
  the set. Internal `keiro-core` bounds bumped to `^>=0.8.0.0` in lockstep.

## 0.7.0.0 — 2026-08-01

All published packages move to 0.7.0.0 together. The cycle is again dominated by
`keiro-dsl`, which lands language version 3 and an enforced TypeID-v7 identifier
domain, one deterministic owner for every generated service-level nominal, a
retained semantic-contract boundary, and complete finite behavior conformance.
`keiro-core` gains the published identifier-domain contract those generators
target; `keiro`, `keiro-pgmq`, and `keiro-migrations` move with the set.

### Breaking Changes

- **keiro-dsl**: language version 3 makes each generated prefix-bearing ID
  abstract. Import `parseX`, `mkX`, and `xText` from
  `Generated.<Context>.Nominals`; the raw constructor and
  `unsafeXFromLegacyText` live only in the generated internal replay module.
  Version 1, version 2, and legacy-unversioned generated output retain their
  released constructor and decoder behavior.

- **keiro-dsl**: generated service-level IDs and enums now live in one
  context-level `Generated.<Context>.Nominals` module instead of being
  redeclared in every aggregate `Domain`. Hand-owned modules that construct
  these values must import the constructors from `Nominals` explicitly.
  Re-scaffolding overwrites only generated files; event wire bytes and canonical
  nominal identities are unchanged.

- **keiro-dsl**: `DiagnosticCode` gains the append-only
  `IdDomainContractChanged` constructor alongside those listed below.
  Exhaustive matches must classify the new command/public-codec, replay,
  snapshot, persisted-identity, and consumer-build vector.

- **keiro-core**, **keiro**, **keiro-dsl**: require Keiki 0.7
  (`keiki >=0.7 && <0.8`, and `keiki-codec-json >=0.7 && <0.8` where used).
  Keiki now classifies a predicate that crosses a one-way generated projection
  conservatively: symbolic verification may return `UnverifiedOpaque` where an
  earlier release reported a verified result. Runtime command execution and
  replay behavior are unchanged. Consumers that require a proof-strength
  `Verified*` result must provide an exact projection with its reverse witness;
  conformance tooling must preserve the unverified classification instead of
  relabelling it as source-proved.

- **keiro-dsl**: `DiagnosticCode` gains the append-only
  `EventOutputCommandMismatch` and `AggregateEventlessStateChange`
  constructors. Exhaustive matches must be extended. Version-2 transitions
  that change vertex or registers without emitting an event are now rejected;
  an empty accepted edge is legal only as a true no-op.

- **keiro-dsl**: requires `keiro-core ^>=0.7.0.0`. The 0.6.0.0 library
  dependency on `keiro-core` carried no version constraint; the bound is now
  explicit and moves in lockstep with the set.

### New Features

- **keiro-core**: adds the public `Keiro.Codec.IdDomain` module — the frozen
  `keiro-dsl/id-domain/typeid-v7/1` runtime contract for prefix-bearing
  identifiers. Admission requires canonical lowercase TypeID-v7 text, the
  declared prefix and one underscore, a 26-character Crockford suffix, and
  UUIDv7 version/variant bits; `idDomainTextPattern` yields the matching exact
  Keiki projection domain. **keiro** re-exports the module, so generated
  version-3 bindings keep a single direct `keiro` dependency.
- **keiro-dsl**: adds `language keiro-dsl 3`, selecting
  `keiro-dsl/runtime-semantics/2`, with prefix-bearing IDs on the enforced
  `keiro-dsl/id-domain/typeid-v7/1` contract. Generated and consumer-bound v3
  IDs validate before binding conversion, current JSON decoding, literals, and
  scaffold samples. Historical generated-event decoding retains an explicitly
  named internal legacy constructor, while the same malformed text is rejected
  at current command/public decoding with its JSON field path. Domain adoption
  emits `IdDomainContractChanged`: old history remains readable, old snapshots
  miss, public consumers break, consumer builds are advisory, and rollout is
  producer-last.
- **keiro-dsl**: plans one deterministic Haskell owner for every generated
  service-level ID and enum across single-file and multi-file services.
  Aggregate rings import only their resolved uses, unused declarations are not
  imported into unrelated domains, and member reordering or ownership moves
  leave generated nominal type identity unchanged.
- **keiro-dsl**: adds the public `CheckedService`/`EffectiveLanguageContract`
  semantic boundary. Single-source and workspace CLI routes retain the selected
  contract through validation, scaffold and harness planning, generated fold
  fingerprints, diff, replay-impact analysis, inspection JSON, and additive
  scaffold-record rows. `Spec`-only APIs remain explicit legacy/version-1
  compatibility wrappers, and grammar-only v1/v2 differences preserve generated
  and fold bytes.
- **keiro-dsl**: supports type-safe same-declaration ID and enum equality in
  generated aggregate guards. Consumer `KindID` IDs and finite enums use exact
  Keiki 0.7 projection domains with reconstructible models; legacy generated
  `Text`-backed IDs execute concretely but remain conservatively unverified
  until their construction domain is enforced. Cross-declaration,
  nominal-to-`Text`, and unqualified enum comparisons fail during checking.
- **keiro-dsl**: generates version-2 `fields(Command)` event values directly
  from a checked total identity mapping. Direct, aliased-wire, optional,
  nominal, `Time`, `Natural`, and structural fields no longer pass through a
  create-once identity-copy output hook. Explicit event fields remain
  hand-owned, while obsolete generated-identity functions are reported and
  cannot affect runtime execution.
- **keiro-dsl**: adds complete finite aggregate behavior accounting.
  `behavior-obligations FILE --format=text|json` inventories every live
  transition from a live-reachable state, every reachable rejection cell, and
  every replay-only transition for single specs and workspaces. Additive
  scaffold records retain stable semantic keys and owning members without
  claiming consumer fill status.
- **keiro-dsl**: generates a typed `BehaviorContract` and create-once
  `BehaviorHoles` witness list per version-2 aggregate. The compiled
  `keiro/behavior-conformance/1` report reconciles required, filled, pending,
  missing, duplicate, stale, failed, verified, and unverified keys; exact
  Keiki 0.7 edge attribution, codec-crossing replay, event values, final vertex,
  and every register are checked. Completeness fails by default, while honest
  Hole/unknown proof surfaces are separately gateable with
  `--fail-on-unverified`.

### Bug Fixes

- **keiro-dsl**: parses the optional `language keiro-dsl N` preamble only after
  leading trivia and before `context`. Nested `language` fields and declarations
  no longer look like misplaced or duplicate preambles, and version-2 feature
  gates now arise from their grammar productions instead of raw source
  substrings. Comments, strings, wire keys, and legal identifiers containing
  `using`, `Integer`, `implementation hole`, `reg.`, or `cmd.` remain inert.

## 0.6.0.0 — 2026-07-31

All published packages move to 0.6.0.0 together. The cycle is dominated by
`keiro-dsl`, which gains an explicit source-language contract, nominal consumer
bindings, and authoritative scalar aggregate expressions. `keiro-core` and
`keiro` gain the nominal codec surface and move to Keiki 0.6; `keiro-pgmq` and
`keiro-migrations` are released with the set.

### Breaking Changes

- **keiro-core**, **keiro**: require the exact-`Integer` / total-`Natural`
  Keiki releases (`keiki >=0.6 && <0.7`, `keiki-codec-json >=0.6 && <0.7`),
  replacing the previous `>=0.4 && <0.5` bounds.
- **keiro**, **keiro-pgmq**: the internal `keiro-core` bound moves to
  `^>=0.6.0.0`.
- **keiro-dsl**: `DiagnosticCode` gains the aggregate-type codes
  (`AggregateTypeUnknown`, `AggregateTypeUnsupportedAtUse`,
  `AggregateRegisterInitialInvalid`, `AggregateGuardTypeMismatch`,
  `AggregateGuardCapabilityUnsupported`), the source-language codes
  (`WorkspaceLanguageVersionMismatch`, `SourceLanguageDeclarationChanged`), the
  nominal check and diff codes, and the scalar-expression codes. The additions
  are append-only, but exhaustive matches must be extended.
- **keiro-dsl**: the public expression AST gains located arithmetic, scalar
  literals, explicit roots/paths, and transition implementation ownership;
  aggregate command/event fields use the located `AggregateField` type and
  aggregate register types use `TypeExpr` instead of a raw `Name`. Exhaustive
  matches over `Expr`, `TypeExpr`, or transition implementation must be
  extended.

### New Features

- **keiro-core**: adds the public total `Keiro.Codec.Nominal` binding and
  fixture API that generated nominal consumer codecs are checked against;
  **keiro** re-exports it so generated consumers keep a single direct
  dependency.
- **keiro-dsl**: adds an explicit source-language contract. A
  first-significant-clause `language keiro-dsl 1` preamble selects the frozen
  released v1 parser before body parsing; unsupported future versions fail at
  that boundary, and unversioned input remains readable as
  `legacy-unversioned` and is never silently rewritten. Adds
  `Keiro.Dsl.LanguageVersion`, `keiro-dsl inspect FILE --format=json`, and
  source-language rows in scaffold and workspace records.
- **keiro-dsl**: adds language version 2 syntax and the public total
  `Keiro.Codec.Nominal`-backed binding path for consumer-owned aggregate IDs,
  enums, and nominal scalar wrappers, with a checked nominal registry,
  prefix-safe `KindID` codecs, closed private enum representations, and
  diff-visible nominal provenance.
- **keiro-dsl**: adds `Keiro.Dsl.AggregateType`, the single resolution and
  capability policy shared by validation, lowering, imports, packages, samples,
  fold fingerprints, diffs, replay impact, and scaffold refusals. Direct
  aggregate `Time` and `Natural` fields and registers now check, scaffold,
  compile, encode, snapshot, and replay.
- **keiro-dsl**: adds authoritative version-2 scalar aggregate expressions —
  typed `reg.`/`cmd.` roots, required structural scalar paths, all scalar
  literal families, exact `Integer` `+`/`-`/`*` and total `Natural`
  `+`/monus/`*` — plus generated per-aggregate `Expressions` and `Transducer`
  modules. Every version-2 transition is exclusively generated-owned or
  explicitly `implementation hole`. Version-1 generated output remains frozen.

### Other Changes

- Language extensions are centralized in the shared cabal stanzas and the tree
  is reformatted onto the latest Fourmolu template. No behaviour change.

## 0.5.0.0 — 2026-07-31

All published packages move to 0.5.0.0 together. The entire cycle is
`keiro-dsl`; `keiro-core`, `keiro`, `keiro-pgmq`, and `keiro-migrations` have no
changes and are released with the set.

### Breaking Changes

- **keiro-dsl**: `DiagnosticCode` gains nine append-only constructors
  (`WorkspaceMemberUnreadable`, `WorkspaceMemberParseFailed`,
  `WorkspaceContextMismatch`, `WorkspaceAuthorityConflict`,
  `WorkspaceDuplicateDeclaration`, `WorkspaceDuplicateNodeName`,
  `WorkspacePathCollision`, `OwnershipMoved`, `WorkspaceAuthorityChanged`),
  `ScaffoldRun.Refusal` gains `GoldenRootDivergence`,
  `ScaffoldRun.WriteDisposition` gains `Unchanged`, and `DiffReport.Remedy`
  gains `RemedyRescaffoldWorkspace`. Exhaustive matches over these types must be
  extended; no existing behaviour changed.

### New Features

- **keiro-dsl**: adds **service workspaces**. A `.keiro-workspace` manifest names
  a service and lists its member `.keiro` files, and the whole toolchain now
  operates on the composed service:

  - `check <manifest>` validates the members as one contract — shared ids,
    enums, rules, and mapped structural types resolve once across all members,
    so an aggregate in one file may use a declaration owned by another or feed a
    read model declared in a third. Composition refuses on context disagreement,
    manifest-authority conflicts, duplicate declarations or nodes, and
    case-folded generated-path collisions, citing every relevant file.
  - `scaffold <manifest> --out DIR` emits the complete module set for every
    member in one atomic invocation, with workspace-keyed history, per-module
    member ownership (so a node moved between files is an ownership move, not a
    stale/new pair), observable idempotence, and evidence-based adoption of
    pre-existing per-context output.
  - `diff <manifest> --since <rev>` composes the historical workspace from git
    and diffs it as one service, annotating findings with owning file and line
    and adding non-blocking `OwnershipMoved` / `WorkspaceAuthorityChanged`
    consumer-build advisories.

  A single `.keiro` file is unchanged and behaves as a one-member workspace; the
  `keiro-dsl/diff-report/1` JSON schema and all single-file report bytes are
  preserved. Recorded as ADR-14 and ADR-15, with ADR-4 amended.

## 0.4.0.1 — 2026-07-28

### Other Changes

- Adds PVP upper bounds to every dependency that previously carried a lower
  bound only, so `cabal check` reports no packaging warnings. No API or
  behaviour change from 0.4.0.0, which was tagged but never published.


## 0.4.0.0 — 2026-07-28

### Breaking Changes

- `Keiro.Timer.scheduleTimerOnceTx` now returns `Bool`: `True` when the
  first-arm-wins insert created the timer row, and `False` when an existing row
  won. Callers that discarded its former `()` result can continue to use
  `void`.
- `Keiro.Workflow.Child.Schema.ChildRow` gains `failureReason`, and
  `markChildFailedTx` now requires the failure reason as its third argument.
  Migration `0020-keiro-workflow-children-failure-reason.sql` adds the nullable
  `failure_reason` column used by the new field.
- `StateCodec` gains a `stateShapeHash` compatibility field, and aggregate
  snapshot lookup now requires codec version, register-layout hash, and
  control-state/fold hash to match. Migration
  `0019-keiro-snapshots-state-shape-hash.sql` adds the corresponding
  `state_shape_hash` column; existing rows receive the empty sentinel and are
  invalidated once on their next hydration. `keiro-core`, `keiro`, and
  snapshot-enabled generated code now require `keiki >=0.4 && <0.5`.
- Validated event-stream construction now rejects an event codec whose schema
  version, event tags, or upcaster chain fail `mkCodec`. Restore missing rungs
  or deduplicate conflicting sources before deployment; for emergency
  forensics only, `mkEventStreamUnchecked` remains the explicit bypass.
- The package set now requires Keiki 0.4 (and keiki-codec-json 0.4 where used).
  Exhaustive term and validation handling must account for typed structural
  field projections and their guard-only/direct-base restrictions.

### New Features

- Structural consumer mappings gain create-once binding skeletons, granular
  newly-required-hole reporting, exact opt-in `GHC.Generics` bindings, and
  `keiro-dsl check --explain-bindings`; wire policy remains exclusively in the
  checked declaration and generated codec.
- `keiro-dsl` gains a historical-codec comparison engine
  (`Keiro.Dsl.CodecCompare`) plus `scaffold --codec-comparison`/`--comparison-out`,
  proving a migration by classifying RFC 8785 canonical-JSON parity between the
  declared codec and a historical one and reporting branch-coverage gaps. The
  generated comparison module and runner are non-production evidence, never a
  wire authority.
- `keiro-dsl` gains reporting-only structural and opaque coverage
  (`Keiro.Dsl.Coverage`) via `check --coverage-report` and
  `diff --coverage-report`, with opt-in `check --fail-on-opaque` and
  `diff --fail-on-opaque-increase` gates for private persisted roots.
- `keiro-dsl` now accepts checked structural and opaque consumer-type declarations with nested
  records, enums, tagged unions, collections, optional/default policies, canonical identities,
  binding or codec provenance, and register initials. Its resolved type graph drives stable
  validation diagnostics, root-aware compatibility vectors, replay impact, and deterministic
  `--emit-goldens` weak stand-ins without treating consumer JSON instances as wire authority.
- `keiro-core` publishes `Keiro.Codec.Structural`, and `keiro` re-exports it,
  providing total structural bindings, deterministic labelled fixture corpora,
  both round-trip law helpers, and one-way generated JSON delegation.
- Durable workflows can be returned from terminal failure with
  `Keiro.Workflow.Instance.resurrectFailedWorkflow`. The transactional API
  resets retry/lease state, removes only the derived current-generation failure
  marker, revives failed child links, and preserves append-only failure history.
- `WorkflowRunOptions` gains the additive `leaseHeartbeat` option plus the
  `LeaseHeartbeat` and `WorkflowLeaseLost` contracts. Resume workers populate it
  automatically and classify mid-run lease loss as `leaseSkipped` without
  consuming a crash attempt.
- `keiro-dsl` now lowers same-version event upcasters into one
  `EventType`-dispatching rung, so unrelated event kinds pass through
  unchanged, and supports `diff --emit-goldens DIR` plus
  `scaffold --goldens DIR` to capture and embed genuine old payload shapes in
  generated conformance harnesses.
- Scaffolded workqueues now include a `QueueCodec` module with a versioned
  `keiroJobCodec` envelope from schema version 1. Fresh queues need no migration;
  drain a queue before replacing an existing bare-payload codec (or use a
  transitional codec) so in-flight messages are not dead-lettered.
- `keiro-dsl check` now rejects duplicate and incomplete aggregate upcaster
  chains, supports a mutually exclusive `retiring event` marker, and warns
  when deprecated events lack the replay-only transition required to hydrate
  old payloads.
- `keiro-dsl diff` now reports vanished upcaster rungs as breaking and
  distinguishes hazardous event deprecation from the replay-safe
  deprecated-plus-replay-only cutover. Versioned old-payload JSON goldens now
  exercise `decodeRaw` in the v2 conformance suite.
- `defaultStateCodec` derives a control-state discriminator through Keiki's
  `CanonicalStateShape`; `withFoldFingerprint` composes an explicit fold token
  as `<state-hash>;fold=<fingerprint>`.
- `keiro-dsl` derives a deterministic fingerprint from aggregate states,
  register initials, transitions, and referenced rules, lowers it into
  generated snapshot codecs, and emits the non-breaking
  `AggFoldSurfaceChanged` advisory when that replay surface evolves.
- `keiro`: `Keiro.version` now reports the current package version. It had
  been left at `"0.1.0.0"` since the initial scaffold while the package
  shipped 0.2.0.0 and 0.3.0.0; keep it in lockstep with `keiro/keiro.cabal`
  when cutting a release.

### Bug Fixes

- Active workflow patch sets are now recorded atomically with the seed when
  `continueAsNew` opens a generation, so an asynchronous wake append before the
  first run cannot silently force every patch decision to the old branch.
- Resume-worker leases renew before fresh step actions and unresolved await
  arms. A healthy multi-step advance no longer loses ownership merely because
  its original claim aged past `leaseTtl`; operators should size the TTL above
  the longest individual action or arm.
- Workflow sleep timer fires are pinned to the generation that armed them,
  including legacy timer payloads recovered from deterministic timer ids. A
  stale re-fire after `continueAsNew` can no longer resolve a same-named sleep
  on the next generation.
- Workflow sleep re-arms no longer postpone `wake_after`, and firing clears the
  hint atomically with the journal append, so an already-fired sleeper is
  rediscovered promptly.
- Workflow GC now deletes scheduled sleep timers as well as terminal timer
  rows, and sleep firing cancels itself against a surviving terminal instance.
  A timer can no longer resurrect and re-execute a cancelled workflow after
  its journal and instance data were collected.
- Workflows using journal snapshots no longer suspend forever when a child,
  awakeable, or sleep completion was journaled while a run was mid-flight but
  omitted from that run's snapshot. The `awaitStep` miss path now falls back to
  the authoritative workflow-step index before arming and suspending.
- Failed children now preserve their terminal reason on the child link, and
  `awaitChild` raises `WorkflowChildFailed` from that row even after the parent
  rotates past the generation containing the original failure sentinel.
- Awakeable rows are now registered before their ids can escape a journaled
  allocation step, so an immediate external signal is no longer mistaken for
  an unknown id.
- `signalAwakeable` now re-reads status inside its transaction when a guarded
  completion loses a race. If cancellation won, it returns `False` without
  appending a result, preventing both compensation and completion from firing.

## 0.3.0.0 — 2026-07-14

A dependency-realignment release across the package set. `keiro-migrations` and
`keiro-pgmq` now sit on one `pg-migrate` 1.1 family together with Kiroku, so a
single ledger owns the kiroku, keiro, and pgmq migration components. `keiro-core`,
`keiro`, and `keiro-dsl` have no source changes and are released at 0.3.0.0 to
stay in lockstep with the set.

With this release every dependency in the default build plan resolves from
Hackage: `codd` and `codd-extras` remain the only non-Hackage packages, and they
are reachable only through the manual `legacy-codd-tools` flag, which is off by
default.

### Breaking Changes

- `keiro-migrate check` now takes the manifest as `--manifest PATH` instead of a
  positional argument, following the `pg-migrate-cli` 1.1.0.0 parser.
- `Keiro.Test.Postgres.withMigratedSuiteWith` now takes `[MigrationComponent]` —
  extra `pg-migrate` components appended to the framework plan — instead of a
  `Text -> IO ()` hook that ran its own migration against the template database.
  A `pg-migrate` ledger is shared by every component in it, so a second plan that
  omitted Kiroku's and Keiro's components failed strict verification with
  `UnknownStoredMigration`. Suites that installed extra schema (such as PGMQ) now
  pass the component itself: `withMigratedSuiteWith [pgmqMigrations]`.

### Changed

- Upgraded `kiroku-store` to 0.3.0.1, `kiroku-store-migrations` to 0.3.0.0, and the
  `pg-migrate` package family to 1.1.0.0 in `keiro-migrations` and
  `keiro-test-support`. This realigns Keiro's pg-migrate version with the one
  Kiroku's migration component requires — the previous `^>=1.0.0.0` bounds excluded
  pg-migrate 1.1 and so could not resolve alongside `kiroku-store-migrations` 0.3.
  From `kiroku-store` 0.3.0.1, a failure raised inside an opaque `runTransaction`
  body now preserves its SQLSTATE and server message instead of surfacing as
  `StreamNotFound (StreamName "<transaction>")`.
- Upgraded `keiro-pgmq` to `shibuya-pgmq-adapter` 0.12.0.0 and the `pgmq-*` 0.4
  package family, which is what aligns the PGMQ path with pg-migrate 1.1. The
  adapter's own API is unchanged; the notable fix is that idle streams now observe
  shutdown, so a processor with nothing to consume finishes on request instead of
  polling until it is forcibly cancelled. `shibuya-core` stays at 0.8.0.1 (already
  the latest).
- Dropped the `hasql-migration` `source-repository-package` pin from
  `cabal.project`. It existed only because `pgmq-migration` 0.3 depended on
  `hasql-migration`, whose Hackage release does not build against hasql 1.10;
  `pgmq-migration` 0.4 is a native `pg-migrate` component and nothing in the build
  plan depends on it now.

## 0.2.0.0 — 2026-07-13

A major release across the package set. The headline changes are the relocation
of Keiro's framework tables into a dedicated `keiro` PostgreSQL schema, stricter
replay-contract validation on the Keiki 0.2 core, durable dead letters for
rejected dispatches, and a substantially expanded `keiro-dsl` spec surface
(read models, routers, snapshots, queue ordering, and workflow evolution).

### Breaking Changes

- **Keiro's framework tables moved out of the `kiroku` schema into a new,
  dedicated `keiro` PostgreSQL schema that Keiro creates and owns.** Every
  runtime query is now schema-qualified (`keiro.keiro_snapshots`,
  `keiro.keiro_timers`, `keiro.keiro_outbox`, …) and no longer depends on
  `search_path`. `keiro-core` exports the new `Keiro.Schema.keiroSchema` as the
  single source of truth for the name. Existing databases must run the
  `keiro-migrations` bootstrap, which creates the schema and relocates the
  tables; application SQL that read bare `keiro_*` relations must be re-qualified.
- `runCommandWithSql`, `runCommandWithSqlEvents`,
  `runCommandWithProjections`, and the process-manager/router runners now
  require `KirokuStoreResource` so transactional appends can apply Kiroku's
  configured `enrichEvent` hook. Acquire the store with `withKirokuStore` and
  interpret `Store` with `runStoreResource`; plain `runCommand` is unchanged.
- Read-model queries no longer auto-register missing registry rows. Applications
  must call `registerReadModel` at projection startup; unknown models now return
  `ReadModelUnregistered` without mutating the registry.
- `ReadModel` now requires a `strongScope :: StrongScope` field. Use
  `EntireLog` for all-stream subscriptions or `CategoryHead category` for a
  category subscription so unrelated traffic cannot hold `Strong` reads behind.
- `ReadModel` now also requires a `schema :: Text` field naming the PostgreSQL
  schema its data table lives in. Keiro does not rewrite `query`; qualify the
  application's SQL with `qualifiedTableName` or `Keiro.Connection.qualifyTable`.
  The field is Haskell-level wiring only and is deliberately not persisted in the
  `keiro.keiro_read_models` registry.
- `AsyncProjection` now requires `readModelName`, naming the registry row that
  fences writes during a rebuild.
- `PMCommandResult.PMCommandFailed` now carries the target `StreamName` alongside
  its `CommandError`, so worker policy can identify the failing target.
- `WorkerOptions` gains a `rejectedCommandPolicy :: RejectedCommandPolicy` field,
  and `ShardedWorkerOptions` gains `handlerRetryDelay :: RetryDelay` and
  `retryPolicy :: RetryPolicy`. Record construction must supply them; the
  `defaultWorkerOptions` and `defaultShardedWorkerOptions` defaults are unchanged
  in behavior.
- `applyAsyncProjection` now returns `AsyncApplyOutcome` (`AsyncApplied`,
  `AsyncDuplicate`, or `AsyncFenced`) and live workers must not checkpoint a
  fenced event. Rebuild replayers use `applyAsyncProjectionUnfenced` between the
  new atomic `startRebuild` and guarded `finishRebuild` helpers.
- `keiro-migrations` now exports a native `pg-migrate` component and composes
  Kiroku through an explicit component dependency instead of a combined Codd
  migration-set API.
- Router deterministic command ids are now derived from the resolved target
  stream name and same-stream occurrence rather than the target's list position.
  A transition point-probe recognizes legacy positional ids for stable resolver
  output and may be removed in a later release. If both the deployment version
  and resolver output change between attempts, a target command may be
  dispatched at most one extra time across that one-time upgrade window.
- `runWorkflow`, `runWorkflowWith`, and the child-workflow runtime now require
  `Error StoreError` in their effect rows so post-commit workflow snapshot
  failures can be caught without leaving the typed error channel.
- `mkEventStream` now rejects snapshot codecs that cannot encode their initial
  state and register file. Snapshot-enabled streams built from
  `emptyRegFile` must initialize every slot before validation.
- Keiro now requires post-MP-16 Keiki 0.2. Stream validation runs the new
  head-recoverability, inversion-ambiguity, unguarded-input-read, and
  state-changing-silent-edge checks; any warning makes `mkEventStream` reject
  the stream at startup.
- `HydrationReplayFailed` now carries a typed `HydrationReplayReason` alongside
  the failing stream version. The reasons distinguish no inverting edge,
  ambiguous inversion, queue mismatch, and a truncated multi-event chain.
  `CommandError` also gains `CommandAmbiguous`, carrying matched edge indices.
- A command matching multiple transitions is now reported as
  `CommandAmbiguous` instead of `CommandRejected`. Process managers and routers
  halt on this aggregate-definition bug, while generated timer dispositions
  route it through their on-error arm rather than benign on-reject handling.
- The `hydration_replay_failed` telemetry class is replaced by four
  reason-specific `error.type` values, and `command_ambiguous` is new.
  Dashboards keyed on the old hydration class must be updated.
- `validateEventStreamWith` and `mkEventStreamWith` now force-enable Keiki's
  head-recoverability and state-changing-epsilon checks. Caller-supplied
  options may only strengthen validation at Keiro's durable boundary; use the
  explicitly unsafe `mkEventStreamUnchecked` only for tests and emergency
  forensics, never production streams.
- `keiro-dsl`: the process `saga` clause is now
  `saga <Aggregate> category "<camelCase>"`, replacing
  `saga <Aggregate> stream="<prefix>-" <> correlationId`; `process` nodes must
  declare node-level `rejected` and `poison` policies; every timer `fire`
  disposition must carry an `on-ambiguous` arm; identifiers are restricted to
  ASCII and checked for Haskell hygiene; and numeric literals exceeding
  `maxBound :: Int` are rejected instead of silently wrapping. Validation is
  substantially stricter overall, so specs that checked under 0.1.0.0 may now be
  rejected. See `keiro-dsl/CHANGELOG.md` for the full list.
- `keiro-dsl`: `scaffold` now plans the whole module set before writing any byte
  and refuses to overwrite a `Generated` path lacking the `@generated` banner
  (override with `--force-generated-overwrite`). `diff` gained a `WARNING:` tier
  and reformatted its change lines; only `BREAKING:` changes exit non-zero.

### New Features

- Durable dispatch dead letters. New `Keiro.DeadLetter`,
  `Keiro.DeadLetter.Schema`, and `Keiro.DeadLetter.Replay` modules let
  process-manager and router workers park a rejected dispatch instead of halting.
  `RejectedCommandPolicy` selects `RejectedHalt` (the default),
  `RejectedDeadLetter` (persist to the new `keiro.keiro_dead_letters` table and
  acknowledge), or `RejectedSkip`. `replaySubscriptionDeadLetters` re-runs a
  caller-supplied handler over the rows Kiroku parked in `kiroku.dead_letters`
  without deleting or mutating those Kiroku-owned rows.
- New `Keiro.Connection` module for application read-model and projection tables:
  `qualifyTable`, `quoteIdentifier`, `withProjectionSchema`,
  `keiroConnectionSettings`, and the opt-in `ensureProjectionSchema`. The store
  connection's `schema` stays `kiroku` because it drives the `LISTEN`/`NOTIFY`
  channel; a projection schema is reached by qualification and/or
  `extraSearchPath`.
- Acknowledgement-aware sharded subscriptions: `runShardedSubscriptionGroupAck`
  with `ShardAck`, `ShardDelivery`, and `ShardEventHandler`, plus per-event retry
  and dead-letter dispositions. `runShardedSubscriptionGroup` remains as the
  compatibility wrapper.
- New telemetry: `keiro.dispatch.deadlettered`, `keiro.subscription.deadlettered`,
  `keiro.snapshot.encode.failures`, `keiro.snapshot.decode.failures`,
  `keiro.snapshot.read.hits`, `keiro.snapshot.read.misses`, and
  `keiro.snapshot.apply.divergence`. `Keiro.Telemetry.kirokuEventBridge` installs
  on Kiroku's `eventHandler` to observe the terminal retry-exhaustion signal.
- `keiro-dsl` gained a first-class `readmodel` node (typed columns, shape-hash
  drift detection, consistency/scope/feed validation) and a `router` node for
  stateless content-based routing, both with generated runtime modules and typed
  holes. Query operations and PGMQ dispatch dedup references now genuinely resolve
  against declared read models — they were deferred no-ops in 0.1.0.0.
- `keiro-dsl` gained aggregate `snapshot` policies with a captured state-codec
  fixture, workqueue `ordering` and provisioning (FIFO, group keys, unlogged,
  partitioned), intake `persist` posture, and durable-workflow evolution via
  guarded `patch` blocks and terminal `continueAsNew`. `diff` was rebuilt on an
  exhaustive node-family registry, so a new node kind can no longer be silently
  classified as safe.
- `keiro-migrations` appended `0018`, creating `keiro.keiro_dead_letters`.

### Bug Fixes

- Sharded subscription readers now acknowledge each event only after its handler
  returns. A shed or rebalanced bucket's checkpoint can no longer cover an
  unprocessed event.
- `keiro-dsl` string literals now decode and re-render the closed DSL escape set,
  so topics, emit maps, and quoted field bindings survive a parse/pretty-print
  round trip. The scaffolder also escapes payload literal splices, closing a
  template-injection path where a quoted spec literal could break out of the
  generated Haskell string.

### Other Changes

- Command hydration now detects stream-version gaps caused by Kiroku
  per-stream truncation and returns `HydrationGapDetected` unless a snapshot
  covers the hidden prefix.
- Transactional command runners now apply Kiroku's configured `enrichEvent`
  hook before event preparation, so persisted events and the
  `runCommandWithSqlEvents` callback observe the same enriched metadata as
  plain `runCommand`.
- The shared PostgreSQL test fixture now provisions templates through the
  native Kiroku/Keiro migration plan. Codd transition and remediation tests are
  retained behind the manual `legacy-codd-tools` flag.
- Router and process-manager duplicate-event rejections are now confirmed
  against the intended target stream before being treated as benign.
  Unconfirmed cross-stream or id-less collisions surface as command failures,
  causing workers to halt instead of silently dropping a dispatch.
- Aggregate snapshot encoding is forced before the store write. An `ErrorCall`
  from a partial state encoder or uninitialized register is swallowed after the
  event append and counted instead of escaping a successful command.
- Workflow snapshot writes after steps, completion, and continue-as-new
  rotation are advisory: store failures are swallowed and counted after the
  journal append commits.
- Added `keiro.snapshot.encode.failures`,
  `keiro.snapshot.decode.failures`, `keiro.snapshot.read.hits`, and
  `keiro.snapshot.read.misses`; snapshot lookup APIs now retain miss and decode
  reasons while compatibility wrappers preserve the previous `Maybe` surface.
- Corrected snapshot documentation: version non-regression applies within one
  codec version and shape hash, while an incompatible codec can replace a newer
  row to permit rollback. Upgrade notes cover the full-replay miss caused by
  Keiki EP-78's stable shape hash.
- Kiroku 0.3/0.2, Keiki 0.2, and pg-migrate 1.0 now resolve from Hackage; their
  obsolete Git package overrides and local Cabal overlay are no longer needed.
- `RunCommandOptions.verifyReplayOnAppend` defaults on. Both command append
  paths replay each just-committed batch from the pre-command state, count an
  unreplayable batch through `keiro.snapshot.apply.divergence`, and attach a
  bounded typed reason to `keiro.replay.divergence` without turning an already
  committed command into a reported failure.
- No-op commands now report `CommandResult.globalPosition = Nothing` instead
  of exposing Kiroku's per-stream-read sentinel `GlobalPosition 0`. Appended
  commands continue to report the real store-assigned position.
- Exported additional runtime helpers so custom workers can reuse the framework's
  classification logic: `commandErrorClass`, `isRejectionClass`,
  `decideForFailures`, `DispatchFailure`, `confirmBenignDuplicate`,
  `deterministicRouterCommandId`, `ReadModel.categoryHeadPosition`,
  `ReadModel.qualifiedTableName`, `StrongScope`, and `RebuildError`.
- Documented previously implicit runtime contracts: the inbox deduplication window
  closes when `garbageCollectCompleted` removes a completed row; outbox
  `created_at` is transaction-start time, so `PerKeyHeadOfLine` and
  `PerSourceStream` ordering is best-effort unless the caller serializes same-key
  enqueues; the default timer worker has no attempt ceiling and requeues claims
  left `Firing` for five minutes; and process-manager `correlate` joins across
  streams must be order-insensitive.
- Added upper bounds alongside the move to Hackage: `keiki >=0.2 && <0.3`,
  `keiki-codec-json >=0.2 && <0.3`, and `kiroku-store >=0.3 && <0.4`.
- `keiro-dsl` added conformance suites that round-trip every node family, compile
  every `keiro-dsl new <kind>` starter, and cold-start the new read-model, router,
  snapshot, queue-ordering, and workflow-rotation surfaces against the live
  runtime.

## 0.1.0.0 — 2026-07-05

Initial Hackage release of the Keiro package set.

### Breaking Changes

- Established `ValidatedEventStream` as the command-boundary contract for the
  runtime packages. Existing pre-release git users should construct validated
  streams with `mkEventStream`, `mkEventStreamWith`, or `mkEventStreamOrThrow`.
- Finalized the `keiro-core` stream, codec, and event-stream contracts for the
  first public package set.
- Renamed the typed-spec file extension from `.kdsl` to `.keiro` before the first
  public `keiro-dsl` release.

### New Features

- `keiro-core`: shared typed contracts for streams, codecs, event streams,
  replay-safety validation, integration events, and snapshot policies.
- `keiro`: command runners, projections, read models, snapshots, process
  managers, routers, timers, outbox/inbox integrations, subscription workers,
  telemetry, and durable workflows.
- `keiro-pgmq`: typed PGMQ jobs, codecs, runtime workers, retry and DLQ
  policies, FIFO/message-group support, queue provisioning, metrics, and trace
  propagation.
- `keiro-migrations`: embedded codd migrations and the `keiro-migrate`
  executable for installing and upgrading Keiro database schema.
- `keiro-dsl`: parser, checker, diff engine, scaffold generator, harness emitter,
  configurable module placement, starter skeletons, and conformance suites for
  `.keiro` specifications.

### Bug Fixes

- Hardened runtime behavior across command retries, snapshots, projections,
  process-manager/router dispatch, timers, subscriptions, workflows, and
  inbox/outbox recovery.
- Fixed PGMQ job decode handling, retry tuning validation, queue-name
  disambiguation, and direct job draining without the shibuya runner.

### Other Changes

- Added release metadata, documentation, Haddocks, user guides, migration guides,
  operational references, and guide-backed examples across the package set.
