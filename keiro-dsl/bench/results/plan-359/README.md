# Plan 359 performance evidence

Paired evidence for
[plan 359](../../../../docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md)
(EP-3 of MasterPlan 49). Both sides ran on one quiet Apple M5 Ultra (36 cores, 256 GiB)
on 2026-12-13, with no build, test or benchmark alongside.

- Baseline: `52ab13cd`, the 0.28.0.0 release record. It was built before M1, and its
  `keiro-dsl` sha256 begins `a7694df2`.
- Candidate: `3b8207ba`, after M1 to M4; M5 changes only documentation. Its `keiro-dsl`
  sha256 begins `0d4350e2`.

## Capture timing

The plan's timing script runs the capture (`check`, `pretty`, `topology`, `inspect` and
`scaffold` over every fixture) once per side in each of three pairs, alternating which
side goes first. `capture-timing.txt` holds the wall seconds:

```text
ratios 1.016 1.016 1.016 median 1.016
PAIRED_TIMING=PASSED
```

Every pair was 64 s for the baseline and 65 s for the candidate. The timer counts whole
seconds, so one second is its resolution. The ceiling is 1.10.

## Parser benchmark

`keiro-dsl-parser-bench` ran at both commits from `keiro-dsl/` with
`-j1 --stdev 2 --csv`, in two pairs: baseline first, then candidate first. The CSVs
are under `paired/`. Both sides have the same 32 rows. Over all rows and both pairs, the
candidate-to-baseline mean ratio has a median of 0.999 and a maximum of 1.038
(`domain-outcomes.generate.silent-edges-512`, pair 1; it was 1.001 in pair 2). No row's
per-row median exceeds 1.019.
