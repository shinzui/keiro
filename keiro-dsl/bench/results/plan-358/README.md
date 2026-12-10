# Parser benchmark evidence for plan 358

This directory holds the paired performance evidence for
[plan 358](../../../../docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md)
(EP-2 of MasterPlan 49). `baseline.csv` was recorded in milestone M0, before any
`keiro-dsl` behaviour change of the initiative. `candidate.csv` is added in M8.

## Baseline (M0)

- Commit: `bb1660466c809e0ba2195e22da16daacf16890d6` (restores the
  `keiro-dsl-parser-bench` stanza; no library module changed).
- Machine: Apple M5 Ultra, 256 GiB, macOS 27.2.1, aarch64-darwin.
- Toolchain: GHC 9.12.4, cabal-install 3.16.1.0, `-O1` (the project default),
  `tasty-bench` 0.5.1, `megaparsec` 9.8.3, from the repository's Nix development shell.
- Command, from the repository root:

  ```bash
  nix develop -c cabal bench keiro-dsl:keiro-dsl-parser-bench \
    --benchmark-options='-j1 --stdev 2 --csv bench/results/plan-358/baseline.csv'
  ```

- Wall time: 230 s for 32 rows; exit 0.
- Load: the machine was not quiet. Apple containers belonging to other projects were
  running, with load averages 6.8 / 7.7 / 7.3 shortly before the run and 2.0 / 3.4 / 5.1
  right after it. The owner chose to record now and to make M8's acceptance a paired
  comparison: the M0 commit rebuilt in a worktree and run back to back with the
  candidate, so both sides share the same conditions. This single-run CSV is the
  reference row set and the first comparison; the paired run decides acceptance.
- Linear-scaling check: `surface-source` 256-transition mean / 128-transition mean =
  14.170 ms / 7.296 ms = 1.94 (limit 2.5).

## Candidate (M8)

To be recorded.
