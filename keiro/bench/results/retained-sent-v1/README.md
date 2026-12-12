# Retained-sent outbox baseline

Recorded on 2026-12-12 (01:16 UTC) on an Apple M5 Ultra running Darwin 27.2.0, with
GHC 9.12.4, Cabal's `-O1` profile, and PostgreSQL 18.6 in the Nix shell. Source
revision `5b17e7b8b85cea623f58b10eb8547c0bf68e7672` (also in `source-revision.txt`), the
commit that added the workload and the reference that `scripts/bench_guard.py` pins for
this family. Each case acquired a fresh database cloned from the migrated template. The
benchmark fixture used `fsync=on`, `synchronous_commit=on`, `full_page_writes=on`,
`wal_level=replica`, and the default autovacuum policy. The one-minute load average was
2.3–3.5 during the recording (`load.txt`); other sessions were idle.

Five serial benchmark processes used the guard's options and each wrote a separate CSV.
The recording ran under the release workspace lock.

```text
-p retained-sent -j1 --time-mode wall --hide-progress --stdev 5 --timeout 10s --csv <sample> +RTS -N2 -RTS
```

`baseline-retained-sent.csv` holds the median of the five means and the median of the
five reported two-standard-deviation spreads, each taken separately in picoseconds.

| Sample | hot-key mean ± 2σ | multi-key mean ± 2σ | Invocations (hot/multi) |
| --- | ---: | ---: | ---: |
| 1 | 63.6 ± 3.0 ms | 60.0 ± 3.7 ms | 130/66 |
| 2 | 63.7 ± 8.5 ms | 60.3 ± 5.6 ms | 130/66 |
| 3 | 60.8 ± 5.6 ms | 59.6 ± 3.1 ms | 34/66 |
| 4 | 63.9 ± 4.3 ms | 61.4 ± 6.0 ms | 66/66 |
| 5 | 63.9 ± 6.8 ms | 60.2 ± 4.0 ms | 130/66 |
| Baseline | 63.7 ± 5.6 ms | 60.2 ± 4.0 ms | |

## Workload

The other outbox cases truncate the table before every invocation, so each claim they
time runs against an empty table. Here each case gets a private fixture holding 200,000
rows already marked `sent` with `published_at` set, spread over the message keys
`aggregate-0` to `aggregate-199`, followed by `VACUUM (ANALYZE)`. The hot-key case
publishes every event under `aggregate-0`; multi-key spreads them over the same 200 keys,
so both share key history with the retained rows. One invocation enqueues 500 events with
fresh identifiers in one transaction, drains them with the zero-latency broker model
through `publishClaimedOutbox` (32 rows per claim), and runs `VACUUM keiro.keiro_outbox`.
Nothing is deleted, so each invocation adds 500 `sent` rows.

## Bounds

Population. One process's fixture setup (clone, insert, `VACUUM (ANALYZE)`) took 2.4–3.4 s
in every run, well under the 30 s that four confirmation processes inside
`CONFIRM_SECONDS` (240) allow. The full 200,000 rows were kept.

Growth. tasty-bench doubles its batch while `1.2 × (elapsed + 3 × last batch)` stays
under the 10 s timeout (`measureUntil` in tasty-bench's `Test.Tasty.Bench`). The largest
count observed in any run, with or without the VACUUM, was 130 invocations, warm-up
included (3 + 127). The bound is 300 invocations, 150,000 added
rows, more than twice that. Another doubling would need invocations under about 26 ms,
and exceeding the bound under about 13 ms. After measuring, each case fails unless the
backlog is zero and the row count equals the population plus 500 per invocation.

## Why each invocation runs VACUUM

The first version had no VACUUM. Each published row is updated twice, and the claim
indexes kept every dead entry from earlier invocations. In one probe the drain part of an
invocation rose from 32 ms to 44 ms over 34 invocations while the enqueue part stayed at
20–25 ms. tasty-bench estimates its spread from successive doubled batches, so it read
that drift as noise: two-standard-deviation spreads of 25–40% of the mean, and means that
depended on how many doublings a process made (57 ms at 34 invocations, 75 ms at 130).

At those spreads the deliberate slowdown below compared as inconclusive in every pair,
ratio 1.31–1.47. Disabling autovacuum on the fixture table, 2,000 events per invocation,
and deleting each invocation's published rows each left spreads of 11–47%. The owner
chose a VACUUM inside each timed invocation. The measured cost now includes one
visibility-map-guided vacuum and the index cleanup of the outbox's indexes.

## Acceptance

Both runs used `nix develop -c just bench-regression retained-sent` at registration
commit `1e7fcfba`, on 2026-12-12 with load average 1.7–2.2. Each built the pinned
reference and measured it in the same environment. The only uncommitted change was a plan
document, so the result reports `candidate_clean: false`.

| Run | Evidence | hot-key ratio | multi-key ratio | Result |
| --- | --- | ---: | ---: | --- |
| Recording revision | `acceptance-recording-revision/` | 1.019 | 0.978 | `GUARD(retained-sent)=0` |
| `pg_sleep(0.002)` per claimed batch | `acceptance-slowdown/` | 1.787 (confirmations 1.558 inconclusive, 1.658 regression) | 1.696 (confirmations 1.694, 1.724, both regression) | `GUARD(retained-sent)=1` |

At the recording revision the candidate's ratios to this baseline were 1.006 and 0.976.
The slowdown (`acceptance-slowdown/slowdown.patch`) was applied to
`keiro/src/Keiro/Outbox/Schema.hs` only for that run and reverted afterwards.

## Comparison with keiro-0.27.0.0

The pinned reference cannot show how 0.28's outbox (claim order by `enqueue_seq`) compares
with 0.27 against retained rows, so one attributed comparison was run as evidence, not as
a gate. `comparison-keiro-0.27.0.0/workload.patch`, the workload diff of `5b17e7b8`
including the `hasql-pool` bench dependency, applies cleanly to tag `keiro-0.27.0.0`. It
was committed on a detached scratch worktree as `da7a1e0304e53f9358f7c8aa1725fa835aa4f110`;
that commit exists only in the recording clone's object store. Command:

```bash
KEIRO_BENCH_OUTPUT_DIRECTORY=$PWD/keiro/bench/results/retained-sent-v1/comparison-keiro-0.27.0.0 \
  nix develop -c python3 scripts/bench_guard.py retained-sent \
  --reference-source da7a1e0304e53f9358f7c8aa1725fa835aa4f110
```

| Case | 0.28 candidate / 0.27 | Interval (lower, upper) |
| --- | ---: | --- |
| hot-key | 0.779 | 0.615, 0.965 |
| multi-key | 0.992 | 0.891, 1.105 |

Against 200,000 retained rows, 0.28 claims a single hot key about 22% faster than 0.27, and
is unchanged across 200 keys.
