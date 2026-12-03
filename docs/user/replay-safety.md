---
type: Explanation
title: Replayability Safety
description: Explain the replay-safety guarantee, its limits, and the ValidatedEventStream boundary.
docId: DOC-20
tags: [keiro, replay, validation, event-streams]
generated:
  by: process:codex
  at: 2026-10-13T23:30:33Z
---

# Replayability Safety

Keiro is an event-sourcing runtime: before a command is applied, the aggregate's
current state is rebuilt by replaying its stored events through a pure Keiki
state machine. A stream is replay-safe when every piece of command input that
changes state is also recoverable from the events the command emitted. If a
transition reads command data and updates registers or state without emitting an
event that carries that data, the live decision can differ from the decision
made after a restart, snapshot rebuild, or full event-log replay.

Keiro enforces this at the command boundary. Public command runners do not
accept a bare `EventStream`; they require a `ValidatedEventStream`. A
`ValidatedEventStream` can only be built by the validation constructors in
`Keiro.EventStream.Validate`, so an unchecked event-stream record cannot reach
`runCommand`, `runCommandWithSql`, `runCommandWithSqlEvents`,
`runCommandWithProjections`, process managers, or routers.

## The Guarantee

`mkEventStream` runs Keiki's default structural validation over the stream's
transducer and returns either warnings or a runnable value:

```haskell
mkEventStream
  :: (Bounded s, Enum s, Ord s, Show s)
  => Text
  -> EventStream (HsPred rs ci) rs s ci co
  -> Either [EventStreamWarning] (ValidatedEventStream (HsPred rs ci) rs s ci co)
```

The default check rejects:

- hidden input: a transition reads command input that is not represented in the
  emitted event stream;
- an unrecoverable head: the first emitted event does not identify a unique
  transition for replay;
- ambiguous inversion: one observed event can invert to multiple transitions;
- unguarded input reads: a transition reads fields without first selecting the
  matching command constructor;
- state-changing epsilon edges: an output-free transition changes durable
  state that events cannot reconstruct;
- nondeterministic guards: more than one transition could match the same folded
  state and command;
- statically dead edges: a transition appears unreachable under the structural
  analysis;
- opaque guards that the structural analysis cannot prove safe;
- incoherent snapshot configuration: a snapshot policy is enabled but
  `stateCodec = Nothing`;
- a snapshot codec that throws while encoding the initial state/register file,
  including uninitialized `emptyRegFile` slots.

The check is pure and solver-free. It runs before the stream is used, not while
events are being appended. Once construction returns `Right validated`, command
runners can hydrate, decide, append, and snapshot with the validated stream.

## Recommended Wiring

Keep the raw record under a `...Def` name and expose the runnable value under the
ordinary stream name:

```haskell
type OrderEventStream =
  EventStream (HsPred OrderRegs OrderCommand) OrderRegs OrderState OrderCommand OrderEvent

type ValidatedOrderEventStream =
  ValidatedEventStream (HsPred OrderRegs OrderCommand) OrderRegs OrderState OrderCommand OrderEvent

orderEventStreamDef :: OrderEventStream
orderEventStreamDef =
  EventStream
    { transducer = orderTransducer
    , initialState = NotStarted
    , initialRegisters = RNil
    , eventCodec = orderCodec
    , resolveStreamName = Stream.streamName
    , snapshotPolicy = Never
    , stateCodec = Nothing
    }

orderEventStream :: ValidatedOrderEventStream
orderEventStream =
  case mkEventStream "order" orderEventStreamDef of
    Right stream -> stream
    Left warnings -> error ("order stream is not replay-safe: " <> show warnings)
```

Application startup code can handle `Left` explicitly and fail the process with a
clear diagnostic. Generated code and test fixtures may use
`mkEventStreamOrThrow` when a sibling test or harness proves validation stays
clean:

```haskell
orderEventStream :: ValidatedOrderEventStream
orderEventStream =
  mkEventStreamOrThrow "order" orderEventStreamDef
```

The typed stream handle still uses the raw `EventStream` type as its phantom tag:

```haskell
orderStream :: OrderId -> Stream OrderEventStream
orderStream orderId =
  stream ("order-" <> orderIdText orderId)
```

That means existing stream handles and `CommandResult (EventStream ...)` result
types keep their storage meaning. Only the value passed to a runner is the
validated wrapper.

## Using A Validated Stream

Command runners accept the validated value:

```haskell
submitOrder orderId command =
  runCommand
    defaultRunCommandOptions
    orderEventStream
    (orderStream orderId)
    command
```

The same rule applies to higher-level write-side APIs:

- `runCommandWithSql` and `runCommandWithSqlEvents`;
- `runCommandWithProjections`;
- `ProcessManager.eventStream` and `ProcessManager.targetEventStream`;
- `Router.targetEventStream`.

If a bare `EventStream` record is passed to one of those APIs, the program does
not type-check because the runner expects `ValidatedEventStream`.

## When Validation Fails

Validation returns labelled `EventStreamWarning` values. A hidden-input warning
usually means the aggregate changed internal state from command-only data without
emitting an event that contains enough information to replay that change.

The usual fix is to emit a domain event that records the state-changing facts.
For example, if `PlaceOrder` writes a `customerId` register, emit an
`OrderPlaced { customerId = ... }` event and replay that event into the same
register. Do not fix a hidden input by disabling the check; doing so weakens the
replayability guarantee.

`mkEventStreamWith` exists for rare cases where an optional structural warning
is known to be benign and documented. Head recoverability and state-changing
epsilon validation are force-enabled at Keiro's durable boundary, regardless of
the supplied options. Use the explicitly unsafe `mkEventStreamUnchecked` only
in tests or emergency forensics, never for a production stream.

## What Keiro Does Not Prove

Replayability safety is one part of operational correctness. Keiro still expects
application code to preserve these properties:

- command values should be deterministic data, not live reads from clocks,
  random generators, or external services inside the transducer;
- event codecs and upcasters must decode every stored event version; Keiro has
  no mechanism for declaring an old version unsupported;
- explicit event ids are still needed for externally retried command submissions
  and integration boundaries;
- async projections, inbox handlers, outbox publishers, and timer firing
  functions must remain idempotent because those workers are at-least-once;
- snapshots are an optimization only. A corrupt or incompatible snapshot falls
  back to full event replay, so replay from events must remain correct;
- a fold change outside the snapshot discriminator — notably a hand-written
  edit with no new `FoldVersion`, or a generated Holes-only edit with no
  declared snapshot codec-version bump — can accept a stale snapshot seed;
- a deprecated event is not necessarily replayable. Removing its emitting
  transition leaves already-stored events with no inverting edge even when they
  still decode.

## Replay Safety Over Time

Validation proves that the machine being constructed is internally replay-safe
now. It does not prove that today's machine interprets yesterday's stored log
the same way yesterday's machine did.

Keiki uses one edge set for both live decisions and replay. During replay it
inverts each stored event back to a command, selects an edge, re-checks the
guard against the folded state, and applies that edge's writes. Editing a
guard, output, update, target, or transition mode therefore changes the meaning
of existing history. Removing an emitting transition can make hydration fail
with `HydrationReplayFailed HydrationNoInvertingEdge`. A change can also remain
invertible but silently apply different register writes.

Keiro's evolution gates make the detectable parts explicit:

- DSL-visible fold edits produce `AggFoldSurfaceChanged`, and the snapshot
  discriminator automatically invalidates old seeds for generated services.
  Hand-written services should use `defaultStateCodecWithFold` and change its
  `FoldVersion`; generated Holes-only fold changes must still bump the declared
  snapshot codec version because the generator cannot inspect those bodies.
- Event retirement is a two-stage protocol. Keep the live emitter while the
  event is `retiring`; at cutover, mark it `deprecated` and keep an equivalent
  `replay-only` transition. `DeprecatedEventReplayHazard` warns when that
  inverting edge is missing.
- Guard tightening keeps its removed historical region in an explicit
  `replay-only` twin. Replay-only transitions are used for inversion but never
  accept a new command; see
  [ADR 0002](../adr/0002-replay-only-edges-are-the-sanctioned-remedy-for-guard-tightening.md).
- Codec construction, versioned old-payload goldens, and tag-dispatched
  upcasters protect decoding, but a decode golden does not prove that the
  decoded event still inverts or folds identically.

The initial vertex follows the same rule. For example, a current command can
keep the live edge while a retired first-event shape falls through to its
replay-only sibling:

```text
command Start { legacy:Bool }
event Started = fields(Start)

Empty -- Start -->
  guard cmd.legacy == false
  emit Started
  goto Active

replay-only Empty -- Start -->
  guard cmd.legacy == true
  emit Started
  goto Active
```

Scaffolding emits one live `acceptStart` probe. A live initial edge declared
`implementation hole` uses the consumer's history-backed `LiveWitness` through
the generated behavior contract. Its forward/replay rows are labelled
`hole witness filled` and `hole witness verified`; the contract checks exact
edge attribution, emitted values, persisted-codec decoding, final vertex, and
every register. Generated-owned initial edges retain their synthetic probes. Several
generated live edges for one command out of the initial state share one
`accept<Command>` probe and one `forwardReplay<Command>` probe: acceptance passes
when one of the edges fires on its own sample command and reaches its target, so
it does not show that every guarded edge is reachable. A hole-owned initial edge
cannot share its command with another live initial edge; `check` reports
`GeneratedOccurrenceCollision`. The replay-only sibling is
proved through its generated `ReplayWitness`, not through `step`. An initial
replay-only command with no live sibling likewise receives replay evidence but
no `accept<Command>` helper. Generated predicate verification and behavior
attribution use the same source-wide outgoing-edge index even when transitions
from `Empty` are interleaved with transitions from other states.

Real stored histories are the evidence static checks lack. Run `keiro-dsl diff`
with `--replay-impact-out FILE`: `replay-neutral` requires no data access;
`affected` names the conservative event-type set for the candidate binary's
`Keiro.ReplayAudit.AuditTargeted` run. Generated services expose the typed
`auditTargets :: [SomeAuditTarget]` assembly from
`Generated.<Context>.ReplayAudit`.

The audit discovers affected streams server-side, full-replays them without
writing events or snapshots, compares any accepted snapshot seed with full
replay, and reports stable state digests. `auditExitCode` is `1` when any
stream fails replay, any target rejects a discovered stream name, or seeded
state diverges; otherwise it is `0`. Use `AuditFull` only for a one-time
runtime cutover or forensics. The durable contract is recorded in
[ADR 0004](../adr/0004-evolution-changes-are-gated-at-the-earliest-sound-boundary.md).

In short: `ValidatedEventStream` makes unsafe aggregate replay shape
unrepresentable at the command boundary. It does not replace codec tests,
idempotency keys, operational monitoring, or deterministic integration design.

See
[Evolution And Replayability](../guides/evolution-and-replayability.md) for the
safe procedure for each change class and
[Deploy Ordering](deploy-ordering.md) for rollout sequencing.
