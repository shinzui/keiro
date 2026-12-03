# Durable workflow baseline

Recorded on 2026-12-03 on an Apple M5 Ultra running Darwin 27.2.0, with
GHC 9.12.4, Cabal's `-O1` profile, and PostgreSQL 18.6 in the Nix shell.
Each selected case acquired a fresh database cloned from the migrated template.
The local benchmark fixture used `fsync=on`, `synchronous_commit=on`,
`full_page_writes=on`, `wal_level=replica`, and the default autovacuum policy.

Five serial benchmark processes used these options. Each wrote a separate CSV.

```text
-p workflow -j1 --time-mode wall --hide-progress --stdev 5 --timeout 10s --csv <sample> +RTS -N2 -RTS
```

Every case checkpoints and warms up before measurement. Fresh executions run
sixteen steps and complete. Replay hits the sixteen seeded steps, checks the
result, and leaves the journal row count unchanged. Suspend records one step,
then reaches an unresolved await. Patch uses an active decision and runs four
steps. The patch set, the decision and the completion marker account for the
other three events.

Fresh-ID cases each allow up to 100,000 added events and one stream per
invocation. This bounds the fresh, suspend and patch cases to 5,882, 100,000
and 14,285 additional streams, respectively. Each invocation checks the
workflow result. Each case checks its database counts after measuring, then
drops its private database. The growth counts below include warmup.

The baseline uses the median of the five means and the median of the five
reported two-standard-deviation spreads, calculated independently in picoseconds.

| Sample | Fresh streams/events | Suspend streams/events | Patch streams/events |
| --- | ---: | ---: | ---: |
| 1 | 1026/17442 | 8194/8194 | 2050/14350 |
| 2 | 1026/17442 | 8194/8194 | 514/3598 |
| 3 | 1026/17442 | 8194/8194 | 2050/14350 |
| 4 | 514/8738 | 8194/8194 | 2050/14350 |
| 5 | 514/8738 | 2050/2050 | 2050/14350 |

Replay retained its two stream rows (including the global stream) and 17 events in all five samples.
