---
id: 362
slug: close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock
title: "Close the remaining HTTP and operator-surface hazards and document the outbox migration lock"
kind: exec-plan
created_at: 2026-12-10T00:27:36Z
intention: "intention_01m9enj4v5e5z8ek8vm51j02wy"
master_plan: "docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-10T00:27:36Z
  reviews:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      verdict: "changes-requested"
      note: "Pre-implementation round: health split breaks release proof, HTTP/2 Host refusal, outbox guard weak evidence for the fence"
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      mode: "update"
      note: "Applied review corrections; release proof moves to /ready; query-plan and paired evidence"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-12T03:06:36Z
      mode: "implement"
      note: "M1-M5 and performance evidence implemented; plan complete"
---

# Close the remaining HTTP and operator-surface hazards and document the outbox migration lock

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

Keiro ships an operator command line, `keiro-ops`, and an HTTP server, `keiro-ops-http`,
that serves the same commands to a browser console. The review recorded in
`docs/reviews/keiro-0-22-to-0-28-candidate-review.md` (REV-21) found seven problems in
them and in the outbox table beside them, numbered F22 to F27 and F36. After this plan:

A web page whose DNS name was re-pointed at `127.0.0.1` (a "DNS rebinding" attack: the
attacker's page stays same-origin with itself while its name now resolves to the victim's
loopback address) can neither read operational data nor run a mutation, because the server
refuses every request whose `Host` header is not on an allow-list. `curl -H 'Host:
evil.example:9092' http://127.0.0.1:9092/wf/list` answers `421` with a fixed body.

`GET /health` answers `200` even while every inspection slot is held by slow readers, and a
new `GET /ready` carries the schema check that `/health` used to carry. No HTTP response
contains the text of a database error; the detail is written to the server's standard
error instead.

`keiro-ops outbox list` and `keiro-ops inbox list` ask PostgreSQL for one page instead of
loading every row of the source, and accept `--after` to fetch the next page.

An outbox publisher that stalled, lost its row to another publisher and then woke up can
no longer overwrite the other publisher's result (bug report
`docs/bug-reports/5-stale-outbox-publisher-finalizes-reclaimed-claim.md`).

An operator upgrading to 0.28.0.0 is told that migration `0034` blocks every transaction
that enqueues an outbox row, not only publishers; the migration gives up after five
seconds instead of queueing behind an open transaction; and schema verification notices
when the `enqueue_seq` column has lost its identity sequence.


## Progress

- [x] Milestone 1 (F22): every HTTP request and WebSocket upgrade is checked against a
  `Host` allow-list before routing; `Host: evil.example:9092` with a matching `Origin` is
  refused with 421 for GET, POST and `/ws`.
  Completed 2026-12-12: 78 keiro-ops-http and 5 jitsurei-ops-http examples pass. The manual
  check, on port 19092 because another session holds 9092, printed 200, 421, 421 and 200.
  With the guard disabled, the three synthetic cases fail; the `/ws` case still passes,
  because `feedServerApp` refuses with its own 421.
- [x] Milestone 2 (F24, F25, F36): `/health` is a liveness answer outside admission,
  `/ready` keeps schema verification, the confirmation body is read before admission, no
  response carries `show` of a database error, and the backpressure test passes 200
  consecutive runs under load.
  Completed 2026-12-12. Passing: keiro-ops-http 82 examples (0 failures), keiro-ops 81,
  jitsurei-ops-http 5, and `test_release_workflow.py` 39 tests.
  F36 check: with `threadDelay 200000` added before the permit decrement (reverted after),
  the old single probe failed 3 of 3 with a 503 and the rewritten test passed 3 of 3. The
  200-run loop, eight copies in parallel, printed `ALL-PASSED`.
- [x] Milestone 3 (F23): `outbox list` and `inbox list` run one keyset page in SQL with
  `--after`; a test proves that a source with 5,000 rows returns `--limit 2` by fetching
  two rows.
  Completed 2026-12-12: the keiro `Page` cases pass (2 examples), and keiro-ops passes
  84 examples (0 failures), including the 5,000-row bound and the `--after` walk.
- [x] Milestone 4 (F27, BUG-5): finalization presents the claim's attempt count; the
  stale-publisher schedule leaves the second publisher's row `sent`; the bug report says
  `fixed`. Completed 2026-12-12 in `aea3e506`: 3 "stale publisher" cases, and 78 outbox
  examples in all. With the fence removed from `markFailedStmt`, the three cases fail
  with `but got: Right (Just OutboxFailed)`. `bug-reports-validate` and `adr-validate`
  pass. Performance rows: see the entry below.
- [x] Milestone 5 (F26): the four cutover texts name enqueueing transactions, migration
  `0034` sets a transaction-local `lock_timeout`, and the schema fingerprint includes
  column identity. Completed 2026-12-12: keiro-migrations passes 47 examples, and the
  snapshot diff is the single `enqueue_seq ... generated always as identity` line.
- [x] Performance evidence (Validation, "Performance"): the finalize and listing plan
  shapes on the seeded 200,000-row table, the before and after `outbox` guard ratios, and
  the paired HTTP medians are recorded in Surprises & Discoveries and retained under
  `keiro/bench/results/outbox-finalize-fence-v1/`. Completed 2026-12-12; every
  "Required" row is met (see the README there).


## Surprises & Discoveries

- Performance (2026-12-12). All results and files are in
  `keiro/bench/results/outbox-finalize-fence-v1/README.md`; every "Required" row is met.

  - Outbox guard. Before Milestone 4, at `ab5b649c`: 0.821 hot-key, 0.671
    hot-key-nolatency, 1.000 multi-key. After, at `aea3e506`: 0.822, 0.638 and 0.970.
    Both runs gave `GUARD(outbox)=0`, and every "after" ratio is within "before" × 1.05.
    The first "after" run was taken with uncommitted documentation edits
    (`candidate_clean: false`; 0.821, 0.664, 0.983). It was discarded and rerun clean.
  - Finalize plans (200,000 rows, generic plans). With the seeded statistics, which
    have no `publishing` rows, old and new statements both start from
    `keiro_outbox_pending_idx`. The new batch statement hash-joins the claims: 548
    shared buffers against 553 for the old one. With 10,000 rows `publishing` and the
    table re-analyzed, the new statement is a nested loop of `keiro_outbox_pkey` probes
    (`loops=32`): 652 buffers against 703. The single-row statements are identical
    (22 and 21 buffers).
  - Listings (200,000 rows). `--status pending` uses `keiro_outbox_claim_order_idx` and
    reads 71 buffers. The plan expected `source_order_idx`; this is the planner choice
    already noted for Milestone 3. The outbox terminal-status and no-status pages
    read 11,489 buffers, the same as the old statement, but with no 29 MB on-disk sort.
    Inbox pages read 8 to 101 buffers, against 9,616 plus 8,863 temp pages for the old
    statement.
  - HTTP. `GET /wf/list` medians, in the order base `ab5b649c`, candidate `664ec6b7`,
    candidate, base: 2,210.1, 2,229.4, 2,231.7 and 2,213.7 µs. The ratio of means is
    1.008, within the 1.05 limit. The servers used port 19092, because another
    session's container held 9092.

- M5 (2026-12-12): changing the unreleased `0034` changes its checksum. A database that
  applied the earlier bytes, such as a developer database or a Kenshou cell built from
  master, now fails `keiro-migrate up` with `PlanVerificationFailed
  (MigrationChecksumMismatch keiro/0034)` and must be recreated. No released database is
  affected, because 0.28.0.0 is unreleased; the keiro-migrations changelog says so.
  pg-migrate's spec (`docs/initial-spec.md`, "Transactional SQL") runs each transactional
  migration and its ledger row in one transaction, so no `lock_timeout` reset is needed.

- M3 (2026-12-12): with 4,900 `sent` rows followed by 100 `pending` and the table
  analyzed, PostgreSQL 18.6 serves `--status pending --limit 2` from
  `keiro_outbox_claim_order_idx` (`enqueue_seq WHERE status IN ('pending','failed')`),
  not from `keiro_outbox_source_order_idx`. Both are in sequence order, and the bound
  holds either way, so the test accepts either index and asserts fewer than 100 rows
  read. Plans captured on the scratch database:

  ```text
  --status pending: Limit (rows=2) -> Index Scan using keiro_outbox_claim_order_idx (rows=2)
    Index Cond: (enqueue_seq > 0); Filter: source = 's' AND status = 'pending'; Buffers: shared hit=5
  --status sent:    Limit (rows=2) -> Sort (top-N heapsort, 25kB) -> Seq Scan (rows=4900)
    Rows Removed by Filter: 100; Buffers: shared hit=107
  no status:        Limit (rows=2) -> Sort (top-N heapsort, 25kB) -> Seq Scan (rows=5000)
    Buffers: shared hit=107
  ```

- M2 (2026-12-12): plain domain errors are not the only failures with database text.
  `CommandError` has three constructors that carry a `StoreError`: `StoreFailed`,
  `RetryExhausted` and `ConflictFixpoint`. Two inspection errors wrap a `CommandError`:
  `AggregateHydrationFailed` and `ProcessManagerHydrationFailed`. Those two sites now ask
  `commandErrorCarriesStoreDetail` and report `InternalFailure` only when it holds.
  Sites judged and left alone:
  - Timer, projection and workflow read errors, and catalog errors: they carry no
    database text.
  - `ReplayAudit`'s `"error"` field: part of a successful result value, not a failure.
  - The topology file `IOException`: a local file path chosen by the host, not database
    detail.
  The keiro-ops test "retired stored identities" expected `Failed` for a dropped table and
  now expects `InternalFailure`.

Found while drafting, by reading the code at commit `43edc0f6`.

- F24 says `/health` returns the error text "outside the response cap". It does not:
  `health` in `keiro-ops-http/src/Keiro/Ops/Http/Application.hs` builds its body with
  `boundedJson`, which applies `maxResponseBytes`. The leak is real; the cap is not missing.
  The review also omits a third site: a schema-verification failure on a command request
  answers `500 schema_verification_failed` with the same `show` text. The WebSocket path
  (`readView` and `feedServerApp`) already uses fixed strings and needs no change.

- F22 is as described for HTTP. For `/ws` the upgrade does check `Origin`
  (`originAllowed` in `keiro-ops-http/src/Keiro/Ops/Http/WebSocket.hs`), but through the
  same fallback that trusts `Host`, so it has the same hole.

- F23: `listInbox` in `keiro/src/Keiro/Inbox/Schema.hs` is already documented "Test
  helper" and is nonetheless what `keiro-ops inbox list` calls. It orders by
  `(received_at, dedupe_key)`, and no index serves that order since migration
  `0016-keiro-inbox-drop-received-idx.sql` dropped `keiro_inbox_received_idx`.

- F27: plan `docs/plans/299-fence-outbox-finalization-by-claim-generation-to-fix-bug-5.md`
  already exists, unimplemented. It rejects `attempt_count` as the fence because
  `markSkippedStmt` decrements it. That objection does not hold; see the proof in Context
  and Orientation. Its migration number `0033` was since used by another change.

- F26: the Haddock on `expectedSchemaSnapshot` in
  `keiro-migrations/src/Keiro/Migrations/SchemaCheck.hs` says "regenerated through
  migration 0032" while the file already contains `keiro_outbox.enqueue_seq` from `0034`.
  The migration runner, `mori://shinzui/pg-migrate`, deliberately never sets
  `lock_timeout` (its `docs/initial-spec.md` says changing the connection-wide setting
  silently is a defect), so a timeout can only come from the migration's own SQL.

- F36 is as described. The neighbouring test "expires four blocked deliveries once,
  returns all permits, and recovers health" does not have the race: it joins its request
  threads before probing.

Found in the pre-implementation review round of 2026-12-09, by reading the tree at commit
`7d410f36`. No build, test or benchmark was run in that round.

- `/health` has consumers this plan did not list. `scripts/release_consumer.py` lines 101
  to 104 fetch `/keiro/health` from the staged release consumer and require the body to
  equal `{"status": "ok", "schema_drift": [], "mutations_enabled": False}`; its result is
  bound into the release readiness proof, and `agents/skills/release/SKILL.md` line 447
  describes it. After Milestone 2 that request answers `{"status":"ok","mutations_enabled":false}`,
  so the 0.28.0.0 release cut would fail with "Unexpected consumer health", and loosening
  the comparison to match would stop the release proof from checking the migrated schema.
  `jitsurei/ops-http/test/Main.hs` lines 45 to 48 read `schema_drift` from `/health` too.
  Milestone 2 now moves both to `/ready`. `scripts/inspection-http-poll-client.py` line 22
  only waits for a 200 from `/health` and needs no change.

- The cutover paragraph exists in four places, not three: `docs/user/migrations.md` lines
  50 to 54 carry the same "Stop all outbox publishers" text. Milestone 5 said to add a
  paragraph there; it must replace the existing one.

- The index list in Context and Orientation omitted `keiro_outbox_pending_idx`, a full
  (not partial) index on `(status, next_attempt_at, created_at)`
  (`keiro-migrations/expected-schema/native/keiro-v18.txt` line 616). It does not give
  `enqueue_seq` order, so the listing analysis stands, but the planner can use it to find
  the rows of one status, and because `status` is an indexed column no finalization was
  ever a heap-only (HOT) update; the fence does not change that.

- The benchmark evidence named for Milestone 4 is weaker than the plan said.
  `keiro/bench/ProducerIdentityBench.hs` only enqueues and never finalizes. The `outbox`
  guard's three rows (`hot-key`, `hot-key-nolatency`, `multi-key` in
  `keiro/bench/Main.hs`) time `runScenario`: a `TRUNCATE`, seeding 2,000 rows, then a
  drain in which `simulatedPublish` returns `PublishSucceeded` for every row. So the guard
  runs `markSentBatchStmt` about 63 times per sample (batches of 32) on a table that never
  exceeds 2,000 rows, inside an action that also pays the reset, the seeding and, in two
  rows, a simulated broker sleep. It never runs `markFailedStmt`, `markRejectedStmt` or
  `markSkippedStmt`, and its ceiling is a 1.25 ratio against a pinned reference source. A
  slower batch statement could pass it. Validation now adds plan-shape evidence on a large
  table and a before and after comparison of the guard's own ratios.

- Over HTTP/2 Warp does not put the authority in `requestHeaders`. In
  `mori://yesodweb/wai` (`wai/warp/Network/Wai/Handler/Warp/HTTP2/Request.hs`) the request
  is built with `requestHeaderHost = mHost <|> mAuth`, and `:authority` is a pseudo-header
  that never appears as a `Host` entry. A guard that requires exactly one `Host` entry in
  `requestHeaders` would answer 421 to every HTTP/2 client that sends only `:authority`
  (Warp accepts prior-knowledge HTTP/2 on a plain socket). Milestone 1 now falls back to
  `requestHeaderHost`. Confirm against the Warp version in the build plan when
  implementing.

- Synthetic WAI requests without `Host` also appear outside the test suites:
  `scripts/inspection-schema-cost-evidence.hs` line 92 and the retained drivers under
  `keiro/bench/results/inspection/`. The retained drivers are evidence of past runs and
  stay as they are; the live script gains the header in Milestone 1.

- `mori://shinzui/pg-migrate` `docs/initial-spec.md` (design goal 6, "Apply transactional
  SQL and its ledger row atomically", and the "BEGIN … transactionNoRetry" section) says
  each transactional migration runs in its own transaction with its ledger row. So
  `set_config('lock_timeout', '5s', true)` in `0034.sql` ends with that migration. Read the
  runner's code once to confirm before relying on it.

- The `inspection-interference` benchmark in `keiro-ops-http/keiro-ops-http.cabal` is a
  manual writer-capacity harness behind the `compose-example` flag. No `justfile` recipe
  or gate runs it, and its clients (`keiro-ops-http/bench/InspectionClients.hs`) request
  `/keiro/wf/inspect/...`, `/keiro/pm/types` and `/keiro/projection/status`, never
  `/health`, `outbox list` or `inbox list`. They address `127.0.0.1:<port>`, which the
  default host list accepts.

- `keiro-migrations/expected-schema/v18/schemas/keiro/tables/keiro_outbox/cols/` has no
  `enqueue_seq` file: the Codd tree predates `0034`. That belongs to
  `docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md`;
  this plan regenerates only `native/keiro-v18.txt`.


## Decision Log

- Decision (M2, 2026-12-12): three additions beyond the plan.
  - `reportDetail` also escapes CR and LF, so one detail is one log line and cannot
    forge a second entry.
  - A test for 408 `confirmation_timeout`: a stalled body under a one-second read
    deadline, with `/ready` admitted meanwhile.
  - The keiro-ops CLI case runs end to end: it holds `ACCESS EXCLUSIVE` on
    `keiro_outbox` and sets `PGOPTIONS=-c lock_timeout=200`, so `outbox list` fails with
    a real store error, and asserts that the "lock timeout" text reaches standard error.
    `finishOutcome` is not exported, and this proves the whole path.
  Date: 2026-12-12

- Decision (M1, 2026-12-12): host entries are parsed by prefixing them with both
  `http://` and `https://` and comparing the two effective ports. Equal ports mean an
  explicit port; otherwise the entry has none. `validateAllowedHosts` is a separate export
  so that `opsApplicationPrepared` and `composeSurfaces` refuse a bad list at mount, the
  latter with a new `ComposeError` constructor, `InvalidAllowedHosts`.
  `allowedHostsForBind` is exported so that the compose example applies the same
  `--bind` rule as `withHost`.
  Date: 2026-12-12

- Decision: check `Host` in the application (`opsApplication`, `feedsMiddleware`,
  `feedServerApp`, `composeSurfaces`), driven by a new `allowedHosts` field, not only in
  the standalone listener.
  Rationale: `keiro-ops-http` is also a library mounted inside other programs
  (`docs/adr/0057-compose-allocated-inspection-applications-without-changing-their-routes.md`).
  A check in `Keiro.Ops.Http.Server` alone would leave every embedder with the hole.
  Date: 2026-12-10

- Decision: refuse with `421 Misdirected Request` and the fixed body
  `{"error":{"code":"host_not_allowed","message":"request host is not served here"}}`.
  A missing, repeated or unparseable `Host` is refused the same way.
  Rationale: 421 is the status HTTP defines for a request sent to a server that does not
  serve that authority; 403 would read as an authorization failure. The body never echoes
  the header. HTTP/1.1 requires exactly one `Host`, and every browser sends one, so
  refusing its absence costs only synthetic test requests.
  Date: 2026-12-10

- Decision: an allow-list entry is `host` or `host:port`. An entry without a port matches
  any port. The default list is `localhost`, `127.0.0.1` and `[::1]`, without ports. The
  standalone host adds its `--bind` value when that is a specific address or name. When
  `--bind` is a wildcard (`*`, `0.0.0.0`, `::`), nothing is added: only loopback names are
  accepted until the operator passes `--allow-host`, and startup prints a warning.
  Rationale: a browser cannot forge the port of `Host`, so matching it adds no protection,
  while requiring it would break `--port 0`, composed mounts and proxies that drop a
  default port. Failing closed on a wildcard bind is the only default that does not
  re-open the hole; the cost is one flag for remote deployments. This departs from the
  suggestion to pin the listening port; the owner can overturn it by adding the port in
  `withHost` after the socket is bound.
  Date: 2026-12-10

- Decision: no "accept any host" switch.
  Rationale: it would make the same-origin fallback unsafe again. Deployments with
  changing addresses (for example a container probed by pod IP) set the probe's `Host`
  header to `localhost` or sit behind a proxy. `allowedHosts` is a list of text, so a
  wildcard entry can be added later without breaking the type. Owner can overturn.
  Date: 2026-12-10

- Decision: `GET /health` becomes liveness (no permit, no SQL) and the former behaviour
  moves to `GET /ready`.
  Rationale: a monitor pointed at `/health` today restarts a server that is merely busy.
  Keeping `/health` as it is and adding a new liveness path would leave every existing
  probe hazardous. The cost is a breaking change for clients that read `schema_drift` from
  `/health`; they move to `/ready`. Owner can overturn by swapping the two names.
  Date: 2026-12-10

- Decision: database error detail is written to standard error by `keiro-ops-http`; the
  CLI keeps printing it.
  Rationale: the CLI runs in the operator's own terminal with the operator's own database
  credentials. `OpsHttpConfig` derives `Eq` and is compared with the feed handle's copy,
  so it cannot hold a logging function; `withHost` already writes warnings to standard
  error. A structured logging hook is a possible follow-up, not part of this plan.
  Date: 2026-12-10

- Decision: add no index for listing. `outbox list` with `--status sent`, `dead`,
  `rejected` or no status, and `inbox list --status completed` with a late `--after`, are
  bounded scans.
  Rationale: `docs/adr/0040-inspection-surfaces-are-a-bounded-exception-to-the-no-ui-stance.md`
  says a returned-row limit does not bound index maintenance on writes, requires write and
  WAL evidence for any index change, and records that inspection-only indexes were
  withdrawn after costing about 9% of writer capacity. An index covering `sent` rows would
  add an index insertion to every published row. Retained terminal rows are bounded by the
  `gc-sent` retention pass, and HTTP reads run under the inspection pool's statement
  timeout.
  Date: 2026-12-10

- Decision: `inbox list` orders by `dedupe_key` instead of `received_at`.
  Rationale: `(source, dedupe_key)` is the primary key and the only index that can serve a
  page; the old order needs a sort of the whole source. The row shape is unchanged; the
  row order is a listed breaking change. Owner can overturn by accepting a new index.
  Date: 2026-12-10

- Decision: fence finalization on the existing `attempt_count` column and add no column,
  superseding the design in
  `docs/plans/299-fence-outbox-finalization-by-claim-generation-to-fix-bug-5.md`.
  Rationale: only two statements write `attempt_count` (claim adds one, a fenced skip
  subtracts one), and under those two writers a reclaimed claim's count never equals the
  live claim's count. No migration, no extra write, and the failed path loses a statement.
  The constraint it creates (nothing else may lower `attempt_count`) is recorded in
  ADR-68. Owner can overturn in favour of plan 299's `claim_generation` column.
  Date: 2026-12-10

- Decision: change the unreleased `keiro-migrations/migrations/0034.sql` to set
  `lock_timeout` to five seconds for its own transaction; do not change the runner.
  Rationale: no tag contains `0034`, so its text may still change. Without a timeout the
  migration's lock request waits behind any open transaction, and every new enqueue waits
  behind the request. Failing fast makes "stop the writers first" something the migration
  enforces. Five seconds is the owner's to tune.
  Date: 2026-12-10

- Decision: the release consumer's HTTP proof moves from `/keiro/health` to `/keiro/ready`
  and keeps its exact-body comparison; this plan edits `scripts/release_consumer.py`, its
  unit test and the sentence in `agents/skills/release/SKILL.md`.
  Rationale: the proof exists to show that the staged archives serve a schema-verified
  surface against a freshly migrated database. After the health split only `/ready`
  verifies the schema. Leaving the script alone breaks the release cut; matching the new
  liveness body would keep it green while removing what it proves. The change lands with
  Milestone 2 because that milestone is what breaks it. The MasterPlan gives release-gate
  scripts to plan 364; this one script is edited here and plan 364 is told.
  Date: 2026-12-09

- Decision: the host guard reads the authority from the single `Host` entry of
  `requestHeaders` and, when there is none, from WAI's `requestHeaderHost`.
  Rationale: Warp fills only `requestHeaderHost` for an HTTP/2 request that carries
  `:authority`. Without the fallback the guard would refuse every such client. More than
  one `Host` entry is still refused, and a request with neither is still refused.
  Date: 2026-12-09

- Decision: "the `outbox` guard passed" is not accepted as the performance evidence for
  this plan. Acceptance is the per-path table in Validation: plan shapes on a seeded
  200,000-row table for the finalize and listing statements, the guard's ratios before
  and after Milestone 4 compared with each other, and paired medians for one HTTP read.
  Rationale: the owner asked that the initiative cause no performance regression. The
  guard times a reset, a seeding and a drain on a 2,000-row table against a 1.25 ceiling
  and runs only the success path, so on its own it cannot show that the changed finalize
  statements cost the same, and nothing measures the HTTP surface or the listings.
  Date: 2026-12-09


## Outcomes & Retrospective

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original purpose. Before marking the plan complete,
distill durable project context from the Decision Log, Surprises & Discoveries, and
this section into docs/adr/. Keep task-local execution details here.

2026-12-12, complete. The plan closed every finding it set out to close, in five
commits plus one evidence commit:

- F28 (`96747b7d`). A Host that is not allow-listed gets 421 before routing, CORS or
  verification. `--allow-host` extends the list.
- F36, F33 and F35 (`3614351f`):
  - `/health` is liveness outside admission, and `/ready` carries the old body.
  - The mutation confirmation is read and checked before a permit is taken.
  - Store errors reach clients only as `store_error`. The detail goes to the host's
    standard error, truncated and escaped.
- F23 (`ac4b1b5f`). `outbox list` and `inbox list` page in SQL with `--after`.
- F27 and BUG-5 (`aea3e506`). Every outbox finalization is fenced on the claim's
  attempt count, and BUG-5 is fixed. Plan 299's `claim_generation` column is not
  needed.
- F26 (`664ec6b7`). The 0.27 to 0.28 cutover text names the enqueueing transactions.
  `0034` waits at most five seconds for its lock, and the schema fingerprint records
  column identity.
- Evidence (`54ff9be1`). Every performance row is met. The ratios are recorded in
  Surprises & Discoveries.

Gaps and accepted costs:

- An outbox listing filtered to a terminal status, or not filtered, still scans the
  source's rows to find the first 100. It does so without the on-disk sort and the
  200,000-row decode it had before. An index for that case is left as a proposal.
- Mutation bodies are read outside the permit count. Each is bounded by 1 KiB and the
  read deadline.
- Changing the unreleased `0034` invalidates any database built from earlier master
  commits (`MigrationChecksumMismatch`). The keiro-migrations changelog says so.

Lessons:

- The planner's index choice for a pending page (`claim_order_idx`) differed from the
  plan's guess. Tests that pin an index name make plans brittle; the listing test
  asserts a rows-read bound and accepts either sequence-ordered index.
- A guard run while documentation edits are uncommitted records
  `candidate_clean: false`. Commit or stash before recording evidence.

`nix develop -c just verify` passed (exit 0) at `54ff9be1` with the plan's final edits.
It printed the expected red output of the intentional mutation scripts, and each
reported PASS.

Durable context went to ADR-53 (host policy, liveness and readiness), ADR-57
(the allow-list composes with origins) and ADR-68 (the finalize fence, `0034`'s lock
and its bounded wait).


## Context and Orientation

This plan is EP-6 of
`docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`.
It has no dependency on another child plan. The MasterPlan gives it sole ownership of
`keiro/src/Keiro/Outbox/Schema.hs` within the initiative, and says its outbox upgrade
guidance belongs in the same section of the upgrade edge as the preflight owned by
`docs/plans/361-make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade.md`.
`docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md`
does the final changelog reconciliation and will not rewrite the three cutover texts this
plan corrects.

### The packages

`keiro` is the runtime library. `keiro-ops` is a library and executable that parses
operator commands (`outbox list`, `wf list`, and so on) and runs them against the
database. `keiro-ops-http` wraps that command tree in a WAI application (WAI is the
Haskell web application interface; Warp is the server that runs one). `keiro-migrations`
holds the numbered SQL files and a schema check. `jitsurei` is the worked example
application; `jitsurei/ops-http` is its HTTP host.

### The HTTP surface

`opsApplicationPrepared` in `keiro-ops-http/src/Keiro/Ops/Http/Application.hs` is the
application. For each request `dispatch` either answers at once (`Immediate`) or returns
work to run under the budget (`Inspected`). The budget, in `Budget.hs`, is an "inspection
permit" counter: four slots by default, no queue, `503 inspection_busy` when full. This is
called admission. `withInspectionAdmission` holds the permit through response delivery, so
a client that reads slowly keeps its slot for up to `deliveryDeadlineSeconds` (30).

A command classified as a mutation by `isMutation` must be a `POST`. An empty body
previews; the body `{"confirm":"execute"}` executes. That body is the confirmation.
`readConfirmation` reads at most 1 KiB of it, today inside the permit.

`originAllowed` in `Cors.hs` decides whether a mutation or WebSocket upgrade carrying an
`Origin` header is allowed. It accepts an origin on the configured list, or, as the
"same-origin fallback", an origin equal to the request's scheme plus its own `Host`
header. Nothing checks `Host`. Reads are not origin-checked.

`Host.hs` is the standalone program: `hostOptionsParser` defines `--bind` (default
`127.0.0.1`), `--port`, `--enable-mutations`, `--allow-origin`; `withHost` opens a
dedicated database pool with a two-second statement timeout, builds the application with
WebSocket feeds (`opsApplicationWithFeeds` in `WebSocket.hs`), and starts the listener
(`Server.hs`, where `--bind '*'` means every interface). `Compose.hs` mounts several
already built applications under path prefixes (`/keiro`, `/kiroku`); this is the composed
mode.

`/health` is special-cased in `dispatch` as `Inspected False health`: it takes a permit
and runs `verify`, the comparison of the live schema with the snapshot compiled into the
binary. `verify` turns a pool or session error into `Text.pack (show err)`, and `health`
and `budgetedCommand` put that text in the response.

In `keiro-ops`, a command returns an `OpsOutcome` (`keiro-ops/src/Keiro/Ops/Render.hs`).
`Failed Text` carries both authored messages ("workflow x was not found") and `show` of a
`StoreError`; the `runAction` helper in each of `Outbox.hs`, `Inbox.hs`, `Pgmq.hs`,
`Projection.hs`, `Rebuild.hs`, `Shard.hs`, `Stream.hs` and `Snapshot.hs` does
`either (Failed . Text.pack . show)`, and `Aggregate.hs`, `ProcessManager.hs`,
`ReplayAudit.hs`, `Timer.hs`, `Workflow.hs` and `WorkflowHeaderCache.hs` have explicit
sites. HTTP renders `Failed` as `422 command_failed` with the message.

### The outbox

The outbox is the table `keiro.keiro_outbox`. A command transaction "enqueues" a row
(`enqueueOutboxTx`, `enqueueProducerOutboxTx` in `keiro/src/Keiro/Outbox/Schema.hs`)
meaning "publish this integration event". A publisher "claims" rows with `claimSql`: it
sets `status = 'publishing'` and `attempt_count = attempt_count + 1` and returns the rows.
After calling the broker it "finalizes" each row to `sent`, `rejected`, `failed` or `dead`
(`markSentStmt`, `markSentBatchStmt`, `markRejectedStmt`, `markFailedStmt`,
`markSkippedStmt`; the worker is `markProcessedOutcomes` in `keiro/src/Keiro/Outbox.hs`).
A maintenance pass returns rows stuck in `publishing` to `failed` (`requeueStuckStmt`) so
another publisher can claim them; that is a "reclaim". Every finalize statement matches
`outbox_id = $1 AND status = 'publishing'` and nothing else, so a publisher that stalled
and was reclaimed still matches the new publisher's claim.

Why `attempt_count` is a sufficient fence. Its only writers are the claim (plus one) and
`markSkippedStmt` (minus one, used when an earlier row of the same ordered group failed).
Suppose a publisher holds a claim with count `t` and is reclaimed: the requeue leaves the
count at `t`, and the next claim makes it `t + 1`. From then on, whenever the row is
`publishing` its count is at least `t + 1`: a skip can only be issued by the live holder
(it is fenced too), takes the count from some `c >= t + 1` to `c - 1 >= t` and leaves the
row `failed`, and the next claim raises it to `c` again. So the stale publisher's `t`
never equals a live claim's count. The fence does not give each claim a unique id (a
publisher that skipped and its successor share a count), which is harmless because a
publisher finalizes a row once. The fence would break if anything else lowered
`attempt_count`, for example a future "replay a dead row" command that resets it.

`listOutboxStmt` is `WHERE source = $1 ORDER BY enqueue_seq` with no limit;
`applyListOptions` in `keiro-ops/src/Keiro/Ops/Outbox.hs` filters and truncates in
Haskell. `enqueue_seq` is a `bigint GENERATED ALWAYS AS IDENTITY` column added by
`keiro-migrations/migrations/0034.sql`, which also backfills it with a full-table
`UPDATE` and rebuilds three indexes, all inside one transaction that holds an
`ACCESS EXCLUSIVE` lock (the strongest table lock; it blocks reads and writes) from its
first statement.

The indexes on the outbox after `0034`, from
`keiro-migrations/expected-schema/native/keiro-v18.txt`: `keiro_outbox_source_order_idx`
on `(source, enqueue_seq)` for rows whose status is not `sent`, `dead` or `rejected`;
`keiro_outbox_claim_order_idx` on `(enqueue_seq)` for `pending` and `failed`;
`keiro_outbox_head_of_line_idx` on `(source, message_key, enqueue_seq)`;
`keiro_outbox_source_message_id_key` unique on `(source, message_id)`;
`keiro_outbox_sent_gc_idx` on `(published_at)` for `sent`; `keiro_outbox_pending_idx`, a
full index on `(status, next_attempt_at, created_at)`; and the primary key. The inbox
has its primary key `(source, dedupe_key)`, `keiro_inbox_backlog_idx` on `(status)` for
`processing` and `failed`, and `keiro_inbox_completed_idx`.

`schemaSnapshotStatement` in `keiro-migrations/src/Keiro/Migrations/SchemaCheck.hs`
renders one line per column from `pg_attribute` (type, `not null`, generated expression or
default). It does not read `attidentity`, so `enqueue_seq` appears as `bigint not null`
whether or not it is an identity column.

### ADRs

`docs/adr/0053-the-http-operational-surface-is-a-transport-over-the-ops-command-tree.md`
defines the origin rule ("match the allow-list or request scheme/Host"), says "`/health`
shares admission and may return inspection_busy during saturation", and describes
confirmation and deadlines. Milestones 1 and 2 amend it.
`docs/adr/0057-compose-allocated-inspection-applications-without-changing-their-routes.md`
says composition reuses the standalone origin policy at the outer layer; Milestone 1 adds
the host policy there.
`docs/adr/0040-inspection-surfaces-are-a-bounded-exception-to-the-no-ui-stance.md` is the
writer-cost rule quoted in the Decision Log.
`docs/adr/0056-inspection-feeds-own-bounded-shared-drivers-and-an-active-only-wake-cursor.md`
is why feeds verify the schema on every refresh; this plan leaves that alone.
`docs/adr/0068-outbox-publication-follows-enqueue-sequence.md` decides that
`enqueue_seq` orders claims and listings; Milestones 4 and 5 add the fence and the
migration lock to it. No cross-repository ADR applies.


## Plan of Work

Five milestones in three groups that can land in any order: HTTP (1 and 2), listing (3),
outbox (4 and 5). Within the HTTP group do Milestone 1 first, because it changes the test
helpers Milestone 2 also edits.

### Milestone 1: a Host allow-list in front of every request (F22)

At the end, no code path reaches routing, CORS handling or a WebSocket upgrade with a
`Host` that is not allowed, and the same-origin fallback cannot be reached without it.

Add `allowedHosts :: ![Text]` to `OpsHttpConfig` in
`keiro-ops-http/src/Keiro/Ops/Http/Config.hs`, export
`defaultAllowedHosts = ["localhost", "127.0.0.1", "[::1]"]`, and use it in
`defaultOpsHttpConfig`. In `Cors.hs` add and export `hostAllowed :: [Text] -> Bool ->
RequestHeaders -> Bool` and `hostGuard :: [Text] -> Middleware`. `hostAllowed` requires
exactly one `Host` header, parses it with the existing `parseOrigin` (prefix `http://` or
`https://` by the `secure` flag) so host case and default ports are normalized the same
way as origins, and accepts it when some entry has the same host and either no port or
the same effective port. `hostGuard` answers the fixed 421 body from the Decision Log,
with no CORS header, and otherwise calls the inner application. Entries are parsed once;
`opsApplicationPrepared` fails at mount with `userError` on an entry that does not parse
or on an empty list, as `newInspectionBudget` does for limits.

`hostGuard` builds the header list it hands to `hostAllowed` like this: if
`requestHeaders` has one or more `Host` entries, use them as they are (two are refused);
if it has none and `requestHeaderHost request` is `Just authority`, use the single entry
`(hHost, authority)`; otherwise refuse. This is for HTTP/2, where Warp puts `:authority`
in `requestHeaderHost` and adds no `Host` entry (see Surprises & Discoveries). The guard
must stay pure: it parses one short header per request, takes no permit, and touches no
pool, `IORef` or clock. That property is what the Performance section relies on.

Change `originAllowed` to take the host list as its first argument and to use the
fallback only when `hostAllowed` holds. Apply `hostGuard` outermost in three places: in
`opsApplicationPrepared` outside `corsMiddleware`; in `feedsMiddleware` before the `/ws`
test; and in `composeSurfaces`, where `ComposeConfig` changes from a newtype to a record
with `allowedOrigins` and `allowedHosts` (default `defaultAllowedHosts`), so sibling
surfaces and the root index are covered. `feedServerApp`, which is exported for hosts that
run a raw WebSocket server, rejects with 421 `host_not_allowed` before its origin check.
A composed Keiro child checks again; the check is a pure header comparison.

In `Host.hs` add `--allow-host HOST[:PORT]` (repeatable). `withHost` computes the
effective list as the defaults, plus `--bind` unless it is `*`, `0.0.0.0` or `::`, plus
the `--allow-host` values, before the feed handle is created (the feed handle and the
application must receive equal configs). `mainWithHooks` prints the accepted hosts in its
"listening on" line and, for a wildcard bind with no `--allow-host`, a warning that only
loopback names are accepted. `keiro-ops-http/example/Compose.hs` gains the same flag.

Behind a TLS-terminating proxy the existing guidance stays: pass
`--allow-origin https://ops.example.com`, because the server sees plain HTTP and forwarded
headers are not trusted. If the proxy forwards the public `Host`, also pass
`--allow-host ops.example.com`; if it rewrites `Host` to the upstream address
(`127.0.0.1:9092`), the default list already accepts it. `X-Forwarded-Host` is never read.

Tests, in `keiro-ops-http/test/Main.hs`. First add `Host: localhost` to the `call` helper
and to each direct `setPath defaultRequest` construction there and in
`test/Test/ComposeSpec.hs`, `TopologySpec.hs` and `WebSocketSpec.hs` (synthetic WAI
requests carry no `Host`). Add the same header to the synthetic request in
`scripts/inspection-schema-cost-evidence.hs`; leave the retained drivers under
`keiro/bench/results/inspection/` untouched. Add a case for the HTTP/2 form: a request
with no `Host` entry and `requestHeaderHost = Just "evil.example:9092"` answers 421, and
one with `requestHeaderHost = Just "localhost:9092"` is served. Then add, under "HTTP
boundary": a unit case for `hostAllowed`
(accepts `LOCALHOST`, `localhost:9092`, `127.0.0.1:1`, `[::1]:9092`, and `ops.example`
only when listed; refuses none, two, `evil.example:9092`, `localhost.`,
`localhost@evil.example`, and a listed `ops.example:8443` presented on another port); a
case that an application with mutations enabled answers 421 `host_not_allowed` to
`GET /wf/list`, to `POST /outbox/maintenance-pass` with the confirmation body, and to
`OPTIONS` preflight, each sent with `Host: evil.example:9092` and
`Origin: http://evil.example:9092`, and that the POST ran no schema verification (use the
counting `OpsHttpOperations` seam as the "mounts idly" test does); a case over a real
socket with `withHost`-style feeds that a `/ws` upgrade with those headers is rejected
with 421 while one with `Host: 127.0.0.1:<port>` is accepted; and a case that
`originAllowed` with an allowed `Origin`-equals-`Host` pair still passes for `localhost`.
In `ComposeSpec.hs` add that the composed root and `/kiroku/...` refuse the foreign host.
Update the existing "normalizes parsed origins" case for the new argument.

Acceptance: `nix develop -c cabal test keiro-ops-http:keiro-ops-http-test
--test-show-details=direct` and `nix develop -c cabal test
jitsurei-ops-http:jitsurei-ops-http-test --test-show-details=direct` pass, and the manual
check in Validation shows 421.

### Milestone 2: fixed error bodies, liveness outside admission, and the racy test (F24, F25, F36)

At the end, `/health` never takes a permit, `/ready` is the old `/health`, an invalid or
slow confirmation never holds a permit, and database error text goes to standard error.

In `keiro-ops/src/Keiro/Ops/Render.hs` add the constructor `InternalFailure !Text` to
`OpsOutcome`: detail for the operator that must not be sent to a remote client. Replace
`Failed` with it at every site where the text is `show` of a `StoreError`, a pool error or
a session error. Find them with

```bash
grep -n "Text.pack (show\|Text.pack . show" keiro-ops/src/Keiro/Ops/*.hs keiro-ops/src/Keiro/Ops.hs
```

and judge each hit: the `runAction` helpers and the explicit `Left storeError` arms
change; `showText`, `timeText` and cell rendering do not; fallbacks that put `show err`
into an `InspectionFailed` detail (`Projection.hs`, `Timer.hs`, `Workflow.hs`,
`Rebuild.hs`, `ProcessManager.hs`) change when `err` can contain a database error.
`finishOutcome` in `keiro-ops/src/Keiro/Ops.hs` prints `InternalFailure` exactly as it
prints `Failed`, so CLI output is unchanged.

In `keiro-ops-http` add an unexposed module `Keiro.Ops.Http.Diagnostics` with
`reportDetail :: Text -> Text -> IO ()`, which writes `keiro-ops-http: <code>: <detail>`
to standard error, truncated to 4,096 characters. In `Application.hs`: `renderOutcome`
maps `InternalFailure detail` to `500` with code `store_error` and message "the database
operation failed or timed out; narrow the request or see the host log", and reports the
detail; `budgetedCommand` answers a `verify` failure with `500
schema_verification_failed` and message "schema verification could not be completed";
the readiness body on failure is `{"status":"unavailable"}` with no `message`. Both report
the detail. `OpsHttpOperations.verifySchema` keeps its type; its `Left` is now log text.

Split health. In `dispatch`, `["health"]` with `GET` returns `Immediate` `200`
`{"status":"ok","mutations_enabled":<bool>}`: no permit, no SQL. `["ready"]` with `GET`
returns `Inspected False health`, the present behaviour and body. Neither word is a
command in `commandParser`. Both remain subject to the request-size cap and the host
guard.

Move the other readers of `/health` that need the schema answer. In
`scripts/release_consumer.py`, `health_check` requests `/keiro/ready` instead of
`/keiro/health` and keeps the exact comparison with
`{"status": "ok", "schema_drift": [], "mutations_enabled": False}`; the function name,
the `"health"` key in the proof record and the log line stay, so stored proofs keep their
shape. Update `scripts/tests/test_release_workflow.py` where it names the path, and the
sentence "builds and serves `/keiro/health`" in `agents/skills/release/SKILL.md` to say
`/keiro/ready`. In `jitsurei/ops-http/test/Main.hs` the case that reads `status`,
`schema_drift` and `mutations_enabled` from `/health` reads them from `/ready`, and gains
one assertion that `/health` answers 200 with `status` `ok`. Do not weaken either
comparison to fit the liveness body.

Read the confirmation before admission. Move `readConfirmation` out of the `Inspected`
action into `dispatch`, after the origin and `mutations_disabled` refusals, wrapped in
`withInspectionDeadline limits.readDeadlineSeconds`; on expiry answer `408` with code
`confirmation_timeout`. A 413, 415 or 400 confirmation error becomes `Immediate`. The
order "origin before any body read" that ADR-53 states is preserved.

Fix the race (F36). After the health split, every test that used `/health` to observe
admission or schema state must use `/ready`: in `keiro-ops-http/test/Main.hs` the cases
"bounds stored payloads…", "bounds requests and results…", "holds admission during
response delivery…", "expires four blocked deliveries…", "terminates a backpressured Warp
delivery…" and "detects drift after construction…". In "terminates a backpressured Warp
delivery and recovers admission", `delivered` is filled inside the response callback while
the permit is released only after the callback returns to the bracket in
`withInspectionAdmission`. Replace the single probe after `takeMVar delivered` with a
helper `eventuallyStatus` that requests `/ready` every 10 ms until it answers 200 or five
seconds pass, and fails with the last status otherwise. The observable condition is "a
request is admitted again", not "the callback returned".

New cases: `/health` answers 200 while four blocked `/ready` deliveries hold every permit
and performs no verification (counting seam); `/ready` answers 503 `inspection_busy` in
the same state; with a `verifySchema` seam returning `Left "secret-host:5432 password"`,
neither `/ready`, a read, nor a mutation response contains `secret`; a command seam
returning `InternalFailure "secret"` yields 500 `store_error` without it; a mutation
whose body is 2 KiB answers 413 while the single permit is held by another request (so it
was not admitted); and `POST` with `Content-Type: text/plain` answers 415 in the same
state. In `keiro-ops/test/Main.hs` add that the CLI still prints the detail for
`InternalFailure`.

Acceptance: the two test suites pass, `nix develop -c python3 -m unittest discover -s
scripts/tests -p 'test_release_workflow.py'` passes, and the repeat loop in Concrete Steps
passes 200 runs.

### Milestone 3: page `outbox list` and `inbox list` in SQL (F23)

At the end the two commands send one bounded query, and `--after` continues a listing.

In `keiro/src/Keiro/Outbox/Schema.hs` add

```haskell
data OutboxPage = OutboxPage
  { source :: !Text,
    after :: !(Maybe EnqueueSeq),
    status :: !(Maybe OutboxStatus),
    destination :: !(Maybe Text),
    limit :: !Int
  }

listOutboxPage :: (Store :> es) => OutboxPage -> Eff es [OutboxRow]
```

backed by `listOutboxPageStmt :: Maybe OutboxStatus -> Statement (Text, Int64, Maybe
Text, Int64) [OutboxRow]`. The SQL is `selectAllSql` plus `WHERE source = $1 AND
enqueue_seq > $2`, then `AND status = '<literal>'` when a status is given, then
`AND ($3::text IS NULL OR destination = $3) ORDER BY enqueue_seq LIMIT $4`. The status
must be a literal in the statement text, produced from `statusText` of the closed
`OutboxStatus` type (as `claimStmt` builds its text from the policy), because PostgreSQL
cannot prove that a parameter satisfies a partial index's predicate. `after` defaults to
0; sequences start at 1. Re-export from `Keiro.Outbox`. Keep `listOutbox` and change its
Haddock to say it loads every row of a source and is for tests and benchmarks.

Which index serves which combination. With `--status pending`, `publishing` or `failed`:
`keiro_outbox_source_order_idx`, already in `(source, enqueue_seq)` order, so the scan
stops after `limit` matches; a `--destination` filter is applied along that scan and is
bounded by the size of the non-terminal backlog. With `--status sent`, `dead` or
`rejected`, or with no status: no index has this order. PostgreSQL reads the source's
rows (through `keiro_outbox_source_message_id_key` or a sequential scan) and keeps the
best `limit` rows in a bounded top-N sort. Memory and transferred rows are bounded by
`limit`; rows examined are bounded by the retained rows of the source, which `outbox
gc-sent` bounds, and over HTTP by the two-second statement timeout, which now surfaces as
`500 store_error`. This is the decision recorded above; capture `EXPLAIN` for one case of
each kind in Surprises & Discoveries.

In `keiro/src/Keiro/Inbox/Schema.hs` add `listInboxPage` over `InboxPage { source,
after :: Maybe Text, status :: Maybe InboxStatus, limit }` with `WHERE source = $1 AND
dedupe_key > $2` (default `''`), an optional literal status, `ORDER BY dedupe_key LIMIT
$3`. The primary key serves every combination in order; for `processing` and `failed` the
planner may instead use `keiro_inbox_backlog_idx` and sort the small backlog.

In `keiro-ops/src/Keiro/Ops/Outbox.hs` and `Inbox.hs` add `after` to `ListOptions`
(`--after SEQ`, a non-negative integer; `--after KEY` for the inbox), call the page
functions, and delete `applyListOptions` and `filterByStatus`. Headers, row cells and JSON
objects do not change; the JSON stays a bare array. The cursor for the next page is the
last row's `enqueue_seq` (outbox) or `dedupe_key` (inbox), both already in the JSON. Over
HTTP the option is `?after=`, with no transport edit.

Tests. In `keiro/test/Main.hs`: `listOutboxPage` returns rows in `enqueue_seq` order,
honours `after`, each status, destination and their combination, and equals the old
Haskell filter over `listOutbox` for a mixed fixture; the same for `listInboxPage`. In
`keiro-ops/test/Main.hs` under "outbox handlers": parse cases for `--after` (accepts `0`
and `41`, rejects `-1` and `x`); a case that inserts 5,000 rows for one source with
`generate_series`, of which the 4,900 with the lowest sequences are `sent` and the last
100 `pending`, runs `ANALYZE keiro.keiro_outbox` (an unanalyzed table makes the plan
choice arbitrary), then runs `outbox list --source s --limit 2 --status pending` and
asserts two rows and, through `pg_stat_xact_user_tables` or `EXPLAIN (ANALYZE, FORMAT
JSON)` of the same statement text, that fewer than 100 rows were read (with the `sent`
rows first, only the partial index can meet that bound); and a paging case that walks the
source with `--after` and sees every row once.

Acceptance: `nix develop -c cabal test keiro:keiro-test --test-show-details=direct
--test-options='--match "Page"'` and `nix develop -c cabal test keiro-ops:keiro-ops-test
--test-show-details=direct` pass.

### Milestone 4: fence finalization by the claim's attempt count (F27, BUG-5)

At the end a finalization changes a row only when the row is `publishing` and its
`attempt_count` equals the count the finalizing publisher received from its claim.

In `keiro/src/Keiro/Outbox/Schema.hs` add

```haskell
data OutboxClaim = OutboxClaim {outboxId :: !OutboxId, attempt :: !Int}

outboxClaim :: OutboxRow -> OutboxClaim
```

and change `markOutboxSent`, `markOutboxSentBatch`, `markOutboxSentBatchTx`,
`markOutboxRejectedTx`, `markOutboxFailedTx` and `markOutboxSkippedTx` to take an
`OutboxClaim` (a list of them for the batch forms) where they take an `OutboxId`. No
id-only form remains, so a caller cannot reintroduce the bug. Each single-row statement
gains `AND attempt_count = $n`. The batch statement becomes

```sql
UPDATE keiro.keiro_outbox AS o
SET status = 'sent', published_at = $3, last_error = NULL, updated_at = $3
FROM unnest($1::uuid[], $2::bigint[]) AS claim(outbox_id, attempt_count)
WHERE o.outbox_id = claim.outbox_id
  AND o.attempt_count = claim.attempt_count
  AND o.status = 'publishing'
```

`markOutboxFailedTx` no longer runs `readAttemptCountStmt`: the claim carries the count,
so `shouldDie = claim.attempt >= maxAttempts`; delete that statement. In
`keiro/src/Keiro/Outbox.hs`, `markProcessedOutcomes` builds claims with `outboxClaim` from
the batch rows it already holds: the `sentIds` and `rejectedRows` fields of its internal
marks record, filled by `groupMarks` from `row ^. #outboxId`, carry `outboxClaim row`
instead. The publisher callback keeps its type, `[OutboxRow] -> Eff es [(OutboxId,
PublishOutcome)]`, so no publisher outside this repository changes. Update the Haddocks
that describe the status-only guard. No benchmark source calls a finalize function
(`keiro/bench/ProducerIdentityBench.hs` only enqueues; `keiro/bench/Main.hs` and
`keiro/retention/Retention/Legs.hs` go through `publishClaimedOutbox`), so none needs an
edit.

Cost on the publish path, per row: one more `bigint` array element sent and one integer
comparison on a row already located by primary key; no new statement, index, column or
write. The failed path sends one statement fewer. One thing does change shape: the batch
statement goes from `outbox_id = ANY($1)` to a join against `unnest`, and the planner
estimates the two differently. The join must still be a nested loop that probes
`keiro_outbox_pkey` once per claim, also under a generic plan (hasql prepares the
statement, and PostgreSQL may switch a prepared statement to a generic plan after five
executions). Validation, "Performance", says how to show that. If the generic plan scans
the table instead, keep the statement text and report it in Surprises & Discoveries before
going further; do not ship it.

Tests in `keiro/test/Main.hs`, a new group "stale publisher": enqueue one row; claim it
(P1, attempt 1); set `updated_at` an hour back with raw SQL; run `requeueStuckOutbox`;
claim again (P2, attempt 2). Then P1's `markOutboxFailedTx` returns `Nothing`, its
`markOutboxSent` returns `False`, its reject and skip return `False`, its batch mark
returns 0, and after each the row is still `publishing` with attempt 2; P2's
`markOutboxSent` returns `True` and the row is `sent`. Repeat with `maxAttempts = 1` for
the `dead` arm. A second case pins the decrement argument: P1 claims and is reclaimed, P2
claims and skips, P3 claims; P1's finalization still changes nothing and P3's succeeds.
These cases fail on today's tree with `expected: Nothing but got: Just OutboxFailed`.

Records. Set `status: fixed`, `fixedVersion: "unreleased"` and a `resolution` line in
`docs/bug-reports/5-stale-outbox-publisher-finalizes-reclaimed-claim.md`, rewrite its
"Status and implementation" section, and add the entry the bundle's log requires in
`docs/bug-reports/log.md` (follow the BUG-18 entry). Note in the Outcomes of
`docs/plans/299-fence-outbox-finalization-by-claim-generation-to-fix-bug-5.md` that this
plan superseded it. Add to `docs/adr/0068-outbox-publication-follows-enqueue-sequence.md`:
finalization is fenced on `attempt_count`; only the claim and the fenced skip may write
that column; an operator replay must not lower it.

Acceptance: `nix develop -c cabal test keiro:keiro-test --test-show-details=direct
--test-options='--match "stale publisher"'` passes, `nix develop -c just
bug-reports-validate` and `adr-validate` pass, and the finalization rows of the
Performance table in Validation have their evidence.

### Milestone 5: the migration lock, said and enforced (F26)

At the end the cutover text is correct, the migration fails fast, and identity is part of
the schema fingerprint.

Text. The same paragraph appears in the Unreleased section of `CHANGELOG.md`, the
Unreleased section of `keiro-migrations/CHANGELOG.md`, the Preconditions of
`blueprints/keiro-upgrade/migrations/0.27.0.0-to-0.28.0.0.md`, and the section "Outbox
enqueue order in 0.28.0.0" of `docs/user/migrations.md`. Replace it in all four with text
that says: migration `0034` takes an exclusive lock on `keiro.keiro_outbox`
with its first statement and holds it while it rewrites every retained row and rebuilds
three indexes; for that whole time every transaction that enqueues an outbox row (command
handlers, process managers and routers that publish, as well as publishers, the
maintenance pass and `outbox` inspection reads) waits; stop publishers and let in-flight
sends finish, and either stop the services that enqueue or accept that their commands
stall and may time out; run `keiro-ops outbox gc-sent --force` first to shrink the table;
the migration waits at most five seconds for the lock and then fails with PostgreSQL
error `55P03` having changed nothing, in which case find the open transaction and run it
again; start 0.28.0.0 publishers afterwards, never a mix of versions. In
`keiro-migrations/CHANGELOG.md` put the entry under a `### Breaking Changes` heading (the
bullets there are outside the four required headings today; move only the ones this plan
touches).

SQL. Insert as the first statement of `keiro-migrations/migrations/0034.sql`

```sql
SELECT set_config('lock_timeout', '5s', true);
```

(the third argument makes it transaction-local, the form migration `0029.sql` already
uses), then replace the `0034.sql` line of `keiro-migrations/migrations.native.lock` with
the output of `shasum -a 256 keiro-migrations/migrations/0034.sql`. Before relying on
"transaction-local", confirm in the `mori://shinzui/pg-migrate` source (find it with
`mori registry show shinzui/pg-migrate --full`) that a transactional migration runs in
its own transaction; if several run in one, add `SELECT set_config('lock_timeout', '0',
true);` as the last statement. Its `docs/initial-spec.md` says it does (design goal 6 and
the section on transactional SQL), so expect to need no reset. The timeout bounds only the
wait for the lock. It does not shorten the time the lock is held, which is the rewrite of
every retained row plus three index builds and is the same as before this plan.

Fingerprint. In `schemaSnapshotStatement`, append to the column line, after the `not
null` fragment, `' generated always as identity'` when `a.attidentity = 'a'` and
`' generated by default as identity'` when it is `'d'`. Regenerate the snapshot with the
command in Concrete Steps; the only changed line must be

```text
column	keiro_outbox.enqueue_seq	bigint not null generated always as identity
```

Correct the "regenerated through migration 0032" Haddock to `0034`.

Tests in `keiro-migrations/test/Main.hs`: after migrating, `ALTER TABLE keiro.keiro_outbox
ALTER COLUMN enqueue_seq DROP IDENTITY` makes schema verification report drift on that
column (it reports none today); with a second connection holding `BEGIN; LOCK TABLE
keiro.keiro_outbox IN ROW EXCLUSIVE MODE` on a database migrated through `0033`, applying
`0034` fails within ten seconds with a lock-timeout error and leaves no `enqueue_seq`
column, and succeeds after the lock is released. The existing case "0034 numbers retained
rows by timestamp, source position and ID" must still pass.

Add the lock and the timeout to the migration-lock consequence in ADR-68
(`docs/user/migrations.md` is covered by the text replacement above).

Acceptance: `nix develop -c cabal test keiro-migrations:keiro-migrations-test
--test-show-details=direct` passes and `git diff --stat
keiro-migrations/expected-schema` shows one changed line.


## Concrete Steps

All commands run from the repository root, `/Users/shinzui/Keikaku/bokuno/keiro`, through
the Nix development shell. Do not enter the shell from a package directory: it would
create a stray database cluster there.

Commit at each milestone with a Conventional Commits subject (for example
`fix(ops-http): refuse requests whose Host is not allow-listed`) and these trailers:

```text
MasterPlan: docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md
ExecPlan: docs/plans/362-close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock.md
Intention: intention_01m9enj4v5e5z8ek8vm51j02wy
```

Per-milestone suites:

```bash
nix develop -c cabal test keiro-ops-http:keiro-ops-http-test --test-show-details=direct
nix develop -c cabal test jitsurei-ops-http:jitsurei-ops-http-test --test-show-details=direct
nix develop -c cabal test keiro-ops:keiro-ops-test --test-show-details=direct
nix develop -c cabal test keiro:keiro-test --test-show-details=direct
nix develop -c cabal test keiro-migrations:keiro-migrations-test --test-show-details=direct
```

Demonstrating the F36 fix. First show the race deterministically: temporarily (do not
commit) add `threadDelay 200000` before the permit decrement in the release action of
`withInspectionAdmission` in `keiro-ops-http/src/Keiro/Ops/Http/Budget.hs`. The old test
then fails every time with `expected: 200 but got: 503`; the rewritten test passes. Remove
the delay. Then run the rewritten test 200 times with eight copies in parallel as load:

```bash
nix develop -c bash -c '
  cabal build keiro-ops-http:test:keiro-ops-http-test &&
  bin=$(cabal list-bin keiro-ops-http:test:keiro-ops-http-test) &&
  seq 1 200 | xargs -P 8 -I{} "$bin" --match "backpressured Warp" >/dev/null && echo ALL-PASSED'
```

Expected last line: `ALL-PASSED`. Record the count in Progress. If parallel copies collide
on the test database fixture, run the 200 iterations one after another while a second
terminal runs `nix develop -c cabal build all --enable-tests` as load, and say so.

Regenerating the schema snapshot (Milestone 5):

```bash
KEIRO_REGENERATE_EXPECTED_SCHEMA=1 nix develop -c cabal test keiro-migrations:keiro-migrations-test --test-options='--match "checked-in snapshot"'
git diff keiro-migrations/expected-schema/native/keiro-v18.txt
```

Manual check of the host policy (Milestone 1), against a migrated development database:

```bash
nix develop -c cabal run keiro-ops-http -- --enable-mutations &
echo $! > /tmp/keiro-ops-http.pid
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:9092/health
curl -s -w '\n%{http_code}\n' -H 'Host: evil.example:9092' http://127.0.0.1:9092/wf/list
curl -s -w '\n%{http_code}\n' -X POST -H 'Host: evil.example:9092' -H 'Origin: http://evil.example:9092' -H 'Content-Type: application/json' -d '{"confirm":"execute"}' http://127.0.0.1:9092/outbox/maintenance-pass
kill "$(cat /tmp/keiro-ops-http.pid)"
```

```text
200
{"error":{"code":"host_not_allowed","message":"request host is not served here"}}
421
{"error":{"code":"host_not_allowed","message":"request host is not served here"}}
421
```

Performance evidence (Milestones 3 and 4; the acceptance rules are in Validation,
"Performance"). Run on a quiet machine with no build, test or other benchmark alongside.
Create the evidence directory `keiro/bench/results/outbox-finalize-fence-v1/` and save
every output named below into it with a `README.md` that records the machine, the
PostgreSQL version, the two commits compared and the verdict for each row of the table in
Validation.

First, before starting Milestone 4, record the guard at the commit this plan starts from,
and after Milestone 4 record it again. `KEIRO_BENCH_OUTPUT_DIRECTORY` is where
`scripts/bench_guard.py` writes `result.json`, which holds for each case the candidate
over reference `ratio` and its `lower` and `upper` bounds:

```bash
KEIRO_BENCH_OUTPUT_DIRECTORY="$PWD/keiro/bench/results/outbox-finalize-fence-v1/guard-before" \
  nix develop -c scripts/bench-regression.sh outbox
# ... implement Milestone 4 ...
KEIRO_BENCH_OUTPUT_DIRECTORY="$PWD/keiro/bench/results/outbox-finalize-fence-v1/guard-after" \
  nix develop -c scripts/bench-regression.sh outbox
```

Second, the plan shapes on a large retained table. Create and migrate a scratch database,
seed 200,000 outbox rows for one source (190,000 `sent`, then 10,000 `pending`, so the
terminal rows have the lowest sequences) and 200,000 inbox rows, and analyze. Save this as
`keiro/bench/results/outbox-finalize-fence-v1/seed.sql`:

```sql
INSERT INTO keiro.keiro_outbox
  (outbox_id, message_id, source, destination, event_type, schema_version, content_type,
   payload_bytes, occurred_at, status, attempt_count, published_at)
SELECT gen_random_uuid(), 'perf-' || i, 'perf.source', 'perf.events.v1', 'PerfEvent', 1,
       'application/json', decode(repeat('41', 256), 'hex'), now(),
       CASE WHEN i <= 190000 THEN 'sent' ELSE 'pending' END,
       CASE WHEN i <= 190000 THEN 1 ELSE 0 END,
       CASE WHEN i <= 190000 THEN now() END
FROM generate_series(1, 200000) AS i;
INSERT INTO keiro.keiro_inbox (source, dedupe_key, content_type, payload_bytes, status, completed_at)
SELECT 'perf.source', 'key-' || lpad(i::text, 7, '0'), 'application/json',
       decode(repeat('41', 256), 'hex'),
       CASE WHEN i % 2000 = 0 THEN 'failed' ELSE 'completed' END,
       CASE WHEN i % 2000 = 0 THEN NULL ELSE now() END
FROM generate_series(1, 200000) AS i;
ANALYZE keiro.keiro_outbox;
ANALYZE keiro.keiro_inbox;
```

and run:

```bash
nix develop -c bash -c '
  just postgres-start &&
  createdb -h "$PWD/db" keiro_perf_362 &&
  cabal run keiro-migrate -- up --database-url "host=$PWD/db dbname=keiro_perf_362 user=$(whoami)" &&
  psql -h "$PWD/db" -d keiro_perf_362 -v ON_ERROR_STOP=1 -f keiro/bench/results/outbox-finalize-fence-v1/seed.sql'
```

If an `INSERT` is refused by a constraint this plan did not anticipate, satisfy the
constraint in the seed and note the change in the `README.md`; the row counts and the
status split are what matter. Then, in `psql` against that database, capture the plans.
For the finalize statements claim 32 rows first, and wrap each `EXPLAIN` of an `UPDATE` in
a transaction that is rolled back, because `ANALYZE` executes it:

```sql
SET plan_cache_mode = force_generic_plan;

UPDATE keiro.keiro_outbox SET status = 'publishing', attempt_count = attempt_count + 1
WHERE outbox_id IN (SELECT outbox_id FROM keiro.keiro_outbox
                    WHERE status = 'pending' ORDER BY enqueue_seq LIMIT 32);

-- old batch statement
PREPARE old_batch(uuid[], timestamptz) AS
  UPDATE keiro.keiro_outbox
  SET status = 'sent', published_at = $2, last_error = NULL, updated_at = $2
  WHERE outbox_id = ANY($1) AND status = 'publishing';
-- new batch statement: paste the text of markSentBatchStmt as implemented
PREPARE new_batch(uuid[], bigint[], timestamptz) AS
  UPDATE keiro.keiro_outbox AS o
  SET status = 'sent', published_at = $3, last_error = NULL, updated_at = $3
  FROM unnest($1::uuid[], $2::bigint[]) AS claim(outbox_id, attempt_count)
  WHERE o.outbox_id = claim.outbox_id
    AND o.attempt_count = claim.attempt_count
    AND o.status = 'publishing';

SELECT array_agg(outbox_id) AS ids, array_agg(attempt_count) AS attempts
FROM keiro.keiro_outbox WHERE status = 'publishing' \gset

BEGIN; EXPLAIN (ANALYZE, BUFFERS) EXECUTE old_batch(:'ids', now()); ROLLBACK;
BEGIN; EXPLAIN (ANALYZE, BUFFERS) EXECUTE new_batch(:'ids', :'attempts', now()); ROLLBACK;
```

Do the same for one single-row statement, old text against new text (`markSentStmt` is
enough; the others differ only in the `SET` list). For the listings, `EXPLAIN (ANALYZE,
BUFFERS)` the old statement text (`listOutboxStmt`, `listBySourceStmt`) and the new page
statement for these cases with `LIMIT 100`: outbox with status `pending`, with status
`sent`, and with no status; inbox with no status, with status `completed`, and with status
`failed`; and one outbox and one inbox case with `after` set to a value in the middle of
the source. Save each plan. Drop the scratch database afterwards with
`dropdb -h "$PWD/db" keiro_perf_362`.

Third, the paired HTTP medians (Milestones 1 and 2). Build `keiro-ops-http` at the commit
this plan starts from and at the candidate, and for each start it against the migrated
development database as in the manual check above, saving its process id. Against each
running server, time 2,000 sequential `GET /wf/list` requests on one kept-alive
connection and print the median:

```bash
python3 - <<'PY'
import http.client, statistics, time
c = http.client.HTTPConnection("127.0.0.1", 9092, timeout=10)
samples = []
for _ in range(2200):
    started = time.perf_counter()
    c.request("GET", "/wf/list")
    r = c.getresponse(); r.read()
    assert r.status == 200, r.status
    samples.append(time.perf_counter() - started)
print("median_us", round(statistics.median(samples[200:]) * 1e6, 1))
PY
```

Run it in the order base, candidate, candidate, base, and save the four medians.

Final gate, before marking the plan complete:

```bash
nix develop -c just verify
```

The `outbox` guard's "after" run above is the guard run for this plan; run it again only
if a commit after it changed `keiro/src/Keiro/Outbox/` or `keiro/src/Keiro/Outbox.hs`.


## Validation and Acceptance

Required acceptance is the behaviour in each milestone's tests plus the following.

F22: the manual transcript above; the three automated refusals (GET, POST, `/ws`); and a
request with `Host: localhost:<port>` and `Origin: http://localhost:<port>` still executes
a confirmed mutation. F24: no response body in the new tests contains the injected secret
text, and the server's standard error does. F25: `/health` is 200 with all permits held.
F36: 200 passes under load. F23: the 5,000-row case reads fewer than 100 rows. F27: the
stale-publisher cases fail before and pass after. F26: the four texts name enqueueing
transactions; the lock-timeout and dropped-identity cases pass. Release proof:
`scripts/release_consumer.py` requests `/keiro/ready` and still compares the whole body.

Guarantees this plan must not weaken, and the evidence for each:

Language-version capability gating, solver exactness, use-scoped fold identity and
generated bytes: no file under `keiro-dsl` changes. `nix develop -c just
conformance-corpus-policy` and `nix develop -c just generated-name-policy` (both part of
`just verify`) must pass unchanged, and `git diff --stat` must show nothing under
`keiro-dsl/`.

Replay and identity vectors, and snapshot admission: no event, journal, snapshot or
identity code changes; `keiro:keiro-test` passing in full is the evidence.

Outbox wire bytes and order: the claim statement, `enqueue_seq` assignment, payload
columns and the publisher callback are unchanged. The existing ordering tests in
`keiro:keiro-test` and the `0034` numbering test must pass without edits. Milestone 5's
`set_config` line changes what happens while waiting for the lock, not what the migration
writes.

At-least-once delivery: the fence only removes transitions; a refused finalization leaves
the row for the live holder or the maintenance pass, exactly as a refused finalization
does today.

Mutation safety over HTTP: origin is still checked before the body is read, confirmation
still requires the exact JSON body, and schema drift still refuses. The existing "HTTP
boundary" cases keep their assertions, apart from `/health` becoming `/ready` where they
observe admission or drift.

CLI and JSON shape: `outbox list` and `inbox list` keep headers and JSON keys; the "CLI
agreement" case in `keiro-ops-http/test/Main.hs` must pass. Changed on purpose and listed
as breaking: inbox row order, `/health`'s body, and the status code and body of
database-failure responses.

Performance. The requirement is no regression on any path this plan changes. No command,
step, event, enqueue or claim path changes: the claim statement, the enqueue statements,
every index and every column are as they were, and no migration adds work to a writer.
The changed paths, how often each runs, what measures it, and what must be shown:

Outbox finalization on success (`markSentBatchStmt`, once per published batch; Milestone
4). Change: a second array parameter and a join against `unnest` in place of `= ANY`.
Measured by the `outbox` guard (`hot-key`, `hot-key-nolatency`, `multi-key`) and exercised
by the `tracing` publish cells, but only on a table of at most 2,000 rows inside an action
that also truncates and seeds, against a 1.25 ceiling. Required: (a) `GUARD(outbox)=0`
after Milestone 4; (b) for each of the three cases the "after" `ratio` in `result.json`
is at most the "before" `ratio` times 1.05, or the two runs' `lower` to `upper` intervals
overlap; if neither holds, repeat both runs once and require it of the repeat; (c) on the
200,000-row table under `plan_cache_mode = force_generic_plan`, the new statement's plan
probes `keiro_outbox_pkey` (an index scan inside a nested loop), contains no sequential
scan of `keiro_outbox`, and reports shared buffers read plus hit of at most 1.1 times the
old statement's.

Outbox finalization on failure, rejection and skip (`markFailedStmt`, `markRejectedStmt`,
`markSkippedStmt`, and `markSentStmt` for direct callers; once per row on those
outcomes). Change: one more equality on a row found by primary key; the failed path loses
its `readAttemptCountStmt` round trip. No guard runs these. Required: the single-row
old and new plans on the 200,000-row table are both an index scan on `keiro_outbox_pkey`
with equal buffer counts, and `grep -n readAttemptCountStmt keiro/src` prints nothing.

`outbox list` and `inbox list` (once per operator invocation or HTTP request; Milestone
3). Change: one bounded page in SQL in place of loading the source. No guard measures
them. Required, from the plans on the 200,000-row table: outbox with status `pending`
uses `keiro_outbox_source_order_idx` and reads fewer than 1,000 buffers; inbox with no
status and with `completed` uses `keiro_inbox_pkey` and reads fewer than 1,000 buffers;
every new case, including outbox `sent`, outbox with no status and inbox `failed`, reads
no more buffers than the old statement for the same source and returns at most `limit`
rows (the old statements return and decode all 200,000). A case that reads more buffers
than its old statement is a regression: stop and record it. Inbox row order changes on
purpose, which is a behaviour change and not a cost.

Every HTTP request (the host guard, Milestone 1; up to three guards on a composed mount).
Change: one parse of a short header per guard, pure, no permit, no SQL. `GET /health`
(per probe; Milestone 2) drops from a permit plus a schema-verification query to neither.
`GET /ready` costs what `/health` cost. Mutations read at most 1 KiB of body before
admission instead of after it. Schema verification itself gains one `CASE` on
`pg_attribute.attidentity` in a query that already scans that catalog (Milestone 5); it
runs once per inspected request, as today. No guard in `scripts/bench-regression.sh`
measures the HTTP surface, the `inspection-interference` benchmark is manual and requests
none of the changed routes, and
`docs/adr/0040-inspection-surfaces-are-a-bounded-exception-to-the-no-ui-stance.md` sets
no percentage target for inspection latency; its requirement is that inspection adds no
cost to writers, which holds because this plan adds no index, column or writer statement.
Required: the counting-seam cases show that a refused host and `/health` run no
verification; and of the four `GET /wf/list` medians, the mean of the two candidate
medians is at most the mean of the two base medians times 1.05, or the candidate medians
fall inside the spread of the base medians.

One accepted cost, stated so it is not mistaken for a regression later: because the
confirmation body is read before admission, the number of mutation requests that can be
reading a body at once is no longer capped at the permit count. Each is bounded by 1 KiB
and `readDeadlineSeconds`, holds no database connection, and is reached only after the
host, origin and `mutations_disabled` checks. A failure storm also writes one line of at
most 4,096 characters to standard error per failed request.

Migration `0034` (one-off). The `set_config` line adds no work. The time the table lock
is held is unchanged; only the wait for it is bounded.

Record each "Required" result, with the numbers, in Surprises & Discoveries and in
`keiro/bench/results/outbox-finalize-fence-v1/README.md`. The plan is not complete while
any row lacks its evidence. A passing release gate alone is not that evidence.

Not required, proposals only: a structured logging hook for `keiro-ops-http`; an
"any host" switch; an index for terminal-status listings; pinning the listening port in
the default host list.


## Idempotence and Recovery

Every code step can be repeated; tests create their own databases. Regenerating the
snapshot is deterministic and can be re-run. If the regenerated snapshot differs in more
than the one `enqueue_seq` line, stop: something else in the migrations changed, and that
belongs to its own change.

Editing `0034.sql` is safe only while no release contains it. Check with `git tag
--contains 16d07a31`; if a tag is printed, do not edit the file: leave the SQL as it is,
keep the documentation part of Milestone 5, and record the reversal in the Decision Log.
A development database that already applied the old `0034` will report a checksum
mismatch from the runner after the edit; recreate that database.

If `0034` fails with `55P03` in a real upgrade it has changed nothing (the transaction
rolled back) and can be run again once the blocking transaction is gone.

Milestone 4 changes exported signatures in `Keiro.Outbox.Schema`. If a caller outside this
repository cannot move at once, there is deliberately no compatibility shim; the fix is
`outboxClaim row` at each call.

Stop the manual server with the saved process id as shown, never by process name.


## Interfaces and Dependencies

No new library dependency. No prerequisite from another child plan.

New or changed interfaces at the end of the plan:

In `Keiro.Ops.Http.Config`: `OpsHttpConfig` gains `allowedHosts :: ![Text]`;
`defaultAllowedHosts :: [Text]`. In `Keiro.Ops.Http.Cors`: `hostAllowed :: [Text] -> Bool
-> RequestHeaders -> Bool`, `hostGuard :: [Text] -> Middleware`, and `originAllowed ::
[Text] -> [Text] -> Bool -> RequestHeaders -> Bool` (hosts first). In
`Keiro.Ops.Http.Compose`: `ComposeConfig { allowedOrigins :: [Text], allowedHosts ::
[Text] }`. In `Keiro.Ops.Http.Host`: the `--allow-host` flag. Routes: `GET /health`
(liveness), `GET /ready` (readiness). Error codes: `host_not_allowed` (421),
`store_error` (500), `confirmation_timeout` (408).

In `Keiro.Ops.Render`: `OpsOutcome` gains `InternalFailure !Text`. In `Keiro.Ops.Outbox`
and `Keiro.Ops.Inbox`: `ListOptions` gains `after`.

In `Keiro.Outbox.Schema` (re-exported by `Keiro.Outbox`): `OutboxPage`, `listOutboxPage`,
`OutboxClaim`, `outboxClaim`, and the six finalize functions taking `OutboxClaim`. In
`Keiro.Inbox.Schema`: `InboxPage`, `listInboxPage`.

Changelog entries, each under the Unreleased section and one of the four headings
Breaking Changes, New Features, Bug Fixes, Other Changes. Root `CHANGELOG.md`: all of the
below in summary. `keiro-ops-http/CHANGELOG.md`: Breaking (`allowedHosts`, `ComposeConfig`
record, `originAllowed` signature, `/health` body and meaning, failure status codes), New
(`--allow-host`, `/ready`), Bug Fixes (F22, F24, F25). `keiro-ops/CHANGELOG.md`: Breaking
(`InternalFailure`, `ListOptions.after`, inbox list order), New (`--after`), Bug Fixes
(F23). `keiro/CHANGELOG.md`: Breaking (finalize functions take `OutboxClaim`), New (page
functions), Bug Fixes (BUG-5). `keiro-migrations/CHANGELOG.md`: Breaking (the corrected
`0034` text and timeout), Bug Fixes (identity in the schema fingerprint).

Documentation to update: `docs/guides/serve-keiro-ops-over-http.md` (flags, the Host
policy and its proxy and wildcard-bind guidance, `/health` and `/ready`, the error table,
the "Health shares admission" paragraph); `docs/guides/compose-runtime-inspection-surfaces.md`
(`ComposeConfig`, `/keiro/ready`); `docs/user/outbox.md` and `docs/user/inbox.md`
(`--after`, which filters are index-served, the claim fence); `docs/user/api-reference.md`
(the new and changed exports); `docs/user/migrations.md` (the `0034` lock);
`agents/skills/release/SKILL.md` (the consumer proof reads `/keiro/ready`). Scripts:
`scripts/release_consumer.py` and `scripts/tests/test_release_workflow.py` (the path),
`scripts/inspection-schema-cost-evidence.hs` (the `Host` header). ADRs: amend
`docs/adr/0053-the-http-operational-surface-is-a-transport-over-the-ops-command-tree.md`
(Host allow-list before the origin rule, liveness outside admission, confirmation read
before admission, fixed failure bodies, and the replaced sentence about `/health` sharing
admission), `docs/adr/0057-compose-allocated-inspection-applications-without-changing-their-routes.md`
(host policy at the outer layer) and
`docs/adr/0068-outbox-publication-follows-enqueue-sequence.md` (fence and lock), then run
`nix develop -c just adr-validate`.
