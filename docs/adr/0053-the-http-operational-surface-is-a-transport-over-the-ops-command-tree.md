---
type: Architecture Decision Record
title: The HTTP operational surface is a transport over the ops command tree
description: HTTP reuses the supported command grammar and handlers with bounded inspection work, schema agreement, and explicit mutation confirmation.
timestamp: 2026-12-12T02:10:00Z
docId: ADR-53
status: Accepted
date: 2026-10-20
originatingPlan: docs/plans/276-serve-the-keiro-ops-surface-over-http.md
---

# The HTTP operational surface is a transport over the ops command tree

## Context

[ADR-40](0040-inspection-surfaces-are-a-bounded-exception-to-the-no-ui-stance.md)
permits inspection in opt-in sister packages, subject to
[ADR-28](0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md).
A separate route registry would drift from the CLI's capabilities and mutation
classification. A borrowed connection's SQL settings cannot constrain commands
that independently borrow another connection from the same pool.

## Decision

`keiro-ops-http` exports an IO constructor returning a bare WAI application,
a convenience Warp runner, and a database-only executable. The executable is
`mainWithHooks emptyAppHooks` over the exported `Keiro.Ops.Http.Host`;
application binaries call the same function with their own hooks so flags,
schema verification, origin policy, and the mutation gate share one implementation.
Existing packages
acquire no web dependency. It parses requests through `commandParser`, classifies
through `isMutation`, and calls the owning ops runner. Mounted application hooks determine
which commands exist. No command data is reconstructed by transport SQL.

Paths supply words and positional arguments; snake_case queries supply options.
Boolean option metadata is derived once, separately for each command grammar.
Global CLI flags are reserved. GET returns the supported read's JSON value.
POST previews a mutation and executes only for exactly `{"confirm":"execute"}`.
A nonempty confirmation body requires application/json, with media-type parameters
permitted, including chunked bodies. Empty-body preview needs no content type.
Before routing, CORS, an upgrade or any database work, every request's `Host` must
be exactly one entry on `allowedHosts` (`host` or `host:port`; no port matches any
port; default the loopback names), or the request is refused with `421
host_not_allowed` and a fixed body (plan 362, F22). Over HTTP/2 the `:authority`
stands in for an absent `Host`. The check is a pure header comparison: no permit,
pool or clock. There is no accept-any-host switch, and a wildcard bind adds no name.
A present Origin is checked before any body read: one parsed HTTP/HTTPS origin must
match the allow-list or, when that `Host` is allowed, the request scheme/Host, with
normalized scheme, host and effective port. Without the host check a page whose name
was re-pointed at loopback would satisfy that same-origin fallback with itself. Null, malformed and multiple origins fail closed. HTTP, CORS and
WebSocket comparisons share this parser. No-Origin clients remain supported;
TLS-terminating proxies explicitly configure their public HTTPS origin because
forwarded headers are not trusted. Composed children retain this complete policy
regardless of which middleware supplies the single CORS response header.
Mutations are off by default. A mutation timeout reports an unknown commit
outcome and never causes an automatic retry.

Every admitted operation verifies schema agreement within its resource budget.
The owner compares live catalog observations against the binary's immutable
expected snapshot in PostgreSQL and returns differences only. Both schemas are
observed in that comparison statement; registry visibility is checked for the
current role. This caches neither live agreement nor role privileges. The
full-snapshot API remains available as a diagnostic and parity oracle. The
large prepared comparison statements must remain shared in optimized code;
allocation evidence is required before removing that sharing boundary.
Drift refusal applies to reads, previews, and confirmed mutations; an explicit
host policy can allow it with a response header. Invalid input, disabled
mutations, and excess admission perform no schema work. Four default slots
have no waiting queue; deadlines cover verification, execution, and encoding.
Request, confirmation, and response bytes are capped. Async cancellation is
propagated and computation unwinds before permits are released. The threaded
RTS timeout manager reuses the request thread on successful work; a deadline
does not allocate fresh work and timer threads for every read. Admission
continues through response delivery, bounding retained encoded bodies when
clients read slowly. The computation deadline ends before delivery; network
exceptions propagate without attempting a second response.

`withOpsInspectionPool` configures search paths and the SQL timeout on every
connection of a dedicated pool. Embedding with a host-supplied/shared pool
requires the same uniform timeout policy and reserved writer capacity. The
transport never changes settings on a runtime connection. It allocates no
recurring database refresh on mount. Integrated runtime interference and
retention evidence remains a release requirement, not an inference from these
bounds.

A command's name does not establish that it is an observation. The released
PGMQ `readDlq` reserves messages for 30 seconds and changes read counts. Thus
`pgmq dlq read` is classified as a mutation, previews supported queue depth by
default, and requires CLI force or HTTP confirmation to reserve rows. The
non-consuming primitives in the local upstream checkout are absent from the
released `mori://shinzui/pgmq-hs/packages/pgmq-effectful` 0.6.1.1; Keiro does not reach into its private tables
or depend on unpublished code. Raw queue browsing remains owned by
`mori://shinzui/pgmq-hs`.

A mount shares its immutable parser grammar and retains at most 64 valid,
read-only parsed commands under the request-byte cap. This reuses pure parsing
only; mutation parsing, schema agreement, registry visibility and authorization
are not cached. Generation rotation and schema changes remain visible on the
next request.

A mount may additionally reuse pure header presentation through the owning
ops runner after an exact current-row comparison in PostgreSQL on every
request. The mount retains at most 32 entries and 1 MiB of charged data,
including lookup keys, full images, JSON, rendered cells and encoded bodies.
Oversized valid responses can be served without retention. Replacements and
evictions remove queue entries as well as map entries; failures, missing rows
and oversized reads invalidate the corresponding presentation. There is no
TTL or refresh task. Live schema checks, response headers, CORS and the final
host byte cap remain fresh. The public OpsResult and mutation envelope stay
unchanged; prepared bytes are paired with the exact successful read result by
the owning runner. A fresh database comparison, rather than an invalidation
hint, authorizes reuse.

Routes are mount-relative and emit no absolute URLs. CORS uses configured serialized
origins under the shared normalized comparison, is disabled by default, emits no credential header, and preserves
existing surface CORS headers during composition. The deployment supplies
authentication, authorization, and TLS through a trusted network or reverse proxy.

The delivery amendment implemented by
[Plan 318](../plans/318-harden-the-http-operational-surface-against-cross-site-mutations-and-permit-exhaustion.md)
keeps shared admission through delivery and adds a separate configurable delivery deadline
(default 30 seconds). Expiry unwinds delivery, returns the permit and terminates the
incomplete response without issuing a second response. Plan 362 (F25) replaced the
earlier rule that `/health` shares admission: `/health` is now liveness, answered with no
permit and no SQL, so it stays available while all slots are held, and `/ready` carries
the former schema-checking body under admission. Readiness may return inspection_busy
during saturation; the guarantee there is recovery after bounded work unwinds. A
mutation's confirmation body is read after the origin and mutations-disabled checks but
before admission, under the read deadline (408 `confirmation_timeout` on expiry), so a
slow or invalid body never holds a permit. Failures whose text can carry database detail
(an `InternalFailure` from the command tree, or verification that could not run) answer a
fixed message (`store_error`, `schema_verification_failed`, readiness
`{"status":"unavailable"}`) and write the detail to standard error (F24). The HTTP suite verifies four blocked callbacks expire once and return every permit,
then proves actual Warp backpressure with a 32-MiB body and a 4-KiB client receive
buffer. The delivery callback is still active before expiry; after cancellation the
socket terminates with a truncated response and readiness is admitted again. Network exceptions
retain the same bracket-owned permit cleanup.

## Consequences

`jitsurei-ops-http` is the worked example of an application host, sharing
`Jitsurei.Ops.jitsureiOpsHooks` with the embedded CLI. Its executable and tests
live in the separate internal package `jitsurei/ops-http`: the HTTP package's
own tests and benchmark already depend on jitsurei, so a reverse HTTP dependency
in the jitsurei package would make Cabal reject the package graph. `withHost` provides the
same bracketed listener, feed, and inspection-store lifecycle to in-process
consumers, including tests that bind port zero.

New supported commands become routes without a transport edit. A classifier
mistake is a safety defect in every front end and must be repaired in the owning
command, with observable state-change tests. DLQ consumers must add `--force`
when they intend to reserve messages; GET no longer performs that mutation.
The default server binds loopback, and host configuration owns admission and
timeout overrides. SQL LIMIT and pool separation alone do not prove acceptable
runtime interference.

`pm types` follows this rule: the owning library enumerates mounted descriptor
metadata, the ops runner renders it, and `GET /pm/types` uses the existing command
tree. `Nothing` omits the command and fails parsing; `Just Map.empty` is a valid
empty catalog. Metadata-only handlers need no store reads, but an admitted HTTP
request still performs fresh schema verification and retains all ordinary resource
limits. Zero handler SQL is not zero HTTP SQL. Descriptor discovery and its
runtime isolation evidence are tracked in
[Plan 323](../plans/323-list-mounted-process-managers-without-runtime-performance-regressions.md).

An owning read may supply equivalent canonical JSON and direct Aeson encoding
through `runCommandWithReadEncoding`. The transport supplies the encoder and owns
its byte/deadline budget; `encodeBoundedEncoding` uses the same prefix bound and
strict-body delivery as value encoding. Manager types and category consumers prepare both forms from
one on-demand filtered page/list and defer the unused canonical array on the direct
path. Every request verifies schema and invokes the bounded encoder again. No
metadata response or descriptor is inserted into the workflow header cache.
Other commands retain their existing runner and header-cache behavior. Plan 323's
first large-catalog cohort measured writer interference from generic JSON-tree
construction/serialization, so this is a cost reduction within the existing
resource policy, not an exemption from measured runtime isolation.

Category consumers is a hook-gated metadata read derived from the same CLI grammar,
including mounts with only durable input metadata and explicitly empty mounts. It performs no handler SQL and
still pays fresh HTTP schema verification. It uses direct encoding per request, renders
only the requested page, and does not cache responses. Its response-byte cap also bounds
single items with many bindings; oversized items fail rather than dropping bindings.
[Plan 324](../plans/324-map-categories-to-projection-and-durable-subscription-consumers.md)
records the user's focused performance-verification scope; its store-free measurement
does not claim a statistical writer-isolation or polling-rate guarantee.


## References

- [HTTP operations runbook](../guides/serve-keiro-ops-over-http.md).
- [MasterPlan 45](../masterplans/45-expose-the-keiro-inspection-surface-for-the-keiro-runtime-ui.md).
- [ExecPlan 276](../plans/276-serve-the-keiro-ops-surface-over-http.md).
