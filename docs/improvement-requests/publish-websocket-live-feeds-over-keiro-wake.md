---
type: Improvement Request
title: Publish WebSocket live feeds over Keiro.Wake
description: >-
  Add WebSocket live feeds for framework state — workflow status, timers, projection status —
  built on Keiro.Wake and speaking the cross-project protocol convention, with every feed
  paired to an authoritative polling read because NOTIFY is a best-effort hint, so a UI stays
  fresh without polling storms and without ever trusting push as truth.
timestamp: 2026-11-04T05:28:05Z
generated:
  by: human:nadeem
  at: 2026-08-19T00:00:00Z
requestId: IR-27
status: completed
origin: mori://shinzui/keiro-ui
plan: docs/plans/277-publish-websocket-live-feeds-over-keiro-wake.md
relatedPlans:
  - docs/plans/303-release-the-keiro-inspection-surface-cohort-and-complete-the-keiro-ui-requests.md
  - docs/masterplans/45-expose-the-keiro-inspection-surface-for-the-keiro-runtime-ui.md
  - docs/plans/326-make-releases-preflighted-resumable-and-isolated.md
  - docs/plans/318-harden-the-http-operational-surface-against-cross-site-mutations-and-permit-exhaustion.md
reviews:
  - kind: model
    reviewer: claude-code
    reviewed_at: 2026-09-16T04:45:00Z
    document_timestamp: 2026-09-11T14:30:01Z
    scope: technical-accuracy
    outcome: approved
    provider: anthropic
    model: claude-opus-5
    effort: high
    context: >-
      Bundle refresh at Keiro `708aa215`. `accepted` is correct and the plan link resolves. Plan
      277 has 1 checked item (planning) and 10 open, so nothing is implemented. The premises
      hold: `Keiro.Timer.findPendingTimers` does not exist and is correctly described as new,
      while the two reads the feeds wrap — `listWorkflowInstances` in `Keiro.Workflow.Instance`
      and `listProjectionGroupStatuses` in `Keiro.ReadModel.Rebuild.Status` — both exist. The
      dependency on plan 276's Milestones 1 through 3 is still unmet, consistent with the IR-26
      review.
completedAt: 2026-11-04T05:28:05Z
resolution: >-
  Plan 277 delivered shared WebSocket feeds, canonical polling reads, fallback delivery, bounded
  queues, and scoped cleanup.
  Keiro 0.22.0.0 shipped the cohort after the accepted b2be482b release gate.
  Plan 326 retains an exact-version published consumer with a healthy composed
  /keiro/health response; the 0.23.0.0 published consumer repeats that proof.
  Completion reconciles retained evidence; Plan 303 release tracking lags those records.
---

# Improvement Request: Publish WebSocket Live Feeds over Keiro.Wake

## Status

**Completed; reconciled on 2026-11-04.**
[ExecPlan 277](../plans/277-publish-websocket-live-feeds-over-keiro-wake.md)
delivered shared WebSocket feeds, canonical polling reads, fallback delivery, bounded queues, and scoped
cleanup.
[MasterPlan 45](../masterplans/45-expose-the-keiro-inspection-surface-for-the-keiro-runtime-ui.md)
records all six implementation children Complete and their accepted runtime-interference evidence.

The cohort shipped in Keiro 0.22.0.0 (release commit `fb6e3cff`) after the
[final release gate](../../keiro/bench/results/release-gates/0.22.0.0-checks.txt)
passed correctness, all six benchmark guards, native Nix and package checks.
[ExecPlan 326](../plans/326-make-releases-preflighted-resumable-and-isolated.md) retains the
[exact-version published consumer](../../keiro/bench/results/release-gates/workflow-326/published/result.json),
which builds the released packages and serves the composed `/keiro/health` response
with `status: ok` and no schema drift. The
[0.23.0.0 published consumer](../../keiro/bench/results/release-gates/0.23.0.0-20261031T121415Z-60c43662/published/result.json)
repeats that proof (evidence commit `e643c696`). These records satisfy the publication and
consumer gates assigned to
[ExecPlan 303](../plans/303-release-the-keiro-inspection-surface-cohort-and-complete-the-keiro-ui-requests.md);
its older unchecked release milestones do not describe the released state.

Originally proposed by the runtime UI initiative under
`mori://shinzui/keiro-ui/plans/5-audit-keiro-and-file-ui-endpoint-improvement-requests`.
The implementation notes below retain the earlier local checkpoints; their pending-release
statements describe those dates, before the release and consumer proof.

## Planning

[ExecPlan 277](../plans/277-publish-websocket-live-feeds-over-keiro-wake.md) (intention
`intention_01m24gb383e91rfr2dp7f2dkdz`) delivers this request inside the `keiro-ops-http`
package that [ExecPlan 276](../plans/276-serve-the-keiro-ops-surface-over-http.md) builds for
IR-26. Its design answers each requested change directly:

- The feed set is workflow instances, pending timers (scheduled or firing, in `fire_at`
  order), and projection group status, served from one WebSocket endpoint `/ws` multiplexed
  by a `feed` field in `subscribe`. Every feed is a diffed re-read of a supported library
  read: `Keiro.Workflow.Instance.listWorkflowInstances`, a new
  `Keiro.Timer.findPendingTimers` (added to the owning library first, per ADR-28, because no
  pending-timer read exists today), and `Keiro.ReadModel.Rebuild.listProjectionGroupStatuses`
  over the frozen `keiro_read.projection_group_status_v1` relation of ADR-35.
- One shared driver per distinct view (feed plus filters) waits on `Keiro.Wake` with a bounded
  fallback interval, re-reads, diffs against its previous read, and publishes one `update`
  to every subscriber, so database cost does not scale with open tabs. The `NOTIFY` payload is
  never decoded. Lease claims, crash records, suspends, lone timer schedules, and projection
  lifecycle changes never fire a notification, so the fallback interval is the worst-case
  staleness for those transitions and the documentation says so.
- The paired poll endpoints are not hand-written. keiro-ops gains two read-only commands,
  `timer pending list` and `projection status`, rendered with the same encoders the feeds
  use, and plan 276's mechanical request translation turns `wf list`, `timer pending list`,
  and `projection status` into `GET /wf/list`, `GET /timer/pending/list`, and
  `GET /projection/status`, whose bodies equal the CLI's `--json` output and the feed's
  items.
- The protocol follows the conventions: type-tagged snake_case frames (`subscribe`,
  `unsubscribe`, `ping`; `snapshot`, `update`, `unsubscribed`, `pong`, `error`, `goodbye`),
  snapshot then deltas, server-side idle pings, bounded per-connection queues with
  drop-oldest overflow signaled by an in-band `error` before any later frame, and a per-view
  `sequence` on `snapshot` and `update` so a client can detect gaps. Frames also carry
  `trigger` (`subscribe`, `notify`, `timeout`), which is what makes the killed-LISTEN
  acceptance criterion assertable rather than timed.
- Upgrades are gated by plan 276's schema-drift policy (HTTP 409 `schema_drift`), an explicit
  origin check that admits configured origins and the request's own host (HTTP 403
  `origin_not_allowed`), and a connection cap; the feeds mount onto plan 276's application
  through a separate feed handle and are served by its standalone executable by default.

Acceptance is proven by a driver-level test with `neverWake` and injected reads (overflow
ordering and fallback refresh), end-to-end WebSocket tests against a real store (a
completion append yields a notify-driven delta; feed state equals the poll route after
quiescence; a dialect-configured generic client drives the feeds), and a degradation test
that kills the `kiroku-listener` backend with `pg_terminate_backend` and observes
timeout-driven updates followed by notify-driven latency after reconnect. The plan's
Milestones 2 through 5 depend on plan 276's Milestones 1 through 3; its Milestone 1 (the
library read and the keiro-ops commands) is independent. The plan does not amend
`docs/why-keiro.md`; that remains IR-32's deliverable.

## Context

A UI showing running workflows, pending timers, and projection freshness must either poll
every listing aggressively — a polling storm multiplied by open browser tabs — or receive
pushes. keiro already has the push primitive: `Keiro.Wake`
(`keiro/src/Keiro/Wake.hs`) subscribes to Postgres LISTEN/NOTIFY on channel
`<schema>.events`, fired by kiroku on append, surfacing `WakeSignal` with
`WakeReason = WokenByNotify | WokenByTimeout`. The runtime itself already treats the signal
correctly: NOTIFY is best-effort — disconnected listeners miss notifications permanently,
and payloads are wake-up hints, not data — so waking falls back to timeouts, and the read
after the wake is what carries truth.

The initiative has recorded that same rule stack-wide
(`mori://shinzui/keiro-ui/okf/adrs/concepts/ADR-3`: push is a hint, poll is truth) and a
protocol convention every runtime WebSocket surface speaks
(`mori://shinzui/keiro-ui/okf/adrs/concepts/ADR-2`), a superset of the two shipped dialects in
shibuya-metrics and kiroku-metrics. keiro's feeds should be born conforming rather than
converged later.

## Requested Change

1. WebSocket feeds in the IR-26 sister package for the framework-state listings the UI renders
   live: workflow instances (status changes on the `keiro_workflows` wake ledger), timers due,
   and projection group status (the frozen `keiro_read.projection_group_status_v1` contract of
   `mori://shinzui/keiro/okf/adrs/concepts/ADR-35`). The concrete feed set is keiro's to
   finalize; workflow status is the anchor case.
2. Feeds are driven by `Keiro.Wake` (plus the timeout fallback it already models) and re-read
   state through the same supported read paths the HTTP endpoints use — never by decoding
   NOTIFY payloads as data, and never by ad-hoc SQL
   (`mori://shinzui/keiro/okf/adrs/concepts/ADR-28`).
3. The protocol follows the cross-project convention: typed JSON frames with a `type` tag,
   explicit subscribe/unsubscribe naming what is watched, an initial `snapshot` after
   subscribe then incremental frames, `ping`/`pong` with server-side idle pings, bounded
   per-connection queues with drop-oldest overflow signaled by an in-band `error` frame, and
   `goodbye` before server-initiated close. New fields snake_case; conventions document:
   project `mori://shinzui/keiro-ui`, path `docs/architecture/inspection-api-conventions.md`
   (artifact-level URI pending).
4. The documentation states the NOTIFY caveat verbatim: push is a best-effort hint; every feed
   pairs with a polling fallback; the feed is never the source of truth. A client that misses
   frames recovers by re-reading, not by trusting the stream was complete.

## Acceptance

1. A subscriber to the workflow feed receives a `snapshot`, then a delta frame after a
   workflow's status changes (driven end to end through a real append and wake in a test).
2. With the LISTEN connection killed mid-test, the feed degrades to timeout-driven refresh
   without client-visible corruption: the subscriber may see delayed frames but never wrong
   ones, and reconnection resumes NOTIFY-driven latency.
3. A slow consumer whose bounded queue overflows receives an in-band `error` frame signaling
   the overflow before any frame is dropped silently.
4. Every live view served by a feed is also readable through a plain HTTP endpoint returning
   the same state (the poll path exists and agrees with the feed after quiescence).
5. Protocol frames validate against the convention's structural shape; a client core written
   for the shibuya/kiroku dialect family drives these feeds with only frame-name
   configuration.

## Requested Deliverables

The feeds in the IR-26 sister package, their protocol documentation including the verbatim
NOTIFY caveat and example frames, tests for each acceptance criterion (including the killed
LISTEN connection and the overflow signal), and the paired HTTP poll endpoints where they do
not already exist under IR-26.

## Implementation evidence (2026-10-20, historical checkpoint)

Plan 277 adds shared canonical first-page drivers for workflows, timers and
projection status in the HTTP sister package. One active-only wake pump fans
hints into epochs; fallback reads retain truth when no notification arrives.
HTTP, upgrades and refreshes share the same admission budget and deadlines.
Queues account for byte/count limits and in-flight frames, overflow explicitly
requires recovery, and scoped cleanup joins drivers/pump and accepted sockets.

All 37 HTTP-package examples pass locally, including focused driver cancellation,
shared initialization, strict overflow, fallback/notify delivery, shared poll
encoders, replacement refusal, upgrade policies and active close. The core,
core-types, DSL and ops library dependency closures gain no web dependency.
ADR-56 records the ownership boundary. Composition, integrated writer-interference
and publication were pending at this checkpoint; see Status for subsequent completion.
