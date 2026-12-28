# Changelog

## [Unreleased]

## 0.29.0.0 — 2026-12-27

### New Features

- Mounted aggregate inspection accepts `at_version=N` and returns the
  fold at that inclusive stream version when the prefix is available and
  settled. Requests without the parameter keep the head response shape.

### Other Changes

- With `compose-example` enabled, the test suite declares its
  `jitsurei-demo` build tool through Cabal.

## 0.28.0.0 — 2026-12-12

### Breaking Changes

- Workflow endpoints do not return HTTP 400 `invalid_workflow_identity`. An
  earlier, unreleased change returned it for invalid workflow coordinates; that
  check is gone. A reference the 0.28 constructors refuse is looked up by its
  stored text and returns not found when no row exists.
- Every request, including preflights and `/ws` upgrades, is refused with
  `421 host_not_allowed` and a fixed body unless its `Host` (or HTTP/2
  `:authority`) is on the new `OpsHttpConfig.allowedHosts` list, default
  `defaultAllowedHosts` (`localhost`, `127.0.0.1`, `[::1]`, any port). An empty
  or malformed list fails when the application is mounted. Clients that reach
  the server by another name need `--allow-host` or `allowedHosts`.
- `Keiro.Ops.Http.Cors.originAllowed` takes the allowed hosts as its first
  argument, and its same-origin fallback holds only for an allowed `Host`.
- `ComposeConfig` is a record of `allowedOrigins` and `allowedHosts`
  (`defaultComposeConfig` uses `defaultAllowedHosts`); `ComposeError` gains
  `InvalidAllowedHosts`.
- `GET /health` is liveness: it takes no admission permit, runs no SQL, and
  answers 200 `{"status":"ok","mutations_enabled":<bool>}`. The former body and
  meaning, schema verification under admission, moved to `GET /ready`. Point
  readiness probes and anything that reads `schema_drift` at `/ready`.
- A command failure caused by the database answers 500 `store_error` with a
  fixed message instead of 422 `command_failed` with the error text. Schema
  verification that cannot run answers a fixed message, and an unverifiable
  `/ready` answers 503 `{"status":"unavailable"}` without a `message`.
- A mutation's confirmation body is read before admission, under the read
  deadline; one that does not arrive in time gets 408 `confirmation_timeout`.

### New Features

- `GET /preflight/stored-data` serves the stored-data preflight report, with a
  `Keiro-Ops-Exit-Code: 3` header when a blocking category matches.
- `GET /ready`, the readiness check (see Breaking Changes).
- `--allow-host HOST[:PORT]` (repeatable). The standalone host also accepts its
  `--bind` address unless that is a wildcard, warns when a wildcard bind leaves
  only loopback names, and names the accepted hosts when it starts.
- `Keiro.Ops.Http.Config.defaultAllowedHosts`; `Keiro.Ops.Http.Cors.hostAllowed`,
  `hostGuard`, `validateAllowedHosts` and `hostNotAllowedResponse`;
  `Keiro.Ops.Http.Host.effectiveAllowedHosts` and `allowedHostsForBind`.

### Bug Fixes

- A page whose DNS name was re-pointed at `127.0.0.1` (DNS rebinding) could read
  inspection data and, with mutations enabled, run one, because the origin check
  trusted any `Origin` equal to the request's own `Host` (F22).
- Error responses no longer carry database error text, which could name the
  host, database, role or SQL; the detail goes to standard error as one line,
  truncated to 4,096 characters (F24).
- `/health` no longer answers `inspection_busy` while every slot is held, and a
  slow or invalid confirmation body no longer holds a permit (F25).
- The backpressured-delivery test waits until a request is admitted again
  instead of probing once, which raced the permit's release (F36).

### Other Changes

- The `inspection-interference` benchmark builds only with the
  `compose-example` flag, and the test suite depends on `jitsurei` and mounts
  its projection catalog and process-manager inspectors only with that flag.
- Updated the shared package cohort to 0.28.0.0: the `keiro`,
  `keiro-migrations`, `keiro-ops`, `keiro-pgmq` and `keiro-test-support` bounds
  move from `^>=0.27.0.0` to `^>=0.28.0.0`.

## 0.27.0.0 — 2026-12-05

### Other Changes

- Updated the shared package cohort to 0.27.0.0.

## 0.26.0.0 — 2026-11-18

### Breaking Changes

- `HostOptions` gains `topology :: Maybe FilePath`; code constructing `HostOptions`
  must set it to `Nothing` or `Just path`.

### New Features

- `GET /topology/show` and `GET /topology/summary` exist when a host mounts
  `AppHooks.serviceTopology`. `show` returns the committed bytes unchanged under the
  usual admission, deadline, schema-verification and response-size limits.
- `--topology FILE` on every `mainWithHooks` host mounts a topology file at startup,
  replacing any document mounted in code. `withHost` throws `HostStartupError` before
  opening the database when the file is unreadable, undecodable or larger than
  `maxResponseBytes`; the executable prints the diagnostic and exits 1.
  `loadHostTopology` exposes the same bounded reader.

## 0.25.1.0 — 2026-11-16

### Other Changes

- Version and internal dependency bounds align with the shared release.

## 0.25.0.0 — 2026-11-14

### Other Changes

- Version and internal dependency bounds align with the shared release.

## 0.24.0.0 — 2026-11-05

### New Features

- Expose embedded `GET /projection/consumers?category=NAME` through the shared grammar and existing HTTP budgets.
- Bound dedicated inspection reads to one PostgreSQL backend per query, preserving
  admission/deadline limits and ordinary writer settings.
- Expose `GET /wf/inspect/counts` through the shared command grammar, schema checks and inspection limits.
- `/projection/status` and `projection_groups` feed items include sorted
  `feeding_subscriptions`, shared with the CLI encoder.

- Export `Keiro.Ops.Http.Host` (`HostOptions`, `hostOptionsParser`, `withHost`,
  `mainWithHooks`) and re-export it from `Keiro.Ops.Http`. The standalone
  executable calls `mainWithHooks emptyAppHooks`; application hosts share its
  flags, schema verification, origin policy, mutation gate, and feed lifecycle.

## 0.23.0.0 — 2026-10-30

### Breaking Changes

- Require `kiroku-store ^>=0.13.0.1` from
  mori://shinzui/kiroku/packages/kiroku-store and align internal dependencies with
  the shared release. The optional composition example uses
  `kiroku-metrics ^>=0.4.0.1` from mori://shinzui/kiroku/packages/kiroku-metrics.

### Bug Fixes

- Close accepted sockets even when shutdown prevents their Warp connection
  workers from starting, avoiding idle connections surviving server shutdown.

## 0.22.0.0 — 2026-10-27

### Breaking Changes

- Require the Kiroku Store 0.12 cohort from
  mori://shinzui/kiroku/packages/kiroku-store; apply migration 0016 from
  mori://shinzui/kiroku/packages/kiroku-store-migrations with affected workers
  stopped, then restart new binaries before using namespace targets. Update
  exhaustive subscription target/event matches and low-level record constructors.

- Direct `InspectionLimits` records must supply `deliveryDeadlineSeconds`; the default is 30 seconds. Nonempty confirmation bodies must be application/json, with media-type parameters permitted.

### New Features

- Expose mounted process-manager discovery as `GET /pm/types` through the shared
  command tree, preserving schema verification and transport resource limits.
  Encode discovery on demand with the same byte/deadline bounds and no response cache.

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


- Bounded workflow routes and typed cursor/size/generation failures; pure validation precedes schema scans.


- Bounded HTTP transport for the supported operational command tree.

### Bug Fixes

- Fail oversized workflow continuations explicitly instead of returning a cursor
  that the next request cannot decode.


- Refuse malformed, null, multiple and foreign mutation origins before body, schema or command effects with `origin_not_allowed` (403). HTTP, CORS and WebSocket comparisons normalize scheme/host/effective port. No-Origin clients and empty previews remain supported; TLS proxies explicitly allow-list HTTPS.
- Nonempty unsupported confirmation media types, including chunked bodies, return `unsupported_media_type` (415).
- Bound delivery independently of computation; expire stalled response callbacks, return permits and terminate incomplete connections without a second response. Shared health admission may refuse during saturation and recovers after cancellation.
- Retain per-refresh schema verification and fresh snapshot presentation without clock-only deltas. Return `view_retiring` while zero-reference cleanup joins. Composition preserves the complete child origin authorization policy and one CORS header.
- Follow primary-key workflow pages with `wf-key2`, preserving continuation byte caps and honest filtered-query deadlines.

### Other Changes

- Reuse at most 32 header presentations / 1 MiB charged data after exact current-row checks, retaining live schema verification and host response caps.

- Reuse bounded pure read parsing and the RTS deadline manager. Retain a fresh
  live schema check for every admitted operation and hold admission through
  response delivery.

