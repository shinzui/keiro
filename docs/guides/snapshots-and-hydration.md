---
type: Tutorial
title: Snapshots And Hydration
timestamp: 2026-12-25T23:58:47Z
description: Add advisory snapshots to aggregate hydration while preserving event-log authority.
docId: DOC-21
tags: [keiro, snapshots, hydration, tutorial]
generated:
  by: human:nadeem
  at: 2026-07-28T17:34:49Z
---

# Snapshots And Hydration

Hydration is the work Keiro does before deciding a command: read stored events,
decode them, and replay them through the Keiki transducer to reconstruct current
state. For long streams, replaying from the beginning on every command can
become expensive. Snapshots store an encoded `(state, registers)` seed so Keiro
can replay only the tail.

`jitsurei` exposes two order event streams in
[`../../jitsurei/src/Jitsurei/OrderStream.hs`](../../jitsurei/src/Jitsurei/OrderStream.hs):

```haskell
orderEventStream :: ValidatedOrderEventStream
snapshotOrderEventStream :: ValidatedOrderEventStream
```

The normal stream has `snapshotPolicy = Never` and `stateCodec = Nothing`. The
snapshot-enabled raw definition changes only those fields before being
validated:

```haskell
snapshotOrderEventStreamDef :: OrderEventStream
snapshotOrderEventStreamDef =
  orderEventStreamDef
    { snapshotPolicy = Every 2
    -- Bump the FoldVersion in the same edit that changes orderTransducer's guards, emissions, or targets.
    , stateCodec =
        Just
          ( defaultStateCodecWithFold
              @OrderRegs
              @OrderState
              (FoldVersion "order-fold-v1")
              1
          )
    }

snapshotOrderEventStream :: ValidatedOrderEventStream
snapshotOrderEventStream =
  mkEventStreamOrThrow "jitsurei-order-snapshot" snapshotOrderEventStreamDef
```

`Every 2` writes a snapshot after appends that land on stream versions divisible
by two. The default state codec serializes the Haskell state and the Keiki
register file. This example uses an empty register file, but the shape hash is
still part of the snapshot lookup so incompatible register/state shapes are
ignored safely.

## Hand-written folds need a hand-owned fold version

Snapshot compatibility must cover event-folding behavior as well as JSON and
type shapes. The DSL can derive that identity from a declarative spec, but a
hand-written service's guards, register updates, emitted outputs, targets, and
called helper functions are opaque compiled Haskell. For hand-written streams,
`defaultStateCodecWithFold` is therefore the default recipe: give it a visible
`FoldVersion` token such as `FoldVersion "order-fold-v1"`, and change that token
in the same edit that changes the fold.

A changed token makes existing rows ordinary cache misses. Each affected
stream pays for one full replay and can then repopulate its snapshot; it never
serves the old seed as current state. Bare `defaultStateCodec` remains legal if
the service manually bumps `stateCodecVersion` for every invisible fold change,
but that is the easier obligation to forget. The three-component compatibility
contract and its safe miss behavior are recorded in
[ADR 0003](../adr/0003-snapshot-compatibility-is-a-three-component-discriminator.md).

Snapshots are advisory. If the row is missing, corrupt, or shape-incompatible,
Keiro falls back to full replay. Stored event decode failures still fail the
command because the event log is the source of truth. `mkEventStreamOrThrow`
also prevents an incoherent snapshot configuration (`snapshotPolicy` enabled
with `stateCodec = Nothing`) from becoming a runnable stream, and rejects a
codec that cannot encode its initial state and registers. Post-append encode or
store failures are swallowed so they cannot reverse an already-committed
command or workflow journal append.

The snapshot metrics distinguish these paths:

- `keiro.snapshot.read.hits` counts usable hydration seeds.
- `keiro.snapshot.read.misses` counts full-replay fallbacks, including a fresh
  stream with no snapshot yet.
- `keiro.snapshot.decode.failures` counts matching rows whose JSON cannot be
  decoded.
- `keiro.snapshot.encode.failures` counts post-commit encodes that raised an
  `ErrorCall` and were skipped.
- `keiro.snapshot.write.failures` counts post-commit store writes that failed
  and were skipped.
- `keiro.snapshot.seed.divergence` counts sampled compatible snapshot seeds
  whose canonical encoded state disagrees with a full replay through the same
  stream version. Alert on any non-zero value.

Command hydration samples one in 1000 usable seeds by default. The check runs
asynchronously, is read-only, and emits a structured log with the stream, seed
version, and seeded/full SHA-256 digests when it finds a mismatch. Configure
`RunCommandOptions.seedVerifySampleRate`; `1` verifies every snapshot hit and
`0` disables the witness.

The snapshot test initializes `keiro.keiro_snapshots`, runs `PlaceOrder` and
`ApprovePayment` through `snapshotOrderEventStream`, then queries the snapshot
row and expects stream version 2. See
[`../../jitsurei/test/Main.hs`](../../jitsurei/test/Main.hs).

Use snapshots when measurement shows hydration latency matters. Do not enable
them as a substitute for event-log correctness, and version snapshot codecs as
carefully as event codecs.

## The one write that can replace a newer snapshot

Keiro rejects an older snapshot write when the stored row uses the same codec
version and register-file shape hash. If either discriminant differs, however,
the incoming write replaces the row even when it describes a lower stream
version. This escape hatch is intentional: after a codec rollback, the older
deployment must be able to reclaim the snapshot slot instead of missing a
newer, incompatible row forever.

Because there is one snapshot row per stream, two live deployments with
different codec versions or shape hashes can overwrite that row back and
forth. Each side then misses snapshots written by the other and pays for full
replay. Avoid prolonged mixed-codec deployments; the behavior is a performance
cost, not a correctness risk, because hydration always falls back to the event
log.

## Upgrading Keiki: expect a one-time full replay

Keiki EP-78 stabilizes the register-file shape-hash calculation. When upgrading
from a Keiki version with the earlier hash, existing snapshot rows no longer
match the recomputed `regfile_shape_hash`. Keiro deliberately does not
compensate for that change: Keiki owns the hash, and an incompatible snapshot
is handled as an ordinary advisory miss.

Expect `keiro.snapshot.read.misses` to spike while each affected stream pays a
full replay. Its snapshot row repopulates the next time the configured policy
fires after an append, after which hydration hits again. No event or aggregate
state migration is required.

## Inspecting a hydrated aggregate

`Jitsurei.Inspection.jitsureiAggregateInspectors` describes the example's order
and incident aggregates with explicit display encoders. Mount that catalog in
`AppHooks.aggregates` to expose the four read-only aggregate commands described
in [Operations](../user/operations.md#inspecting-aggregates).

The descriptor's `inspectAggregate` read uses `hydrateWithSource` with
`inspectionRunCommandOptions`. A compatible snapshot reports its seed version;
full replay reports no codec, a missing/unusable snapshot, or failed seeded
replay. The state version is the version actually folded, while history metadata
records a separately observed head. Ordinary `hydrate` continues to return only
its existing result, without source diagnostics or inspection tasks.

### Inspect an earlier version

After the snapshot demo, use the [two-version example](serve-keiro-ops-over-http.md#inspect-an-order-before-payment)
to compare the order at placement and payment. `inspectAggregateAt inspector orderId
(StreamVersion 1)` replays the first event using the deployed transducer, decoders
and upcasters (conversions from older event formats). A previous build may have
interpreted that same event differently.

Only one snapshot is retained. If it decodes at version 2, a request for 1
reports `full_replay` with reason `snapshot_ahead_of_bound` and `snapshot_version: 2`.
Even a short historical query may have to start from the beginning. At 2 the
same snapshot supplies the state directly. Later bounds replay only the tail
after an eligible snapshot. If truncation hides events needed by that replay,
the read fails with `aggregate_prefix_hidden`. Inspection never refreshes the row.
The folded state, stream head and snapshot describe separate observations.
