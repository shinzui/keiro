# Plan 362 performance evidence: outbox finalize fence, paged listings, HTTP

This directory holds the evidence for the "Performance" section of Validation in
[plan 362](../../../../docs/plans/362-close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock.md).
That section's requirement is no regression on any path the plan changes.

- Machine: Apple M5 Ultra, macOS (Darwin 27.2.0).
- Database: PostgreSQL 18.6 on the project cluster (`db/`, Unix socket).
- Toolchain: GHC 9.12.4, from the Nix development shell.
- Base: `ab5b649c`, the commit the plan started from.
- Candidates:
  - `aea3e506` (Milestone 4) for the guard.
  - `664ec6b7` (Milestones 1 to 5) for the HTTP medians.

## Outbox finalization on success (`markSentBatchStmt`)

(a) The `outbox` guard passed after Milestone 4: `GUARD(outbox)=0`.

(b) The "after" ratio may be at most the "before" ratio × 1.05. All three cases hold:

| Case | Before (`guard-before/`, `ab5b649c`) | After (`guard-after/`, `aea3e506`) | Limit |
|---|---|---|---|
| hot-key | 0.821 [0.701, 0.958] | 0.822 [0.711, 0.950] | 0.862 |
| hot-key-nolatency | 0.671 [0.554, 0.813] | 0.638 [0.566, 0.716] | 0.704 |
| multi-key | 1.000 [0.870, 1.143] | 0.970 [0.810, 1.162] | 1.050 |

Both runs recorded `candidate_clean: true`. The first "after" run was taken while
documentation edits were uncommitted, so it recorded `candidate_clean: false`. Its
ratios were 0.821, 0.664 and 0.983. It was discarded and rerun on a clean tree; the
rerun is in `guard-after/`. Load averages were 1.6–1.9 before and 1.9–2.9 after.

(c) The plan shapes on a 200,000-row table under `plan_cache_mode =
force_generic_plan` are in `plans.txt` (from `seed.sql` and `plans.sql`).

- Seeded statistics: ANALYZE saw no `publishing` rows. Old and new statements alike
  start from `keiro_outbox_pending_idx` (`status = 'publishing'`), not
  `keiro_outbox_pkey`. The old one filters with `= ANY`; the new one hash-joins the 32
  claims. Shared buffers: old 553, new 548 (0.99). Neither plan scans the table
  sequentially.
- `publishing` not selective: in `plans-many-publishing.sql` and `.txt`, all 10,000
  pending rows are claimed, the table is re-analyzed, and 32 claims are finalized. The
  new statement is a nested loop that probes `keiro_outbox_pkey` once per claim
  (`loops=32`); the old one is a pkey index scan with `= ANY`. Shared buffers: old 703,
  new 652 (0.93).

Verdict: met. In both configurations the new plan reads no more buffers than the old,
there is no sequential scan, and the plan the requirement names (a pkey probe inside a
nested loop) is chosen whenever the status index is not the cheaper start.

## Outbox finalization on failure, rejection and skip (single-row statements)

`markSentStmt`, old text against new. In both plan files the two use the same index
with equal buffers: 22 and 22 (status index, seeded statistics), and 21 and 21 (pkey,
many publishing rows). `grep -n readAttemptCountStmt keiro/src` prints nothing, so the
failed path sends one statement fewer. Verdict: met.

## `outbox list` and `inbox list` (`plans.txt`, `LIMIT 100`)

| Case | Access path | Shared buffers | Old statement |
|---|---|---|---|
| outbox, status `pending` | index scan, `keiro_outbox_claim_order_idx` | 71 | 11,489 + 10,724 temp pages read |
| outbox, status `sent` | parallel seq scan, top-N heapsort | 11,489 | (as above) |
| outbox, no status | parallel seq scan, top-N heapsort | 11,489 | (as above) |
| outbox, no status, after the middle | parallel seq scan, top-N heapsort | 11,489 | (as above) |
| inbox, no status | index scan, `keiro_inbox_pkey` | 8 | 9,616 + 8,863 temp pages read |
| inbox, status `completed` | index scan, `keiro_inbox_pkey` | 8 | (as above) |
| inbox, status `failed` | `keiro_inbox_backlog_idx`, quicksort | 101 | (as above) |
| inbox, no status, after the middle | index scan, `keiro_inbox_pkey` | 10 | (as above) |

The old statements return and decode all 200,000 rows and sort them on disk: about
29 MB of temp per worker for the outbox and 24 MB for the inbox. Every new case
returns at most 100 rows. No new case reads more shared buffers than the old
statement, and the terminal-status and no-status outbox cases read exactly as many.
That is the accepted cost recorded in the plan's Decision Log.

The plan expected `--status pending` to use `keiro_outbox_source_order_idx`.
PostgreSQL 18.6 picks `keiro_outbox_claim_order_idx` instead, a partial index over
`pending` and `failed` that is also in sequence order. It reads 71 buffers, under the
1,000 the plan allows. Verdict: met, with that index difference noted.

## HTTP surface (Milestones 1 and 2)

The counting-seam cases in `keiro-ops-http/test/Main.hs` show:

- a refused host runs no verification ("refuses a foreign Host with 421 before
  routing, CORS or schema verification");
- `/health` runs no verification ("answers liveness without a permit or verification
  while every slot is held").

The paired medians of 2,000 `GET /wf/list` requests (`http-median.py`) are recorded
below, in the order base, candidate, candidate, base.

| Order | Build | Median (µs) |
|---|---|---|
| 1 | base `ab5b649c` | 2,210.1 |
| 2 | candidate `664ec6b7` | 2,229.4 |
| 3 | candidate `664ec6b7` | 2,231.7 |
| 4 | base `ab5b649c` | 2,213.7 |

The raw values are in `http-medians.txt`. The candidate mean is 2,230.6 µs and the
base mean 2,211.9 µs, a ratio of 1.008 against the limit of 1.05. Verdict: met.

The candidate is about 19 µs slower per request, and the difference is consistent
across both pairs. The likely cause, not isolated here, is the extra `CASE` on
`attidentity` in schema verification (Milestone 5), which runs once per inspected
request. The plan's Performance section names that change.

Both servers ran against a database migrated by the candidate's `0034`. The base
server answered 200 to all 2,200 requests of each of its runs.

Each server was started with `--database-url` and `--port 19092`. Port 9092 was held
by another session's container.

## Migration `0034`

The `set_config` statement adds no work, and the lock is held for as long as before.
`keiro-migrations` tests the bounded wait: "0034 gives up after its lock timeout, adds
nothing, and succeeds once the lock is released".
