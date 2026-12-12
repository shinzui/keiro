# Initiative paired comparison: 7d410f36 against the 0.28.0.0 candidate

Plan 364 M8 (`docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md`). It compares the candidate with the commit MasterPlan 49 started from. Ceiling 1.10, computed by `run.sh` and the verdict script in plan 364's Concrete Steps.

## Setup

- Machine: Apple M5 Ultra, 36 cores, 256 GiB, macOS 27.2.1 (arm64).
- GHC 9.12.4, Cabal 3.16.1.0, the repository's Nix development shell.
- PostgreSQL 18.6, local cluster: `fsync=on`, `synchronous_commit=on`, `full_page_writes=on`, `wal_level=replica`, `shared_buffers=163848kB`.
- Base: `7d410f36a3a80545dfe09d01e16b4555ba3645ad`, `keiro-bench` sha256 `f0f733fc931a8a86915fd483463258202de2c69ac16811d398f96cda39e77a7e`, built from `git archive` in `dist-newstyle/initiative-base`.
- Candidate: `a22e5ce699e48b590b49efc938447abd74482d94`, `keiro-bench` sha256 `c367f42814fac95e076032444a30ffc3527fe54e80a68fb1d919f1e329b20ab9`. This is the same binary the release gate measured (manifest `20261212T163446Z-dd64a1f0`).
- Order per group: candidate, base, base, candidate. Options: `-j1 --time-mode wall --stdev 5 --timeout 10s +RTS -N2`, plus `KEIRO_READ_MODEL_P95=1` for `projection`.
- Load average (1 min) when each run ended, both attempts: 1.44 to 6.03. One run reached 6.03, `durable-tracing` pair 2 of attempt 1; `runs.txt` has every value. A VM this work did not start used about a third of one core throughout.
- Like for like: since `7d410f36`, `git diff --stat 7d410f36 HEAD -- keiro/bench keiro-test-support/src` shows only the added `retained-sent` cases. No existing timed action or fixture changed. `retained-sent` has no base and is covered by the release gate.

## Attempts

Attempt 1 ran all seven groups: 97 passed, 0 regressions, 8 inconclusive (`command.domain.rejected`, `durable-tracing.resume-snapshot-1000`, `inbox.downstream.delegated-direct-single.all-duplicate.metrics-off`, `inbox.downstream.delegated-history-duplicate.events-1000`, `inbox.downstream.delegated-single.all-duplicate.metrics-off`, `projection.async.versioned.mixed-delivery`, `read-model-reads.status.list-1000-synthetic-groups`, `workflow.patch.steps-4`). Each of the eight had one pair above 1.10 (at most 1.18) and the other at or below 1.026; every lower bound was at most 1.05. As plan 364 allows, the six groups holding them were measured once more. Attempt 1's files are in `attempt-1/`. `outbox` keeps its attempt-1 files.

Final: 105 cases. 104 passed, 0 regressions, 1 inconclusive. No case is above 1.05 in both pairs.

## Owner acceptance

`projection.inline.legacy.three-groups` is inconclusive after the second attempt.

- Attempt 1: ratios 1.012 and 1.000 (passed).
- Attempt 2: ratios 0.988 and 1.107, lower bounds 0.835 and 0.974. The 1.107 comes from one candidate run at 350.3 µs; the other three runs of that attempt measured 316.1 to 319.9 µs.
- The release gate's `projection` guard measured it at 0.954 (passed).

The owner accepted it on 2026-12-12, answering the question put to them: "Accept as noise". Recorded with both attempts' ratios above. The tag may proceed.

## Path coverage

Copied from plan 364's Outcomes.

| Path changed | Owning plan | Harness that times it | Result |
|---|---|---|---|
| Outbox claim, publish, sent finalize (`markOutboxSentBatchTx`) | 362 M4 | `outbox` guard (3 cases, empty table); `retained-sent` guard (2 cases, 200,000 sent rows); paired comparison `outbox` | `GUARD(outbox)=0` and `GUARD(retained-sent)=0` in manifest `20261212T163446Z-dd64a1f0`; paired `outbox` ratios 0.959 to 1.033, all passed. |
| Outbox rejected, failed and skipped finalize statements | 362 M4 | none: the bench publisher always succeeds | not measured by any harness; substitute: plan 362's `EXPLAIN (ANALYZE, BUFFERS)` plans on 200,000 rows (`keiro/bench/results/outbox-finalize-fence-v1/plans.txt`, `plans-many-publishing.txt`). The single-row statements have the same plan and buffers before and after the fence. |
| `outbox list` and `inbox list` paging SQL | 362 M3 | none | not measured by any harness; substitute: plan 362's plans on 200,000 rows (`outbox-finalize-fence-v1/README.md`). The pending page uses `claim_order_idx` and reads 71 buffers. The sent and no-status pages read 11,489 buffers, the same as the old full load, with no disk sort. Inbox pages read 8 to 101 buffers. |
| HTTP `Host` check on every request; `/health` and `/ready` | 362 M1, M2 | none in a gate; `inspection-interference` is manual and unrun | not measured by any harness; substitute: plan 362's paired `GET /wf/list` medians, base, candidate, candidate, base: 2210.1, 2229.4, 2231.7 and 2213.7 µs, ratio of means 1.008 (`outbox-finalize-fence-v1/http-medians.txt`). |
| Workflow step, await, patch, replay | 361 (states it changes none) | `workflow` guard (4 cases); paired comparison `workflow` | `GUARD(workflow)=0`. Paired `workflow` ratios 0.986 to 1.038, all passed in attempt 2. In attempt 1, `workflow.patch.steps-4` was inconclusive (0.987, 1.116). |
| Workflow start: refusing a stream another identity holds | 365 | `workflow` guard; paired comparison `workflow` | As the row above. Plan 365's own paired medians: 1.016 (fresh), 1.003 (suspend), 1.018 (patch), against 1.05. |
| Timer worker claim and fire | 361 M2 | paired comparison `durable-tracing` (`timer-100`); no guard | Paired `timer-100` and `timer-100/tracer` ratios 0.977 to 1.087, all passed. |
| Workflow resume from snapshot | 361 M1 | paired comparison `durable-tracing` (`resume-snapshot-1`, `-1000`); no guard | Paired ratios 0.978 to 1.039, all passed in attempt 2. In attempt 1, `resume-snapshot-1000` was inconclusive (1.151, 1.026). |
| Resume worker candidate scan, collection, identity classifier | 361 M1; 365 | none | not measured by any harness; substitute: plan 361's added-statement inventory. Statements are added only on the park, fire-error and operator-cancel paths, and the classifier is a pure function over rows already read. Plan 365 measured collection eligibility on a backlog where most rows are eligible: 292 against 102 ms, with equal buffers, because the parallel plan is lost. The owner accepted that cost. |
| `keiro-dsl` parse, check, scaffold (build time, not run time) | 357, 358 | `keiro-dsl-parser-bench`, restored by plan 358 M0 (manual, not in a gate); `check` timed on the built binary by plan 357 | Parse: plan 358's paired medians 0.995 to 1.038 against 1.10, scaling 1.96 to 2.01 against 2.5. Check: plan 357's medians 0.989 to 1.050 against 1.25. Scaffold: not measured by any harness. Plan 357 left `Scaffold.hs` unedited; plan 358 records a small consistent `domain-outcomes` cost in `keiro-dsl/bench/results/plan-358/README.md`. EP-3 and EP-4 time the corpus. |
| Inbox, command, projection, read-model paths | none expected | their guards; paired comparison | All four guards 0 (read-model after the attribution of `20261212T151748Z-3ce336a0`). Paired ratios: inbox 0.866 to 1.057, command 0.896 to 1.076, read-model 0.833 to 1.026 (all passed); projection 0.959 to 1.107, with one case inconclusive after two attempts, `projection.inline.legacy.three-groups`, which the owner accepted as noise on 2026-12-12. |

## Per-case results

Means in µs. Columns follow the run order: pair 1 candidate, pair 1 base, pair 2 base, pair 2 candidate. Ratios are candidate over base for each pair.

| Group | Case | Attempt | C1 | B1 | B2 | C2 | Ratio 1 | Ratio 2 | Verdict |
|---|---|---|---:|---:|---:|---:|---:|---:|---|
| outbox | `outbox.hot-key` | 1 | 369644.4 | 372236.1 | 371603.2 | 370385.0 | 0.993 | 0.997 | passed |
| outbox | `outbox.hot-key-nolatency` | 1 | 185988.4 | 193161.5 | 190141.9 | 182332.0 | 0.963 | 0.959 | passed |
| outbox | `outbox.multi-key` | 1 | 354279.0 | 349894.0 | 340189.3 | 351332.2 | 1.013 | 1.033 | passed |
| workflow | `workflow.fresh.steps-16` | 2 | 6274.1 | 6092.8 | 6288.7 | 6202.5 | 1.030 | 0.986 | passed |
| workflow | `workflow.patch.steps-4` | 2 | 3451.5 | 3450.5 | 3425.2 | 3556.4 | 1.000 | 1.038 | passed |
| workflow | `workflow.replay.steps-16` | 2 | 329.5 | 325.8 | 329.2 | 330.4 | 1.011 | 1.004 | passed |
| workflow | `workflow.suspend.await-1` | 2 | 1134.0 | 1104.6 | 1122.0 | 1124.1 | 1.027 | 1.002 | passed |
| durable-tracing | `durable-tracing.resume-snapshot-1` | 2 | 3605.1 | 3684.8 | 3621.0 | 3750.4 | 0.978 | 1.036 | passed |
| durable-tracing | `durable-tracing.resume-snapshot-1/tracer` | 2 | 4910.2 | 4726.1 | 4562.3 | 4531.9 | 1.039 | 0.993 | passed |
| durable-tracing | `durable-tracing.resume-snapshot-1000` | 2 | 7213.1 | 7200.4 | 7169.5 | 7377.3 | 1.002 | 1.029 | passed |
| durable-tracing | `durable-tracing.resume-snapshot-1000/tracer` | 2 | 8286.4 | 8463.0 | 8303.7 | 8189.2 | 0.979 | 0.986 | passed |
| durable-tracing | `durable-tracing.timer-100` | 2 | 16287.6 | 16443.3 | 15810.7 | 17179.2 | 0.991 | 1.087 | passed |
| durable-tracing | `durable-tracing.timer-100/tracer` | 2 | 16130.6 | 16181.4 | 16434.7 | 16051.7 | 0.997 | 0.977 | passed |
| inbox | `inbox.batch-100` | 2 | 58901.4 | 58239.5 | 57799.0 | 56971.5 | 1.011 | 0.986 | passed |
| inbox | `inbox.downstream.delegated-batch-100.all-duplicate.metrics-off` | 2 | 322.6 | 325.2 | 338.4 | 334.1 | 0.992 | 0.987 | passed |
| inbox | `inbox.downstream.delegated-batch-100.all-duplicate.metrics-on` | 2 | 1354.2 | 1391.0 | 1378.4 | 1386.1 | 0.974 | 1.006 | passed |
| inbox | `inbox.downstream.delegated-batch-100.fresh.metrics-off` | 2 | 404325.6 | 396785.4 | 458151.2 | 396688.8 | 1.019 | 0.866 | passed |
| inbox | `inbox.downstream.delegated-batch-100.fresh.metrics-on` | 2 | 404813.2 | 396068.6 | 403605.8 | 407829.6 | 1.022 | 1.010 | passed |
| inbox | `inbox.downstream.delegated-batch-100.repeated-key.metrics-off` | 2 | 545.4 | 560.2 | 560.5 | 572.3 | 0.973 | 1.021 | passed |
| inbox | `inbox.downstream.delegated-batch-100.repeated-key.metrics-on` | 2 | 1569.7 | 1566.4 | 1569.5 | 1575.6 | 1.002 | 1.004 | passed |
| inbox | `inbox.downstream.delegated-batch-1000.all-duplicate.metrics-off` | 2 | 87.8 | 88.9 | 88.9 | 89.4 | 0.988 | 1.005 | passed |
| inbox | `inbox.downstream.delegated-batch-1000.all-duplicate.metrics-on` | 2 | 1093.0 | 1098.7 | 1096.5 | 1094.7 | 0.995 | 0.998 | passed |
| inbox | `inbox.downstream.delegated-batch-1000.fresh.metrics-off` | 2 | 403395.0 | 412668.1 | 414653.9 | 405564.4 | 0.978 | 0.978 | passed |
| inbox | `inbox.downstream.delegated-batch-1000.fresh.metrics-on` | 2 | 407145.8 | 404655.4 | 402503.2 | 415197.2 | 1.006 | 1.032 | passed |
| inbox | `inbox.downstream.delegated-batch-1000.repeated-key.metrics-off` | 2 | 283.2 | 294.9 | 287.3 | 279.7 | 0.961 | 0.973 | passed |
| inbox | `inbox.downstream.delegated-batch-1000.repeated-key.metrics-on` | 2 | 1323.8 | 1327.5 | 1322.9 | 1330.2 | 0.997 | 1.006 | passed |
| inbox | `inbox.downstream.delegated-direct-single.all-duplicate.metrics-off` | 2 | 25483.0 | 27807.2 | 27254.3 | 27607.7 | 0.916 | 1.013 | passed |
| inbox | `inbox.downstream.delegated-direct-single.all-duplicate.metrics-on` | 2 | 25198.5 | 26507.6 | 26874.6 | 27285.5 | 0.951 | 1.015 | passed |
| inbox | `inbox.downstream.delegated-direct-single.fresh.metrics-off` | 2 | 396020.4 | 409971.0 | 394686.9 | 398035.8 | 0.966 | 1.008 | passed |
| inbox | `inbox.downstream.delegated-direct-single.fresh.metrics-on` | 2 | 405756.1 | 393962.8 | 391568.5 | 387337.6 | 1.030 | 0.989 | passed |
| inbox | `inbox.downstream.delegated-direct-single.repeated-key.metrics-off` | 2 | 25636.4 | 27471.5 | 27553.7 | 28785.0 | 0.933 | 1.045 | passed |
| inbox | `inbox.downstream.delegated-direct-single.repeated-key.metrics-on` | 2 | 25966.3 | 27441.2 | 27680.8 | 28213.3 | 0.946 | 1.019 | passed |
| inbox | `inbox.downstream.delegated-history-duplicate.events-10` | 2 | 25364.8 | 27365.5 | 27813.6 | 27344.5 | 0.927 | 0.983 | passed |
| inbox | `inbox.downstream.delegated-history-duplicate.events-1000` | 2 | 25123.5 | 27298.8 | 27003.2 | 28135.9 | 0.920 | 1.042 | passed |
| inbox | `inbox.downstream.delegated-history-duplicate.events-100000` | 2 | 25422.5 | 29197.8 | 27398.9 | 27342.6 | 0.871 | 0.998 | passed |
| inbox | `inbox.downstream.delegated-single.all-duplicate.metrics-off` | 2 | 25038.7 | 28893.1 | 27067.4 | 27882.1 | 0.867 | 1.030 | passed |
| inbox | `inbox.downstream.delegated-single.all-duplicate.metrics-on` | 2 | 26560.1 | 30054.2 | 29294.1 | 28794.4 | 0.884 | 0.983 | passed |
| inbox | `inbox.downstream.delegated-single.fresh.metrics-off` | 2 | 402002.6 | 429502.8 | 386663.2 | 401399.8 | 0.936 | 1.038 | passed |
| inbox | `inbox.downstream.delegated-single.fresh.metrics-on` | 2 | 407211.1 | 424930.1 | 388740.8 | 411085.6 | 0.958 | 1.057 | passed |
| inbox | `inbox.downstream.delegated-single.repeated-key.metrics-off` | 2 | 26045.1 | 29789.5 | 28211.1 | 29403.0 | 0.874 | 1.042 | passed |
| inbox | `inbox.downstream.delegated-single.repeated-key.metrics-on` | 2 | 26915.7 | 30924.8 | 29342.6 | 28799.4 | 0.870 | 0.981 | passed |
| inbox | `inbox.downstream.table-downstream-batch-100.all-duplicate.metrics-off` | 2 | 1884.0 | 1891.0 | 1941.4 | 1894.5 | 0.996 | 0.976 | passed |
| inbox | `inbox.downstream.table-downstream-batch-100.all-duplicate.metrics-on` | 2 | 2917.7 | 2920.3 | 3114.3 | 2869.8 | 0.999 | 0.921 | passed |
| inbox | `inbox.downstream.table-downstream-batch-100.fresh.metrics-off` | 2 | 304139.8 | 304315.6 | 310563.8 | 302114.2 | 0.999 | 0.973 | passed |
| inbox | `inbox.downstream.table-downstream-batch-100.fresh.metrics-on` | 2 | 307280.9 | 303127.0 | 311334.8 | 303606.3 | 1.014 | 0.975 | passed |
| inbox | `inbox.downstream.table-downstream-batch-100.repeated-key.metrics-off` | 2 | 2091.9 | 2139.2 | 2327.2 | 2090.4 | 0.978 | 0.898 | passed |
| inbox | `inbox.downstream.table-downstream-batch-100.repeated-key.metrics-on` | 2 | 3238.3 | 3111.8 | 3226.1 | 3203.7 | 1.041 | 0.993 | passed |
| inbox | `inbox.downstream.table-downstream-batch-1000.all-duplicate.metrics-off` | 2 | 328.4 | 329.8 | 329.7 | 327.8 | 0.996 | 0.994 | passed |
| inbox | `inbox.downstream.table-downstream-batch-1000.all-duplicate.metrics-on` | 2 | 1307.2 | 1313.5 | 1313.3 | 1302.8 | 0.995 | 0.992 | passed |
| inbox | `inbox.downstream.table-downstream-batch-1000.fresh.metrics-off` | 2 | 424480.7 | 431105.6 | 433322.0 | 438218.0 | 0.985 | 1.011 | passed |
| inbox | `inbox.downstream.table-downstream-batch-1000.fresh.metrics-on` | 2 | 431671.2 | 432985.0 | 438420.6 | 427145.4 | 0.997 | 0.974 | passed |
| inbox | `inbox.downstream.table-downstream-batch-1000.repeated-key.metrics-off` | 2 | 603.5 | 607.2 | 615.1 | 618.8 | 0.994 | 1.006 | passed |
| inbox | `inbox.downstream.table-downstream-batch-1000.repeated-key.metrics-on` | 2 | 1630.0 | 1608.7 | 1629.5 | 1613.5 | 1.013 | 0.990 | passed |
| inbox | `inbox.downstream.table-downstream-single.all-duplicate.metrics-off` | 2 | 171546.8 | 170066.6 | 176119.1 | 170959.6 | 1.009 | 0.971 | passed |
| inbox | `inbox.downstream.table-downstream-single.all-duplicate.metrics-on` | 2 | 172121.3 | 185992.9 | 171804.0 | 171207.6 | 0.925 | 0.997 | passed |
| inbox | `inbox.downstream.table-downstream-single.fresh.metrics-off` | 2 | 451883.0 | 453195.2 | 453508.9 | 456089.2 | 0.997 | 1.006 | passed |
| inbox | `inbox.downstream.table-downstream-single.fresh.metrics-on` | 2 | 437876.4 | 451840.8 | 451518.9 | 464401.4 | 0.969 | 1.029 | passed |
| inbox | `inbox.downstream.table-downstream-single.repeated-key.metrics-off` | 2 | 170556.3 | 170014.4 | 170871.6 | 169274.0 | 1.003 | 0.991 | passed |
| inbox | `inbox.downstream.table-downstream-single.repeated-key.metrics-on` | 2 | 171264.3 | 172712.9 | 171012.9 | 173432.3 | 0.992 | 1.014 | passed |
| inbox | `inbox.single-full` | 2 | 133837.7 | 132149.7 | 131237.7 | 130255.7 | 1.013 | 0.993 | passed |
| inbox | `inbox.single-nometrics` | 2 | 129494.9 | 132338.3 | 127424.3 | 132619.3 | 0.979 | 1.041 | passed |
| inbox | `inbox.single-slim` | 2 | 126193.2 | 128192.4 | 123577.4 | 126477.6 | 0.984 | 1.023 | passed |
| command | `command.control.accepted-1` | 2 | 154.0 | 155.7 | 160.8 | 156.4 | 0.989 | 0.973 | passed |
| command | `command.domain-warmup.accepted-1` | 2 | 158.9 | 156.4 | 156.4 | 150.7 | 1.016 | 0.963 | passed |
| command | `command.domain.accepted-1` | 2 | 152.3 | 153.9 | 155.7 | 151.8 | 0.989 | 0.975 | passed |
| command | `command.domain.accepted-large` | 2 | 1583.7 | 1557.6 | 1722.8 | 1550.4 | 1.017 | 0.900 | passed |
| command | `command.domain.no-op` | 2 | 18.1 | 17.9 | 18.5 | 16.9 | 1.011 | 0.914 | passed |
| command | `command.domain.process-manager-fanout.10` | 2 | 2190.8 | 2165.1 | 2127.3 | 2201.9 | 1.012 | 1.035 | passed |
| command | `command.domain.process-manager-fanout.100` | 2 | 21773.3 | 21548.8 | 21172.5 | 20843.6 | 1.010 | 0.984 | passed |
| command | `command.domain.process-manager-fanout.1000` | 2 | 206025.7 | 206632.6 | 216137.8 | 211707.0 | 0.997 | 0.980 | passed |
| command | `command.domain.rejected` | 2 | 18.2 | 18.1 | 18.3 | 16.5 | 1.005 | 0.901 | passed |
| command | `command.domain.router-fanout.10` | 2 | 2026.6 | 2023.0 | 2130.0 | 2075.8 | 1.002 | 0.975 | passed |
| command | `command.domain.router-fanout.100` | 2 | 21718.3 | 20181.6 | 20321.0 | 21031.0 | 1.076 | 1.035 | passed |
| command | `command.domain.router-fanout.1000` | 2 | 209041.9 | 204557.9 | 202677.7 | 201485.9 | 1.022 | 0.994 | passed |
| command | `command.legacy.accepted-1` | 2 | 153.3 | 148.8 | 156.2 | 144.9 | 1.030 | 0.928 | passed |
| command | `command.legacy.accepted-large` | 2 | 1556.5 | 1551.3 | 1704.4 | 1566.1 | 1.003 | 0.919 | passed |
| command | `command.legacy.no-op` | 2 | 17.7 | 18.2 | 18.6 | 16.6 | 0.973 | 0.896 | passed |
| command | `tracing.command.append-batch` | 2 | 1539.6 | 1534.0 | 1725.4 | 1566.1 | 1.004 | 0.908 | passed |
| command | `tracing.command.append-batch/tracer` | 2 | 1572.1 | 1611.4 | 1727.7 | 1624.5 | 0.976 | 0.940 | passed |
| command | `tracing.command.append-distinct-streams` | 2 | 16503.3 | 15595.1 | 15421.4 | 15521.6 | 1.058 | 1.006 | passed |
| command | `tracing.command.append-distinct-streams/tracer` | 2 | 15416.1 | 14462.1 | 14775.1 | 15007.9 | 1.066 | 1.016 | passed |
| command | `tracing.command.append-one-stream` | 2 | 54427.5 | 55613.7 | 55399.9 | 55984.7 | 0.979 | 1.011 | passed |
| command | `tracing.command.append-one-stream/tracer` | 2 | 57298.2 | 57621.3 | 57539.4 | 58336.9 | 0.994 | 1.014 | passed |
| projection | `projection.async.legacy.mixed-delivery` | 2 | 93.6 | 94.4 | 94.6 | 94.5 | 0.991 | 0.999 | passed |
| projection | `projection.async.versioned.mixed-delivery` | 2 | 102.4 | 104.1 | 107.9 | 110.5 | 0.983 | 1.024 | passed |
| projection | `projection.inline.legacy.many-revisions` | 2 | 239.6 | 236.8 | 239.0 | 244.8 | 1.012 | 1.024 | passed |
| projection | `projection.inline.legacy.mixed-delivery` | 2 | 258.6 | 256.4 | 260.5 | 258.4 | 1.008 | 0.992 | passed |
| projection | `projection.inline.legacy.one-target` | 2 | 236.6 | 241.8 | 236.1 | 243.0 | 0.978 | 1.029 | passed |
| projection | `projection.inline.legacy.three-groups` | 2 | 316.1 | 319.9 | 316.3 | 350.3 | 0.988 | 1.107 | inconclusive (owner accepted) |
| projection | `projection.inline.legacy.three-target` | 2 | 268.3 | 270.9 | 272.2 | 269.0 | 0.990 | 0.988 | passed |
| projection | `projection.inline.versioned.many-revisions` | 2 | 233.4 | 243.3 | 254.2 | 258.1 | 0.959 | 1.016 | passed |
| projection | `projection.inline.versioned.mixed-delivery` | 2 | 269.2 | 259.7 | 262.9 | 265.5 | 1.037 | 1.010 | passed |
| projection | `projection.inline.versioned.one-target` | 2 | 240.1 | 240.2 | 251.7 | 244.2 | 0.999 | 0.970 | passed |
| projection | `projection.inline.versioned.three-groups` | 2 | 327.5 | 332.2 | 330.6 | 328.5 | 0.986 | 0.994 | passed |
| projection | `projection.inline.versioned.three-target` | 2 | 279.5 | 274.4 | 275.0 | 276.5 | 1.019 | 1.005 | passed |
| read-model | `read-model-lifecycle.promotion.three-target-end-to-end` | 2 | 13637.8 | 13850.9 | 13801.9 | 13643.7 | 0.985 | 0.989 | passed |
| read-model | `read-model-lifecycle.repair.10` | 2 | 400.5 | 422.4 | 405.2 | 412.4 | 0.948 | 1.018 | passed |
| read-model | `read-model-lifecycle.repair.100` | 2 | 2284.4 | 2311.9 | 2284.0 | 2286.4 | 0.988 | 1.001 | passed |
| read-model | `read-model-lifecycle.repair.1000` | 2 | 27838.2 | 28208.8 | 27913.9 | 28640.9 | 0.987 | 1.026 | passed |
| read-model | `read-model-lifecycle.serving-binding.legacy-three` | 2 | 63.8 | 63.3 | 62.4 | 61.8 | 1.009 | 0.991 | passed |
| read-model | `read-model-lifecycle.serving-binding.versioned-three` | 2 | 68.2 | 68.4 | 66.5 | 67.1 | 0.996 | 1.009 | passed |
| read-model | `read-model-reads.guarded.all-rows-100` | 2 | 167.7 | 166.8 | 168.4 | 172.8 | 1.005 | 1.026 | passed |
| read-model | `read-model-reads.guarded.keyed-10000` | 2 | 66.1 | 65.1 | 78.0 | 64.9 | 1.015 | 0.833 | passed |
| read-model | `read-model-reads.status.list-1000-synthetic-groups` | 2 | 7671.6 | 7669.0 | 7695.6 | 7703.8 | 1.000 | 1.001 | passed |
| read-model | `read-model-reads.status.lookup-among-1000-synthetic-groups` | 2 | 62.3 | 62.5 | 62.2 | 62.5 | 0.998 | 1.005 | passed |

