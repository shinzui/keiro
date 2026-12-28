---
type: Reference
title: API Reference
timestamp: 2026-12-28T04:12:05Z
description: Map Keiro's public modules and their user-facing interfaces.
docId: DOC-2
tags: [keiro, api, modules, reference]
generated:
  by: process:codex-cli
  at: 2026-10-21T00:26:46Z
---

# API Reference

This is a user-facing map of Keiro's public modules. It is not a replacement for
Haddock, but it records which module to import for each task.

## `Keiro`

Top-level convenience module. Re-exports:

- `Keiro.Command`;
- `Keiro.Codec`;
- `EventStream`;
- `Keiro.EventStream.Validate`;
- `SnapshotPolicy`;
- `StateCodec`;
- `Keiro.Router`;
- `Keiro.Snapshot`;
- `Keiro.Stream`.

It also exports `version` (the library version string).

Read-model, projection, process-manager, timer, workflow, wake, subscription-shard,
outbox, inbox, integration-event, replay-audit, and telemetry APIs are exposed as
direct modules and are not re-exported from `Keiro`.

## `Keiro.Stream`

Types and functions:

- `Stream (..)`
- `stream`
- `streamName`
- `mapStreamName`
- `StreamCategory`, `CategoryError (..)`, `category`, `categoryUnsafe`,
  `categoryName`, `categoryText`
- `StreamIdSegment (..)`, `entityStream`, `entityStreamId`

Use it to construct typed stream names. Prefer `entityStream`/`entityStreamId`
over raw `stream` for aggregates: they build `<category>-<id>` names through a
validated `StreamCategory`, which is what Kiroku category subscriptions key on.

## `Keiro.Codec`

Types and functions:

- `Codec (..)`
- `EventType`
- `Upcaster`
- `CodecError (..)`
- `CodecConfigError (..)`
- `mkCodec`
- `encodeForAppend`
- `encodeForAppendWithMetadata`
- `decodeRecorded`
- `decodeRaw`
- `migrateToCurrent`
- `extractSchemaVersion`
- `metadataFor`

Use it to encode domain events into Kiroku event data and decode recorded
events during hydration or projection handling. Prefer `mkCodec` over the raw
`Codec` constructor; `validateEventStreamWith` runs it anyway when building a
`ValidatedEventStream`.

## `Keiro.Codec.Structural`

Types and functions:

- `StructuralBinding (..)`
- `FixtureCases (..)`
- `bindingDomainRoundTrip`
- `bindingShapeRoundTrip`
- `encodeViaBinding`
- `decodeViaBinding`

This is the stable boundary between a consumer-owned Haskell type and the
private shape generated from a `mapped structural` declaration. A binding is
total in both directions and contains no wire policy. `encodeViaBinding` and
`decodeViaBinding` support the sanctioned delegation direction when a consumer
JSON instance should call the generated shape codec; generated structural
codecs never delegate authority to a consumer instance.

## `Keiro.Codec.Structural.Generic`

Types and functions:

- `GNominalBinding`
- `genericStructuralBinding`

Use the opt-in generic binding only when constructor names/order, selector
names/order, arity, and field types match exactly. Any mismatch is a compile
error directing the author to fill the create-once binding skeleton instead.
The derivation constructs/destructs values only; it cannot change keys, tags,
presence, nullability, or defaults.

## Nominal, refined, and checked-value codecs

The `keiro-core` package also exposes:

- `Keiro.Codec.Nominal`: `NominalBinding`, labelled fixture cases, and domain/
  representation round-trip laws for total consumer-owned nominal bindings.
- `Keiro.Codec.IdDomain`: versioned `IdDomainContract` values, `IdAdmission`,
  and canonical TypeID validation. V7-only and V5-or-V7 admission are distinct
  declaration contracts; admission does not select a generator.
- `Keiro.Codec.CalendarDay`: the frozen calendar-day JSON policy, historical
  and canonical text readers, and canonical rendering.
- `Keiro.Codec.TextSet`: array decoding with set normalization and canonical
  unique Unicode code-point-ordered writes.
- `Keiro.Codec.Base16Bytes` and `Keiro.Codec.Refined`: checked base16 parsing
  and canonical lowercase encoding without losing empty values or leading zeroes.

Use the declared generated codec policy for persisted mappings. A finite fixture
corpus supplies evidence for binding laws; it does not prove them universally.
See [Types and Mappings](keiro-dsl-types-and-mappings.md).

## `Keiro.EventStream`

Types:

- `EventStream (..)`
- `SnapshotPolicy (..)`
- `StateCodec (..)`

Use it to define an aggregate stream contract around a Keiki transducer.

## Generated aggregate transducer

`keiro-dsl scaffold` emits one authoritative behavior module for each
aggregate:

- `Generated.<Context>.<Aggregate>.Transducer` exports the assembled transducer,
  the aggregate fold fingerprint, `BehaviorOwnership (GeneratedOwned,
  HoleOwned)`, and an aggregate-specific `...PredicateVerifications` action.
- For an aggregate declaring typed outcomes,
  `Generated.<Context>.<Aggregate>.EventStream` additionally exports
  `<aggregate>DomainCommandHandler`. It pairs the validated stream with a pure
  classifier over the exact selected `EdgeRef` and uses only public
  `Keiro.Command` types.

Each generated-owned `B.onCmd` block contains its checked guard, ordered writes,
emits, and target together. Scalar operators use Keiki's readable infix surface.
Nested structural and nominal equality projections are bound once under local
business-shaped names such as `commandLimitsMinimum`; those aliases still apply
the checked generated witness and are not a second behavior authority.

The verification action returns labelled ownership and the conservative
`PredicateVerification` result from `mori://shinzui/keiki/packages/keiki` for
every transition. Opaque Hole predicates remain `UnverifiedOpaque`.

Generated-owned transitions execute the declared guard and writes directly.
For a source transition marked `implementation hole`, the create-once
`<Context>.<Aggregate>.Holes` module instead exposes a stable transition
function and `FoldVersion`; generated code continues to own its structural
command/event/target/mode envelope. Event-output field hooks remain create-once
in both modes. Do not construct a replacement aggregate transducer in the
Holes module, and bump the per-transition `FoldVersion` whenever Hole predicate
or update behavior changes.

The generated outcome classifier has one nested source-state/edge-index arm per
rejected or no-op live edge. It evaluates only the selected checked Keiki term
against pre-command values and raises a generated invariant naming the
aggregate and edge if called with an impossible reference. It contains no map,
linear lookup, repeated guard evaluation, or create-once reason hole. Generated
behavior conformance compares `RejectedWith`/`NoOpWith` witness values against
this public handler after independently checking edge identity and silent-state
preservation.

## `Keiro.EventStream.Validate`

Types and functions:

- `EventStreamWarning (..)`
- `ValidatedEventStream`
- `unvalidated`
- `validateEventStream`
- `validateEventStreamWith`
- `mkEventStream`
- `mkEventStreamWith`
- `mkEventStreamOrThrow`
- `mkEventStreamUnchecked`

Use it to turn a raw `EventStream` definition into the `ValidatedEventStream`
required by command runners, projections, routers, and process managers. Prefer
`mkEventStream` in application startup code when you want to handle warnings
explicitly; use `mkEventStreamOrThrow` for generated code and fixtures that have
a sibling validation proof.
`mkEventStreamUnchecked` bypasses every replay-contract check and is reserved
for tests and emergency forensics.

## `Keiro.Command`

Types and functions:

- `CommandResult (..)`
- `DomainDecision (..)`
- `DomainCommandOutcome (..)`
- `SilentCommandContext (..)`
- `SilentDomainDecision (..)`
- `DomainCommandHandler (..)`
- `CommandError (..)`
- `HydrationReplayReason (..)`
- `RunCommandOptions (..)`, `InspectionProvenancePolicy (..)`
- `defaultRunCommandOptions`
- `runCommand`
- `runDomainCommand`
- `forgetDomainDecision`
- `runCommandWithSql`
- `runCommandWithSqlEvents`
- `SqlTransactionDecision (..)`, `SqlCommandOutcome (..)`,
  `runCommandWithSqlEventsControlled`
- `runDomainCommandWithSql`
- `runDomainCommandWithSqlEvents`
- `DomainSqlCommandOutcome (..)`,
  `runDomainCommandWithSqlEventsControlled`
- `commandErrorClass`
- `Hydrated (..)`, `hydrate`, `hydrateFull`, `hydrateSeeded`, `hydrateWithSource`
- `HydrationSource (..)`, `FullReplayReason (..)`, `inspectionRunCommandOptions`

The `hydrate*` helpers expose the read-only half of the cycle (rebuild
`(state, registers)` at a version) for tooling and diagnostics; `commandErrorClass`
maps a `CommandError` onto a stable class string for metrics and logs.

Use it for the canonical load, streaming replay, decide, append command cycle.
Commands may append zero, one, or many produced events as one store batch.
Command runners require `ValidatedEventStream` as their stream argument.
Read-only hydration helpers take the raw `EventStream`; use `unvalidated` to
inspect an already-validated definition.
Transactional runners also require `KirokuStoreResource` so Kiroku's configured
event enrichment runs before append preparation.

`DomainCommandHandler` classifies an already-selected state-preserving silent
edge as typed rejection or no-op. `runDomainCommand` returns accepted with the
exact non-empty event batch, or the classifier's payload, together with the
ordinary `CommandResult`. No match and every infrastructure failure remain
`CommandError`. On optimistic retry, only the final evaluation is returned.
Transactional domain callbacks run only for accepted appends; silent decisions
have no append transaction for durable side effects. `forgetDomainDecision`
provides the additive compatibility collapse for successfully matched commands.

## `Keiro.Snapshot`

Types and functions:

- `SnapshotSeed (..)`
- `SnapshotMissReason (..)`
- `SnapshotLookup (..)`
- `lookupSnapshotSeed`
- `hydrateWithSnapshot`
- `encodeSnapshotStrict`
- `writeSnapshotEncoded`
- `writeSnapshot`
- `FoldVersion (..)`, `defaultStateCodec`,
  `defaultStateCodecWithFold`, and `withFoldFingerprint` from
  `Keiro.Snapshot.Codec`;
- re-exports from `Keiro.Snapshot.Schema`.

Most applications use snapshots indirectly through `EventStream.stateCodec` and
`runCommand`. Prefer `defaultStateCodecWithFold` for a hand-written fold and
change its `FoldVersion` whenever event-folding behavior changes.

## `Keiro.Snapshot.Schema`

Types and functions:

- `SnapshotRow (..)`
- `SnapshotWrite (..)`
- `lookupSnapshot`
- `writeSnapshotRow`

Use it for operational tooling. The `keiro.keiro_snapshots` table is created by
`keiro-migrate`; see [Database Migrations](migrations.md).

## `Keiro.Projection`

Types and functions:

- `InlineProjection (..)`
- `AsyncProjection (..)`
- `AsyncApplyOutcome (..)`
- `ProjectionCommandOutcome (..)`
- `DomainProjectionCommandOutcome (..)`
- `CatalogAsyncApplyOutcome (..)`
- `runCommandWithProjections`
- `runDomainCommandWithProjections`
- `runCommandWithCatalogProjections`
- `runDomainCommandWithCatalogProjections`
- `GuardedCatalogOutcome (..)`, `CatalogPreconditionContext`,
  `ProjectionWriteBinding (..)`, `catalogPreconditionBindings`,
  `runDomainCommandWithCatalogProjectionsGuarded`
- `applyAsyncProjection`
- `applyAsyncProjectionFromCatalog`
- `applyAsyncProjectionUnfenced`
- `pruneAsyncProjectionDedupBefore`, `countAsyncProjectionDedupForBefore`,
  `pruneAsyncProjectionDedupForBefore`
- `recordProjectionGlobalPositionDistance`

Use the catalog-derived entry points for managed projections: both consult the
same rebuild-group fence inside the append or dedup/write transaction and
return typed outcomes when the group is unavailable. The older entry points are
the unmanaged compatibility surface.

Default query models to catalog-managed asynchronous delivery. Return the
command result directly, or use a bounded
[post-commit position wait](../guides/asynchronous-projections.md#read-your-write-after-commit)
for read-your-write. Inline writes are for minimum state required by a stated
atomic invariant. `Router` and `ProcessManager` can attach them through
`targetProjections`; default that field to an empty list. These compatibility
hooks lack catalog rebuild fencing. All inline work extends the store-wide
append lock interval and can slow unrelated writers.

The domain-aware inline runners apply only accepted event pairs. Typed
rejection/no-op returns its `DomainCommandOutcome` without invoking projection
SQL. The guarded catalog runner additionally permits a relational refusal
through `PreconditionRefused`; the append and all transaction-local work roll
back. See [Guarded Catalog Commands](../guides/guarded-catalog-commands.md).
A catalog fence after an accepted append is represented separately because
the condemned transaction has no durable command outcome.

## `Keiro.Projection.Catalog`

Use this module to declare and validate one projection inventory before startup
registration or rebuild work. The public boundary includes:

- validated identity smart constructors for projections, targets, rebuild
  groups, sources, query models, subscriptions, dedup keys, and claim sites;
- `ProjectionCatalog`, `ProjectionSet event`, `SomeProjectionSet`, target,
  group, source, subscription, dedup, and query-model declarations;
- `ExternalReadContract`, `ExternalReadContractId`,
  `ExternalReadContractVersion`, `SqlFunctionArgument`, `QualifiedSqlType`, and
  `QualifiedFunction` for versioned all-row or keyed public SQL contracts;
- independent `TargetResetPolicy` and `ProjectionReplayPolicy event` values;
- `ReplayAdapter`, `ReplayDecodeResult`, and `replayAdapterFromCodec`;
- `RebuildVerification`, whose identity/version are fingerprinted while its
  application-owned transaction closure is not;
- `validateProjectionCatalog`, `useProjectionCatalog`, and
  `useProjectionCatalogM`;
- `ValidatedProjectionCatalog`, whose constructor is hidden;
- `ProjectionHandlerCapability` and `ResolvedQuerySupply`, the closure-free,
  identity-sorted result of resolving every query's complete observed-target set to
  one owner;
- typed live selection through `typedInlineProjections`;
- `resolvedQuerySupplies`, available only after successful catalog validation;
- deterministic inventory, registration, replay-metadata, canonical
  whole-catalog and group-slice fingerprint, and rendering selectors; and
- `compareCatalogBaseline`, which reports declarations present in an earlier
  inventory but absent from a new one without conflating removal detection with
  single-catalog validity.

Validation is pure and closed-world. It can prove ownership, reference,
ordering, group, source, and replay-policy consistency for declarations in the
catalog. It cannot inspect a `Hasql.Transaction.Transaction`, discover an
undeclared application table, or prove which table arbitrary SQL writes.
Application DDL, migrations, codecs, and handler bodies remain application
owned.

`ResolvedQuerySupply` keeps query model, supplying projection, rebuild group, sorted
non-empty observed targets, source, and every ordered inline/subscription capability.
It deliberately omits the query's backing target and executable handler closures.
Validation reports stable `catalog.query-model-empty-observed-targets`,
`catalog.query-model-without-supplier`, or
`catalog.query-model-with-multiple-suppliers` diagnostics when the relation cannot be
formed; prerequisite target/group/owner errors remain at their existing claim sites.

`unmanagedInlineProjections` and `unmanagedAsyncProjection` are explicit
compatibility labels for existing callers. They preserve the wrapped value but
do not imply catalog validation.

## `Keiro.Projection.Catalog.Operations`

Types and functions:

- opaque `ProjectionCatalogOperations` and `projectionCatalogOperations`;
- `CatalogInventoryReport` and `catalogInventoryReport`;
- `RebuildPreview` and `previewGroupRebuild`;
- `RegisteredRebuildPreview` and `previewRegisteredGroupRebuild`;
- `CatalogAdoptionGroupPreview`, `CatalogAdoptionReport`,
  `CatalogAdoptionOutcome`, `previewCatalogAdoption`, and
  `adoptCatalogGroups`;
- `CatalogRunReport` and `CatalogOpsError`;
- `CatalogExternalReadRetirementReport`, `inspectExternalReadContract`, and
  `retireExternalReadContract`;
- `startGroupRebuild`;
- `inspectGroupRebuild`;
- `resumeGroupRebuild`; and
- `abandonGroupRebuild`.

Inventory and pure preview derive every fact from one
`ValidatedProjectionCatalog`; registered preview performs only a lifecycle
read and reports whether its group slice matches. Adoption preview is read-only;
adoption atomically updates only reviewed, live group and query registration
metadata. Inspection rejects runs owned by a different group slice. Start,
resume, abandon, and adoption are explicit mutations over
the catalog replay runner. The module exposes versioned JSON values but
deliberately contains no CLI parser, renderer, confirmation rule, or connection
configuration.

## `Keiro.ReadModel.External`

Types and functions:

- `ExternalReadReconciliationError`;
- `ExternalReadRetirementError` and `ExternalReadRetirementPreview`;
- `reconcileExternalReadContracts` and `reconcileExternalReadContractsTx`;
- `previewExternalReadContractRetirement`; and
- `retireExternalReadContract`.

Reconciliation verifies stable composite result types and exact private keyed set-result
signatures, persists monotonic contract metadata, and installs only contracts compatible
with the persisted serving revision. The transaction-composable form is used by catalog
registration, reviewed adoption, versioned-rebuild start, and atomic promotion. Public
wrappers hold the group lifecycle lock, enforce `KR001`/`KR002`/`KR003`, cap all-row
results at 100 with `KR004`, and expose no raw target privilege. A statement that waited
across promotion receives `KR001` and must retry against a fresh snapshot. Retirement is
explicit and reports exact-signature execute grants plus ordinary PostgreSQL dependencies
before changing contract state.

## `Keiro.Connection`

Types and functions:

- `qualifyTable`
- `quoteIdentifier`
- `withProjectionSchema`
- `keiroConnectionSettings`
- `ensureProjectionSchema`

Use it to keep application-owned projection tables outside the `kiroku` and
`keiro` framework schemas. Prefer schema-qualified SQL; the connection helpers
can additionally add an application schema to Kiroku's `extraSearchPath`
without changing the event-store schema or notification channel.

## `Keiro.ReadModel`

Types and functions:

- abstract `ReadModel`
- `ReadModelBlueprint (..)`
- `QueryCursorAuthority (..)`
- `ReadModelDefinitionError (..)`
- `immediateReadModel`
- `headWaitingReadModel`
- `positionWaitingReadModel`
- `readModelBlueprint`, `readModelName`, `readModelVersion`, and `readModelShapeHash`
- `readModelCursorAuthority`
- `readModelDefaultFreshness`
- `qualifiedTableName`
- `QueryFreshness (..)`
- `HeadScope (..)`
- `PositionWaitOptions (..)`
- `defaultHeadWaitOptions`
- `runQueryWithFreshness`
- `ReadModelError (..)`
- `runQuery`
- `waitFor`
- `subscriptionPositionFromInventory`
- `readSubscriptionPosition`
- `storeHeadPosition`
- `categoryHeadPosition`
- re-exports from `Keiro.ReadModel.Schema`.

Use `ReadModelBlueprint` and a truthful builder to define typed query wrappers. `Immediate`
does not poll and needs no cursor. `WaitForHead` captures one visible whole-store or
category head; `WaitForPosition` waits for a concrete caller position. Both waiting modes
require `DurableQueryCursor` and return typed missing-cursor/missing-position errors before
polling when their capabilities are absent. `waitFor` also reports a missing
cursor before polling a cursorless model.

`subscriptionPositionFromInventory` and `readSubscriptionPosition` take the
minimum durable checkpoint across every member with the exact subscription
name. `storeHeadPosition` returns the newest visible event's global position,
or zero when no event remains, through Kiroku's public payload-free
visible-global-head effect. This is the reachable boundary for a caught-up
subscription. Kiroku's public `subscriptionCheckpointInventory` separately
exposes the authoritative append counter, which retains positions for
hard-deleted events.

## `Keiro.ReadModel.Schema`

Types and functions:

- `ReadModelMetadata (..)`
- `ReadModelStatus (..)`
- `lookupReadModel`

Use `lookupReadModel` to inspect registry metadata. Register and rebuild the
model through its catalog group.

## `Keiro.ReadModel.Rebuild`

Types and functions:

- `RebuildRunId`, `RebuildRequest`, and `RebuildFailure`
- `GroupLifecycleStatus` and `GroupRebuildMetadata`
- `CatalogRegistrationError`, `RebuildStartError`, and `GroupTransitionError`
- `GroupAdoptionClass`, `CatalogAdoptionPlan`, and `CatalogAdoptionError`
- opaque `GroupRebuildHandle` and `GroupCompletionToken`
- `GroupPreparation`
- `registerProjectionCatalog`
- `previewCatalogAdoption`
- `adoptCatalogGroups`
- `lookupProjectionRebuildGroup`
- `beginGroupRebuild`
- `finishGroupRebuild`
- `abandonGroupRebuild`
- `RebuildOptions` and `defaultRebuildOptions`
- `CatalogRebuildError` and `RebuildRunStatus`
- `RebuildRunReport`, `RebuildSourceProgress`, `RebuildAdapterProgress`, and
  `RebuildVerificationProgress`
- `StreamReprojectionRequest`, `StreamReprojectionError`, and
  `StreamReprojectionReport`
- `reprojectStream`
- `startCatalogRebuild`
- `resumeCatalogRebuild`
- `inspectCatalogRebuild`
- `abandonCatalogRebuild`

The catalog group API is the managed rebuild boundary. Preparation derives its
targets and framework reset identities only from a validated catalog, and
promotion requires an opaque completion token from the replay runner. The
runner captures an immutable Kiroku head, globally merges category pages,
commits target writes with durable progress, enforces exact group-slice resume,
and promotes only complete source/adapter/verification evidence. The
targeted stream request requires both a positive page size and a positive
`maxEvents`; the locked stream version is refused against that limit before the
group-wide repair fence is acquired. The one-transaction repair then clears,
replays, verifies, and backfills dedup evidence without changing a shared
checkpoint. The single-read-model functions were removed in 0.28.0.0; the
group lifecycle is the only rebuild path.

## `Keiro.ProcessManager`

Types and functions:

- `ProcessManager (..)`
- `DomainProcessManager (..)`
- `ProcessManagerAction (..)`
- `ProcessManagerResult (..)`
- `DomainProcessManagerResult (..)`
- `PMCommand (..)`
- `PMCommandResult (..)`
- `DomainPMCommandResult (..)`
- `PMStateResult (..)`
- `PoisonPolicy (..)`
- `RejectedCommandPolicy (..)`
- `DispatchFailure (..)`
- `WorkerOptions (..)`
- `defaultWorkerOptions`
- `isTransientStoreError`
- `isTransientCommandError`
- `isRejectionClass`
- `decideForFailures`
- `ackForCommandError`
- `deterministicCommandId`
- `eventAlreadyIn`
- `confirmBenignDuplicate`
- `runProcessManagerOnce`
- `runProcessManagerWorkerWith`
- `runProcessManagerWorker`
- `runDomainProcessManagerOnce`
- `runDomainProcessManagerWorkerWith`
- `runDomainProcessManagerWorker`

Use it for event-sourced coordination across streams. `eventAlreadyIn` is the
idempotency point-lookup pre-check, exported so routers and other callers can
reuse it. `runProcessManagerWorkerWith` accepts `WorkerOptions` for
poison-message policy, transient retry delay, and dispatch metrics; the default
worker finalizes each ack exactly once, retries transient store failures, and
halts deterministic failures.
`ProcessManager.targetProjections` is a list of inline projections for target
events only; `[]` is the default. A non-empty list is for bounded deterministic
writes required by an explicit atomic invariant, subject to the compatibility
fencing limitation above. Reader freshness alone should use asynchronous
projection and a post-commit wait.
`RejectedHalt` is the safe default for target rejections. `RejectedDeadLetter`
persists a dispatch witness before acknowledging, while `RejectedSkip`
acknowledges without one. `confirmBenignDuplicate` proves a duplicate event id
belongs to the intended target stream before it is treated as success.

`DomainProcessManager` keeps the manager's own state/timer path unchanged and
uses a `DomainCommandHandler` for target commands. A handled accepted,
rejection, or no-op appears as `DomainPMCommandHandled`; a confirmed accepted
redelivery is `DomainPMCommandDuplicate`, and a genuine `CommandError` is
`DomainPMCommandFailed`. A duplicate cannot reconstruct the original in-memory
event batch. Domain workers acknowledge typed rejection/no-op as `AckOk` and
bypass `RejectedCommandPolicy`.

Detailed one-shot results retain every handled payload and therefore use
memory proportional to accepted batches returned across the fan-out. Worker
entry points instead summarize each target strictly into only duplicate/failure
information and release handled payloads before dispatching the next target.

## `Keiro.ProcessManager.Reaction`

The additive reaction API makes optional saga advancement, typed domain
outcomes, target dispatch, and timer mutation explicit without changing the
legacy process-manager surface.

Types and functions:

- `ReactiveProcessManager (..)`
- `ReactionPlan (..)`: `NoAdvance` or `AdvanceReaction`
- `FollowUp (..)`: `FollowDispatch`, `FollowSchedule`, or `FollowCancel`
- `ScheduleMode (..)`: `Rearm` or `Once`
- `ReactionStateResult (..)`: `ReactionNotAdvanced`, `ReactionEvaluated`, or
  `ReactionDuplicate`
- `ReactionTimerEffects (..)`, `ReactionError (..)`,
  `ReactiveProcessManagerResult (..)`
- `runReactiveProcessManagerOnce`
- `runReactiveProcessManagerWorkerWith`, `runReactiveProcessManagerWorker`
- `deterministicReactionCommandId`

The main entry points have these public shapes (constraints omitted here for
readability):

```haskell
runReactiveProcessManagerOnce
  :: RunCommandOptions
  -> ReactiveProcessManager input phi rs s ci co targetPhi targetRs targetState targetCi targetCo rejection noOp
  -> RecordedEvent
  -> input
  -> Eff es (Either ReactionError (ReactiveProcessManagerResult (EventStream phi rs s ci co) co rejection noOp (EventStream targetPhi targetRs targetState targetCi targetCo)))

runReactiveProcessManagerWorkerWith
  :: WorkerOptions es msg
  -> RunCommandOptions
  -> ReactiveProcessManager input phi rs s ci co targetPhi targetRs targetState targetCi targetCo rejection noOp
  -> Adapter es msg
  -> (msg -> Maybe (RecordedEvent, input))
  -> Eff es ()

runReactiveProcessManagerWorker
  :: RunCommandOptions
  -> ReactiveProcessManager input phi rs s ci co targetPhi targetRs targetState targetCi targetCo rejection noOp
  -> Adapter es msg
  -> (msg -> Maybe (RecordedEvent, input))
  -> Eff es ()

deterministicReactionCommandId
  :: Text -> Text -> EventId -> StreamName -> Int -> EventId
```

`NoAdvance` performs no saga read or append. `AdvanceReaction` always evaluates
its `followUps`; it adds `onAccepted` only after a non-empty accepted append or
after exact recovery of that append's first-event witness. `ReactionEvaluated`
retains the original typed accepted, rejected, no-op, or eventless outcome;
`ReactionDuplicate` names the recovered witness; and
`ReactionCommandFailed`, `ReactionWitnessMissing`, and
`ReactionWitnessUndecodable` distinguish command failure from corrupt or
missing recovery evidence.

Saga acceptance and its timer subsequence commit in one transaction. Target
commands run afterwards, one transaction per command. Redelivery of an accepted
reaction validates its exact saga witness, skips timer SQL, and retries target
fan-out. Successful target writes deduplicate by manager name, correlation id,
source event id, physical target stream, and zero-based occurrence among
commands to that target. Keep `react` pure and stable for a source event,
including target order and payloads. Dispatch is attempted in declared order,
but failures and replay can make later commands commit before earlier ones.

`NoAdvance` and typed silent outcomes have no persisted receipt, so their
unconditional timer effects may repeat on redelivery or race with another
delivery that accepts. Put effects that must be coupled to acceptance in
`onAccepted`. `Once` preserves any existing row, including terminal rows;
`Rearm` changes only a still-scheduled row. Cancellation changes a scheduled or
ordinary firing row but cannot stop a callback that already claimed it, revive
a terminal timer, or override foreground ownership.

The worker uses the same `WorkerOptions`, acknowledgement, poison, rejection,
retry, dead-letter, and telemetry policies as the legacy process manager. It
strictly retains only duplicate counts and failures during fan-out. The
one-shot runner intentionally returns all detailed target results.

This is a new deterministic-id family. Existing managers do not switch to it
automatically, and it has no positional-id or router-id fallback. Follow the
reaction cutover procedure in [Deploy Ordering](deploy-ordering.md#4-drain-process-manager-and-router-decide-changes).

`keiro-dsl` reaction processes generate this wiring. The generated
`<Process>/Input` module owns the sum type for all declared inputs, and the
generated `<Process>/Process` module exports the pure reaction, reaction version
and fingerprint, `ReactiveProcessManager`, and a worker wrapper around
`runReactiveProcessManagerWorkerWith`. Timer-bearing processes additionally
export typed payloads, `TimerRequest` builders, one process-wide
`TimerWorkerOptions`, and a firing dispatcher. Application code supplies only
the create-once typed decoder:

```haskell
decodeIncidentReactionInput
  :: RecordedEvent
  -> Maybe IncidentReactionInput
```

Pass the generated worker its `RunCommandOptions` and source adapter; do not
rebuild the `ReactionPlan` or manager in a hand-owned module. A generated
`cancel timerName` lowers to `FollowCancel`; the reaction runner performs the
corresponding [`cancelTimerTx`](#keirotimer) in the saga append transaction.
Because a claimed callback cannot be revoked, generated timer targets must still
make late firing benign. See
[Process Managers And Timers](../guides/process-managers-and-timers.md#generated-language-6-reactions)
for complete timer-free and multi-reaction source examples.

## `Keiro.Router`

Types and functions:

- `Router (..)`
- `RouterResult (..)`
- `DeclarativeRouter (..)`
- `DeclarativeRouterResult (..)`
- `RouterSelectionContract (..)`
- `RouterSelectionFailure (..)`
- `RecipientLimit`, `mkRecipientLimit`, `recipientLimitValue`
- `SelectionIdentity (..)`, `SelectionVersion`, `mkSelectionVersion`,
  `selectionVersionValue`, `SelectionFingerprint (..)`
- `SelectionOrder (..)`, `SelectionDedupe (..)`, `RedeliveryPolicy (..)`,
  `PartialDispatchPolicy (..)`, `EmptySelectionPolicy (..)`,
  `SelectionFailurePolicy (..)`
- `normalizeRecipients`
- `emptySelectionDeadLetterReason`, `selectionFailureDeadLetterReason`
- `DomainRouter (..)`
- `DomainRouterResult (..)`
- `runRouterOnce`
- `runRouterWorkerWith`
- `runRouterWorker`
- `runDeclarativeRouterOnce`
- `runDeclarativeRouterWorkerWith`
- `runDeclarativeRouterWorker`
- `runDomainRouterOnce`
- `runDomainRouterWorkerWith`
- `runDomainRouterWorker`
- `deterministicRouterCommandId`

Use it for stateless, effectful fan-out (content-based router / recipient list).
Unlike a process manager, a router resolves its targets *effectfully* (for
example from a read-model `runQuery`) rather than purely from manager state, and
keeps no state stream. `Router.targetProjections` has the same target-only
meaning as the process-manager field: use `[]` for the migration/default path,
or pass the target aggregate's inline projections when router-dispatched writes
must update target read models in the append transaction. `runRouterWorkerWith`
uses the same `WorkerOptions` as process-manager workers. Re-exported from
`Keiro`.

The domain router has the same handled/duplicate/failure distinction and
bounded worker retention as the domain process manager. Target resolution
order, target-identity deterministic IDs, and one transaction per target
follow the standard router contract. Eventless rejection/no-op leaves
no event id, so redelivery evaluates it again.

`DeclarativeRouter` places a closed selection contract around an
application-owned typed query seam. `runDeclarativeRouterOnce` distinguishes
failed, empty, and dispatched selection outcomes. Before dispatch it sorts by
physical target stream, collapses exact duplicate commands, rejects conflicting
commands for one stream, and enforces a positive post-deduplication
`RecipientLimit`. The worker maps empty and selection-failure outcomes through
their independent closed policies. Generated DSL routers use
this surface; the existing `Router` remains the arbitrary effectful fallback.

See [Routers And Effectful Fan-Out](../guides/routers-and-effectful-fan-out.md)
for the DSL syntax, failure-policy matrix, stable-union semantics, and rollout
rules.

## `Keiro.Timer`

Types and functions:

- `TimerId (..)`
- `TimerRequest (..)`
- `TimerRow (..)`
- `TimerStatus (..)`
- `scheduleTimerTx`
- `scheduleTimerOnceTx`
- `cancelTimerTx`
- `claimDueTimer`
- `markTimerFired`
- `countDueTimers`
- `countStuckTimers`
- recovery: `StuckTimerFilter (..)`, `anyStuckTimer`, `findStuckTimers`,
  `requeueStuckTimers`, `requeueStuckTimer`, `cancelTimer`, `deadLetterTimer`
- worker: `TimerWorkerOptions (..)`, `TimerWorkerConfigError (..)`,
  `defaultTimerWorkerOptions`, `mkTimerWorkerOptions`, `runTimerWorker`,
  `runTimerWorkerWith`

Use it for durable timer storage and polling workers. `runTimerWorker` is
`runTimerWorkerWith` at `defaultTimerWorkerOptions`; both take an opt-in
`Maybe KeiroMetrics` as their first argument. The recovery group is the supported
stuck-row runbook — see
[Operations](operations.md#stuck-row-recovery-runbook).
`cancelTimerTx` is the transaction-level form used when cancellation must share
the caller's event-append transaction; it has the same lifecycle and foreground
ownership guards as `cancelTimer`.

## `Keiro.Workflow` and the workflow module family

The durable-execution runtime. It is **not** re-exported from `Keiro`; import the
modules directly, the same way you import `Keiro.Timer` or `Keiro.Outbox`.

- `Keiro.Workflow` — the `Workflow` effect, `step`, `awaitStep`, `patch`,
  `continueAsNew`, `restoreSeed`, `runWorkflow`, `runWorkflowWith`,
  `WorkflowRunOptions (..)`, `defaultWorkflowRunOptions`, `WorkflowOutcome (..)`,
  the journal codec (`workflowJournalCodec`, `WorkflowJournalEvent (..)`), and
  `workflowStreamName`.
- `Keiro.Workflow.Sleep` — `sleepNamed` / `sleep` and `runWorkflowTimerWorker`.
- `Keiro.Workflow.Awakeable` — `awakeableNamed` / `awakeable`,
  `signalAwakeable`, `cancelAwakeable`, and opaque `AwakeableId` rendering.
  Fresh ids are allocated randomly, journaled, and must be published from the
  returned value rather than reconstructed from workflow coordinates.
  For [reviewed decisions](durable-workflows.md#resolving-a-reviewed-awakeable),
  `reviewAwakeable` returns a serializable `ReviewedAwakeable` or a
  `GuardRefusal`. `prepareGuardedAwakeableSignal` takes a tracer option, the
  saved target, a JSON-encodable answer, a `WakeCandidate` receipt callback
  and a final veto check. The resulting transaction returns a `GuardFailure`
  or a provisional event ID. Confirm the application receipt in a fresh
  primary transaction before reporting a winner or acknowledging a timer.
- `Keiro.Workflow.Child` — `spawnChild`, `awaitChild`, `cancelChild`.
- `Keiro.Workflow.Resume` — `resumeWorkflowsOnce`, `runWorkflowResumeWorker`,
  `runWorkflowResumeWorkerPush`, `WorkflowResumeOptions (..)`,
  `defaultWorkflowResumeOptions`, `WorkflowRegistry`, `WorkflowDef (..)`,
  `ResumeSummary (..)`.
- `Keiro.Workflow.Instance` — instance rows, lease state, and the supported
  operator recovery API `resurrectFailedWorkflow`.
- `Keiro.Workflow.Snapshot` — `workflowStateCodec`, the fixed-shape-hash snapshot
  discriminant for the accumulated step-result map.
- `Keiro.Workflow.Types` — `WorkflowName`, `WorkflowId`, `StepName`, `PatchId`,
  `AwakeableId`, `ChildHandle`, and the reserved step-name prefixes.
- `Keiro.Workflow.Gc` — `WorkflowGcPolicy (..)`, `WorkflowGcSummary (..)`,
  `gcWorkflowsOnce`, `runWorkflowGcWorker`: the operator-scheduled retention
  sweep over terminal instances.
- `Keiro.Workflow.Schema`, `.Awakeable.Schema`, `.Child.Schema` — the SQL layer
  over `keiro.keiro_workflows`, `keiro.keiro_workflow_steps`, `keiro.keiro_awakeables`, and
  `keiro.keiro_workflow_children`, for operational tooling.

Use it for long-running processes that read as one function with in-line waits.
See [Durable Workflows](durable-workflows.md) for the authoring surface and the
[guide](../guides/durable-workflows.md) for a worked example.

## `Keiro.Wake`

Types and functions:

- `WakeSignal (..)` — a newtype over its one field,
  `waitForWake :: Int -> IO WakeReason` (the argument is the fallback timeout in
  microseconds)
- `WakeReason (..)` — `WokenByNotify` or `WokenByTimeout`
- `wakeSignalFromStore`
- `neverWake`

Use it to replace a worker's fixed poll sleep with "wait until an append
notification arrives or a fallback timeout elapses". It duplicates the broadcast
channel of Kiroku's existing per-store listener, so push adds no new database
connections, and the fallback keeps correctness on a dropped notification.

## `Keiro.Subscription.Shard`

Types and functions:

- `WorkerId (..)`, `freshWorkerId`
- `acquireOwnedBuckets`, `renewOwnedBuckets`, `relinquish`
- `ensureShards`, `ownershipSnapshot`
- `resizeShardCount`, `resizeShardCountTx`, `ShardCountResizeReport (..)`
- `ShardResizeActiveLeases (..)`, `ShardCountMismatch (..)`
- `Keiro.Subscription.Shard.Worker` adds `runShardedSubscriptionGroup`
- `Keiro.Subscription.Shard.Schema` holds the `keiro.keiro_subscription_shards` SQL

Use it to run a pool of identical workers over one Kiroku consumer group: each
bucket is leased, so the pool re-divides automatically when a worker joins,
leaves, or dies, with no external coordinator.

Before changing a bucket count, stop every reader and relinquish all lease
owners. Build a size with Kiroku's `mkConsumerGroupSize`, then call
`resizeShardCount`. The transaction variant composes with application SQL. Both
checkpoint and lease changes commit or roll back together; all members resume
at the previous minimum, so replay is possible and handlers need idempotence.
Any recorded owner blocks resize, including expired owners. A mismatched startup
refuses before changing rows. See [ADR-50](../adr/0050-shard-resize-composes-public-checkpoints-with-stopped-lease-rows.md).

Sharded readers use Kiroku's default stop-on-undecodable policy. Decode failures
are deterministic; worker startup refusals report `ShardReaderStartupFailed`.

## `Keiro.DeadLetter`

Types and functions:

- `DispatcherKind (..)`
- `DispatchDeadLetter (..)`
- `DispatchDeadLetterRecord (..)`
- `recordDispatchDeadLetter`
- `listDispatchDeadLetters`

Use it to persist and inspect process-manager/router target rejections when a
worker deliberately selects `RejectedDeadLetter`.

## `Keiro.DeadLetter.Replay`

Types and functions:

- `ReplayOutcome (..)`
- `ReplayResult (..)`
- `DeadLetterRecord (..)`
- `listSubscriptionDeadLetters`
- `replaySubscriptionDeadLetters`

Use it for repeatable operator replay of Kiroku subscription dead letters. The
caller supplies domain decoding/handling and classifies fresh versus duplicate
work; stored rows are retained.

## `Keiro.Integration.Event`

The canonical cross-context integration-event envelope. Exports the envelope
type, `IntegrationContentType (..)`, `SchemaReference (..)`, `TraceContext (..)`,
`IntegrationEventError (..)`, `encodeJsonIntegrationEvent`,
`decodeJsonIntegrationEvent`, `integrationPayload`, `integrationHeaders`, the
`header*` Kafka-header name constants, `contentTypeText`, and `parseContentType`.

Use it to construct and serialize events published across bounded contexts.

## `Keiro.Outbox`

Transactional outbox. Re-exports `Keiro.Outbox.Types` and `Keiro.Outbox.Identity`, and exports
`enqueueOutboxTx`, `claimOutboxBatch`, `OutboxClaim (..)` and `outboxClaim` (the id and
`attempt_count` a claim returned; every finalization is fenced on both),
`markOutboxSent` (takes an `OutboxClaim`),
`lookupOutbox`, `listOutbox` (every row of a source; for tests), `OutboxPage (..)` and
`listOutboxPage` (one bounded page in `enqueue_seq` order, continued with `after`),
`freshOutboxId`, `enqueueIntegrationEventTx`,
`IntegrationProducer (..)`, `IntegrationEventDraft (..)`, `freshIntegrationEvent`,
`draftToEvent`, `deriveProducerIdentity`, `enqueueProducerEventTx`,
`recordProducerEnqueueOutcome`, `PublishOutcome (..)`,
`publishClaimedOutbox`, `outboxMaintenancePass`, and `sampleOutboxBacklog`.
`IntegrationProducerConfigError (..)`, `mkIntegrationProducer`,
`requeueStuckOutbox`, `countOutboxBacklog`, and `garbageCollectSent` complete the
surface. `Keiro.Outbox.Kafka` adds the Kafka producer adapter.

Use it to commit side-effect intents in the write transaction and publish them
asynchronously with per-key ordering, backoff, dead-lettering, and a separate
maintenance pass for crashed-worker reclamation and backlog sampling.

The canonical producer helper derives stable source-event identity and returns a typed result:

```haskell
enqueueProducerEventTx
  :: IntegrationProducer e
  -> RecordedEvent
  -> Word32
  -> IntegrationEventDraft
  -> Tx.Transaction ProducerEnqueueOutcome
```

Use emission index zero for a single-draft mapper. Missing source provenance defaults from the
recorded event. Outcomes are `ProducerInserted`, `ProducerDuplicateIdentical`, and
`ProducerIdentityConflict`; conflicts contain field classes, never payload values. Handle a
conflict in the same checkpoint transaction and call `recordProducerEnqueueOutcome` after the
runner returns. `freshIntegrationEvent` creates an envelope with a new TypeID. Use
`enqueueProducerEventTx` when retrying work from a recorded producer event. The historical
random-ID cutover is documented in [the outbox guide](outbox.md).

## `Keiro.Outbox.Identity`

Pure, frozen producer identity and content comparison. Exports `ProducerEventKey (..)`,
`ProducerIdentity (..)`, `ProducerEnqueueOutcome (..)`, `ConflictField (..)`,
`producerIdentityBytes`, `deriveIdentity`, `producerContentDigest`,
`differingContentFields`, and `normalizeProducerEvent`. Producer identities use a versioned,
length-prefixed tuple and SHA-256; the outbox ID is UUIDv8 and the message ID is opaque text.
The producer-config adapter `deriveProducerIdentity` lives in `Keiro.Outbox`.

## `Keiro.Inbox`

Idempotent inbox. Re-exports `Keiro.Inbox.Types` and exports
`lookupInbox`, `listInbox` (every row of a source; for tests), `InboxPage (..)` and
`listInboxPage` (one bounded page in `dedupe_key` order), `listCompletedInboxGcCandidates` (read-only
retention preview), `garbageCollectCompleted`, `countInboxBacklog`,
`sampleInboxBacklog`, `markFailedTx`, `runInboxTransaction`,
`runInboxTransactionWithKey`, `runInboxTransactionWith`,
`runInboxTransactionBatch`, the bounded-retry family
(`runInboxTransactionWithRetries`, `runInboxTransactionWithRetriesWith`,
`runInboxTransactionWithRetriesKey`), and the no-`Store` delegated-idempotence
wrappers `runInboxDelegated`, `runInboxDelegatedWithRetries`, and
`runInboxDelegatedBatch`, whose handlers return `DelegatedOutcome` and write no
inbox row. `Keiro.Inbox.Delegated` exports the safe handler adapters
`delegatedEventId`, `DelegatedCommandError (..)`, `delegatedCommand`, and
`delegatedFromPMCommand`, plus the typed no-op adapter `delegatedDomainCommand`
with `delegatedNoOpReceiptKey`, `DelegatedNoOpReceipt (..)`,
`DelegatedDomainResult (..)`, and `DelegatedDomainCommandError (..)`; it writes a
completed inbox row only to acknowledge a replay-stable typed no-op.
`Keiro.Inbox.Schema` additionally exports `insertCompletedStrictTx` and
`CompletedInsert (..)`. `Keiro.Inbox.Kafka` adds the Kafka consumer adapter.

Use it to deduplicate inbound integration events by `(source, dedupe_key)`. See
[Idempotent Inbox](inbox.md#delegated-idempotence) for when the downstream
receipt can own idempotence instead.

## `Keiro.Telemetry`

OpenTelemetry instrumentation. Exports span helpers, W3C trace-context
propagation, semantic-convention attribute-name constants, `KeiroMetrics`,
`newKeiroMetrics`, and `record*` helpers for the `keiro.*` metric instruments.
Process-manager and router workers can record `keiro.dispatch.failed`,
`keiro.dispatch.duplicates`, and `keiro.dispatch.poison` through
`WorkerOptions.metrics`.

Outcome-aware command spans add `keiro.command.decision`, whose complete value
set is `accepted`, `rejected`, and `no_op`. The
`keiro.command.decisions` counter uses the same bounded dimension. Application
rejection/no-op payloads are never labels, error classes, span descriptions, or
dead-letter reasons, and typed rejection/no-op keeps successful span status.

The projection gauge `keiro.projection.global_position_distance` measures from
the newest visible event to the slowest durable subscription member in units
of `{position}`. A caught-up projection reports zero after tail hard-deletion.

## `Keiro.Inspection.Aggregate`

An application mounts an explicit `AggregateInspectors` catalog. Each descriptor
pairs a validated event stream and category with a display encoder; snapshot
serialization is not implicitly a display contract. `inspectAggregate` returns
folded state, its exact `state_version`, hydration source, snapshot health and a
Kiroku history reference. Deleted streams expose metadata without hydration.
`history.head_version` is a separately observed head and can differ from the
folded version under concurrent writes. Raw event browsing remains Kiroku's.

`listAggregates` examines one raw stream page, with a limit of 1..500. Rejected
membership rows count as `skipped`; an empty display page can still have a
`next_cursor`. Continue until that cursor is absent. Cursors bind the inspector,
category and last raw row; an oversized continuation fails explicitly.
`snapshotStatusFor` reads metadata and an advisory snapshot without hydration.
Snapshot age uses the accompanying database `observed_at` clock; its metadata
and the hydrated state are observations rather than an atomic snapshot.

`Keiro.Command.hydrateWithSource` shares ordinary hydration's replay and fallback
logic. `inspectionRunCommandOptions` disables sampled verification and telemetry.
The ordinary `hydrate` entry point keeps its result type and constructs no source
report. `Keiro.Snapshot.Schema.observeSnapshotRow` adds a database clock to the
inspection lookup; runtime snapshot lookup is unchanged.

`inspectAggregateAt inspector aggregateId (StreamVersion n)` asks for an
inclusive, positive bound. On live success, `AggregateView.atVersion` is
`Just (StreamVersion n)`. JSON `at_version`, `state_version` and `stream_version`
all equal `n`, even at the head. Head reads via `inspectAggregate` omit
`at_version`. For a deleted stream any positive bound is echoed alongside
the observed stream version and null state, state version, label and hydration.

`Keiro.Command.hydrateThroughWithSource` only uses a compatible, decodable
seed at or below the bound. A newer seed produces `SnapshotAheadOfBound`
on full replay. The deployed transducer, decoders and upcasters determine
the result. `validateAggregateVersion` rejects nonpositive bounds before
lookup. `inspectionErrorCode` gives stable [refusal codes](operations.md#inspecting-aggregates)
for invalid, above-head, unfinished and hidden prefixes. Replay failures
at the actual head remain hydration failures.

With `AppHooks.aggregates = Just catalog`, ops mounts `aggregate types`,
`aggregate list --name NAME [--limit N] [--after CURSOR]`,
`aggregate snapshot --name NAME --id ID` and
`aggregate show --name NAME --id ID [--at-version N]`. All four are read-only.
The last command maps to `GET /aggregate/show?name=NAME&id=ID&at_version=N`
when bounded.

## `Keiro.Ops` (package `keiro-ops`)

Embeddable and standalone operational command tree. The database-only surface
includes `stream subscriptions`, which returns Kiroku's authoritative
`store_position`, Keiro's reachable `visible_store_head`, and every durable
checkpoint in subscription/member order. `projection position --subscription
NAME` returns the same two heads plus matching `members`,
`minimum_checkpoint_position`, and `maximum_global_position_distance`; every
distance uses the visible head. Missing subscriptions have an empty member array
and null summaries. Both commands are read-only, use
`subscriptionCheckpointInventory` plus `storeHeadPosition`, and are available
without an `AppHooks` capability.

Build application capabilities by updating `emptyAppHooks`. `aggregates` and
`processManagers` mount typed inspection catalogs, `workflowResume` and
`timerFire` mount executable recovery behavior, and `replayAudit` and
`projectionCatalog` mount candidate-code validation/rebuild operations. Pure
`aggregate types` and `pm types` list mounted descriptors. `OpsOutcome` includes
`InspectionFailed` for structured inspection errors and `InternalFailure` for a
store, pool or session error whose text is for the operator only; exhaustive
embedders must handle both. `commandErrorCarriesStoreDetail` says whether a
`CommandError` belongs to the second kind. The optional HTTP package uses these same hooks.

`serviceTopology` mounts an application's committed keiro-dsl service topology
(`Keiro.Ops.Topology`, re-exported from `Keiro.Ops`). `decodeServiceTopology ::
ByteString -> Either Text ServiceTopologyDocument` accepts the schema ids
`keiro-dsl/service-topology/1` and `/2` and checks `service`, `generator.version`,
each member's `path` and `sha256`, and every node kind, edge endpoint kind and
relation against the declared id. It ignores additional fields and keeps the exact
bytes. `loadServiceTopology :: FilePath -> IO (Either Text ServiceTopologyDocument)`
returns I/O and decode failures as `Left` with the path. The opaque document exposes
`serviceTopologySchemaId`, `serviceTopologyBytes`, `serviceTopologyValue`,
`serviceTopologyDigest` (`sha256:` and lowercase hex of the bytes) and
`serviceTopologySummary`. With the hook, `topology show` and `topology summary` are
reads. `runCommandWithReadEncoding` pairs `show` with the mounted bytes so HTTP
hosts return them unchanged. `Keiro.Ops.Http.Host` adds `HostOptions.topology`,
the `--topology FILE` flag, `loadHostTopology` (decoding bounded by the response
limit) and `HostStartupError`.

`pgmq dlq read|redrive|archive|purge --queue NAME` operates a Keiro job's
dead-letter queue without a hook. `read` decodes visible entries, including
`original_headers`. All four operations are mutations: `read` reserves entries
for 30 seconds and increments read counts, so it too previews and exits 1
without `--force`. Forced `purge` calls the
guarded `purgeDlq` and fails without deleting when an inspection left rows
hidden: the global `--force` authorizes the purge after preview but does not
bypass that refusal. See [Operations](operations.md#pgmq-dead-letter-queues).

## `Keiro.ReplayAudit`

Read-only real-log replay gate. Exports:

- `AuditMode (..)` — `AuditFull` and affected-event `AuditTargeted`, plus
  `AffectedSet`
- `AuditBudget (..)` / `defaultAuditBudget` — resumable scan controls
- `AuditTarget (..)`, `SomeAuditTarget (..)`, `streamInCategory` — typed targets
- `AuditOutcome (..)` (`ReplayOk` / `ReplayFailed` / `SeedDivergence`),
  `StreamAuditResult (..)`, `AuditReport (..)`
- `auditStream`, `auditStreams`, `renderAuditReport`, and `auditExitCode`
  (`0` clean, `1` on any failure or divergence)

Generated DSL services expose one context-wide
`Generated.<Context>.ReplayAudit.auditTargets` assembly.

## `Keiro.Migrations` (package `keiro-migrations`)

Native `pg-migrate` component and the standard `keiro-migrate` executable.
Exports `keiroMigrations` and `frameworkMigrationPlan`.
`Keiro.Migrations.History.Codd` exports the exact legacy evidence and combined
Kiroku/Keiro import mapping used during cutover.

Use it to compose Kiroku first and Keiro second, apply or strictly verify the
plan, and import an existing shared Codd ledger without replaying SQL.

## `Keiro.PGMQ.*` (package `keiro-pgmq`)

Postgres-native work queues over PGMQ, used by DSL `workqueue` / `dispatch`
nodes and available directly:

- `Keiro.PGMQ` — the umbrella module.
- `Keiro.PGMQ.Job` — `Job (..)`, `RetryPolicy (..)`, `defaultRetryPolicy`,
  `mkRetryPolicy`, `JobPolling (..)`, `JobOrdering (..)`, `JobTuning (..)`,
  `AdapterTelemetry`, `defaultAdapterTelemetry`, `TraceCorrelation (..)`, and
  the job runner. `JobTuning.telemetry` defaults to `ParentAndLink`; select
  `LinkOnly` for independent delayed/retried processing traces. Every `Job` declares `jobOrdering` (`Unordered`,
  `FifoThroughput`, `FifoRoundRobin`, or `FifoHeads`); explicit tuning must match
  it, and a mismatch, invalid raw tuning, or a legacy FIFO batch above one throws
  `JobConsumptionConfigError` before any read. `FifoHeads` is the strict per-group
  barrier over PGMQ grouped-head reads and batches one head per group.
  `mkPartitionSpec` validates partitioned-queue settings before database access
  and returns `PartitionSpecConfigError`; the raw `PartitionSpec` constructor
  remains for server-specific values.
- `Keiro.PGMQ.Codec` — `aesonJobCodec` (raw) and `keiroJobCodec` (the versioned
  `{v,t,data}` envelope whose `JobPayloadFromFuture` result drives the
  workers-before-producers rollout rule).
- `Keiro.PGMQ.Dlq` — `readDlq` returns `DlqEntry` values (including
  `originalHeaders`); `redriveDlq` republishes with those original headers;
  `archiveDlq`, `archiveDlqEntries` (exact inspected IDs), `archiveDlqEntry`,
  and `archiveDlqEntryById` retain rows; `purgeDlq` returns `PurgeDlqResult`
  (`PurgeDlqPurged` or `PurgeDlqBlocked` when inspected rows are still hidden);
  `purgeDlqForce` is the unconditional escape hatch.
- `Keiro.PGMQ.Runtime` / `Keiro.PGMQ.Metrics` — worker wiring and instruments.

The package uses the [PGMQ family](mori://shinzui/pgmq-hs)
`>=0.7.0.0 && <0.8`,
[shibuya-pgmq-adapter](mori://shinzui/shibuya-pgmq-adapter/packages/shibuya-pgmq-adapter)
`^>=0.19.0.0`, and [shibuya-core](mori://shinzui/shibuya/packages/shibuya-core)
`^>=0.13.0.1`. Apply PGMQ migration 0007 before queue traffic and retain polling
for partitioned queues, which no longer emit insert notifications.
Grouped-head FIFO (`FifoHeads`) additionally needs a deployed PGMQ extension 1.12
or later; other orderings add no server requirement.

See [Work Queues](work-queues.md) for the authoring and operations reference,
and [Deploy Ordering](deploy-ordering.md#3-upgrade-versioned-job-workers-before-producers)
for the queue-payload rollout rules.

## `Keiro.Dsl.*` (package `keiro-dsl`)

The supported library interface is these twenty modules. Only they are covered
by the package versioning policy: removing one, or removing or changing an
export of one, is a major version, and adding one is a minor version.

| Use | Modules |
| --- | --- |
| Parse and print | `Keiro.Dsl.Frontend`, `Keiro.Dsl.Parser`, `Keiro.Dsl.PrettyPrint`, `Keiro.Dsl.Syntax`, `Keiro.Dsl.Grammar`, `Keiro.Dsl.Expression`, `Keiro.Dsl.Source`, `Keiro.Dsl.SourceIndex` |
| Language and check | `Keiro.Dsl.LanguageVersion`, `Keiro.Dsl.SemanticContract`, `Keiro.Dsl.TypeGraph`, `Keiro.Dsl.Validate`, `Keiro.Dsl.CheckReport` |
| Diff | `Keiro.Dsl.Diff`, `Keiro.Dsl.DiffReport`, `Keiro.Dsl.WorkspaceDiff` |
| Compose and topology | `Keiro.Dsl.Workspace`, `Keiro.Dsl.Composition`, `Keiro.Dsl.Topology` |
| Historical codec comparison | `Keiro.Dsl.CodecCompare`, which modules generated by `scaffold --codec-comparison` import |

The list is a documented contract, not a compiler boundary. The package
description names the twenty modules. The other 42 exposed modules (the
scaffolder and its ledgers, the harness and conformance-package emitters, and
analyses such as `Keiro.Dsl.SemanticImpact`, `Keiro.Dsl.Coverage` and
`Keiro.Dsl.ExplainBindings`) still compile when imported. Each one's module
header says it is internal to keiro-dsl and not covered by the versioning
policy, so it may change or disappear in any release. `just
dsl-api-boundaries` checks the list, the description and the headers against
each other. The command line is the supported way to generate code and to get
coverage, binding and semantic-impact reports. See
[ADR-72](../adr/0072-the-keiro-dsl-library-is-a-named-module-list-and-scaffold-ledgers-are-a-frozen-row-contract.md).

`Keiro.Dsl.Expression` exposes the checked scalar resolver and its typed roots,
required projections, literals, arithmetic evidence, and stable expression
diagnostics; consumers should use that resolver rather than reconstructing
capability rules from the raw grammar AST. `Keiro.Dsl.Diff` exports
`FoldSurfaceError` and `renderFoldSurfaceError`, the failure `diffSources` and
`diffServices` return.

The grammar has projection-target, rebuild-group, projection-owner,
query-binding nodes, typed workqueue fields, and atomic read-model query
input/result clauses. `scaffold` lowers those mapped expressions in queue
payload and read-model query-contract modules through one codec-agnostic type
planner. It derives typed inline and aggregate-catalog consumers only from
authoritative private-event roots, and keeps groups, targets, observing read
models, and heterogeneous sources in a separate operational relation. It lowers
the checked catalog into one `Generated.<Context>.ProjectionCatalog` facade
backed by `Keiro.Projection.Catalog` and `Keiro.ReadModel.Rebuild`. The facade
exports the validated catalog, deterministic inventory and registration views,
typed inline projection sets, `projectionCatalogQuerySupplies`, source-selected
inline views, and group-scoped rebuild starters. Validation, scaffold planning,
diff, ledgers, and harness generation share one query-owner analysis, so
consumers should not derive suppliers from backing targets or declaration
order. The paired `<Context>.ProjectionCatalog.ProjectionCatalogHoles` file is
create-once and contains application-owned live/replay apply, category decode,
and idempotency functions. `keiro-dsl diff`, its replay-impact report, and the
standalone and workspace scaffold ledgers expose the same stable catalog
identities; consumers should not reconstruct a second inventory from generated
module names.

Projection owners declare `delivery = inline | subscription`.
Catalog-bound read models declare `freshness = immediate`,
`freshness = wait-for-head entire-log`, or
`freshness = wait-for-head category "name"`; they do not declare `feed`,
`subscription`, `consistency`, or `scope`. The checked supplier relation derives
the optional durable cursor and rejects an unreachable or ambiguous head wait.
`ProjectionDeliveryChanged` and `QueryFreshnessChanged` report the two evolution
axes independently.

In the public AST, `ProcessNode` carries `body :: ProcessBody`
(`ReactionProcessBody`), `IntakeNode` has `idempotence :: IdempotenceMode`,
`WqOrdering` has `WqFifoHeads`, and `TypeExpr` has `TKeyedMap`. `ContractType` is
`CScalar ContractScalarType | CList ContractScalarType`; `CDeclaredId` and
the other scalar constructors belong to `ContractScalarType`. Mapped construction
has optional write-lift fields and checked expression nodes; since 0.22.0.0 the
AST also has `AggregateStructuralEnum`, `StructuralEnumEqualityGuards`,
`StructuralProjection.rootEnum`, and, in the internal scaffold and workspace
ledger records, `structuralEnumEqualities`. Exhaustive matches and direct construction must
handle these fields and cases. The [DSL changelog](../../keiro-dsl/CHANGELOG.md)
and the [upgrade blueprint](../../blueprints/keiro-upgrade/README.md)
list source API adaptations.
`checkReport` and `workspaceCheckReport` take a `CheckedService`.

Most applications use the executable instead: `parse`, `check`, `scaffold`,
`diff --since`, `topology`, and `new <kind>`. The newer opt-in workflows include
`check --explain-bindings`, `check|diff --coverage-report`,
`diff --gate|--explain|--report-out`, repeatable `check|diff --deny CODE`, and
`scaffold --codec-comparison ... --comparison-out ...`. See
[Keiro DSL Reference](keiro-dsl-reference.md).

## Bounded runtime inspection

`Keiro.Workflow.Inspection` supplies cursor-bound workflow list, journal, step,
child and awakeable pages. `Keiro.Inspection.Aggregate` reads application-described
state and snapshot health. `Keiro.ProcessManager.Inspect` supplies manager
state, live input candidates and optional legacy provenance. Capture is explicit
through `RunCommandOptions.inspectionProvenance`; the default preserves the
ordinary metadata path. `processManagerInspector` and
`domainProcessManagerInspector` cover hand-written positional managers;
`reactiveProcessManagerInspector` supplies reaction state, live input candidates
and pending timers through the same command catalog. Direct inspector records
require `provenanceMode`: positional helpers use `ReadPositionalProvenance` and reaction
helpers use `NoReactionProvenance`, with no positional metadata decode or evidence
probes. Hand-written positional managers remain supported under
[ADR-49](../adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md).
The stored capture family is `legacy-positional-v1`; the string is frozen even
though the Haskell names no longer say "legacy". Reaction provenance remains
unavailable.

`Keiro.Timer` supplies pending-timer pages; `Keiro.ReadModel.Rebuild` supplies
bounded projection-group status pages. Shard observations report lease state
against their database clock. These owner APIs are shared by CLI, HTTP and feeds.

The optional `keiro-ops-http` package exports `Keiro.Ops.Http`: construct
`opsApplication` or `opsApplicationWithFeeds` once in IO with a dedicated
inspection pool. Scope `withFeedHandle` around the server lifetime. HTTP and
feed reads share admission and deadlines; an idle handle owns no wake cursor.
`Keiro.Ops.Http.Compose` mounts already allocated owner applications under stable
prefixes while preserving their responses and WebSocket protocols. Every request's `Host` must be on
`OpsHttpConfig.allowedHosts` (default `defaultAllowedHosts`: `localhost`, `127.0.0.1`,
`[::1]`, any port) or it is refused with 421 `host_not_allowed`.
`Keiro.Ops.Http.Cors` exports the policy: `hostAllowed`, the `hostGuard` middleware,
`validateAllowedHosts`, `hostNotAllowedResponse`, and `originAllowed`, whose first
argument is now the host list. `ComposeConfig` is a record of `allowedOrigins` and
`allowedHosts`, and `ComposeError` gains `InvalidAllowedHosts`.
`Keiro.Ops.Http.Host` exports `effectiveAllowedHosts` and `allowedHostsForBind`. `GET /health` is
liveness (no permit, no SQL); `GET /ready` verifies the schema under admission. A
command that fails with `Keiro.Ops.Render.InternalFailure` (database detail) answers
500 `store_error` with a fixed message.
See [Serve Keiro Ops over HTTP](../guides/serve-keiro-ops-over-http.md),
[Stream Keiro Inspection Views](../guides/stream-keiro-inspection-views.md) and
[Compose Runtime Inspection Surfaces](../guides/compose-runtime-inspection-surfaces.md).

## `Keiro.Prelude`

Project prelude used by Keiro modules. Application code may import it when
following the repository's style, but it is not required to use Keiro.
