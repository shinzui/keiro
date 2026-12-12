# Fixed-workload regression guards

Run `nix develop -c just bench-regression` or name one of the eight groups.
The producer guard retains its 15 adjacent pairs and 1.10 ceiling. The seven other
groups retain the existing workloads, within-run assertions, `-N2`, wall clock,
5% sampling goal, ten-second test timeout and 1.25 mean-ratio ceiling.

Each CSV family has an immutable reference source that is built with today's Nix
compiler and measured on this machine. Outbox, inbox, command, projection and
read-model use `b8695a0d050c5b0db2f251887d43182da2b47eed`. Workflow uses
`cadfa6ab11c8b2e752ca7f7c944ae8bf82d4c7b0`, which introduced the four workloads before the
workflow recorder. The recording evidence is in [workflow-v1](results/workflow-v1/README.md).
Retained-sent uses `5b17e7b8b85cea623f58b10eb8547c0bf68e7672`, the commit that added its workloads; its recording,
population and growth bounds are in [retained-sent-v1](results/retained-sent-v1/README.md). The historical CSVs remain visible diagnostics and the
required name inventory. They are not silently rewritten after an OS change.

The reference build cache lives under `dist-newstyle/benchmark-reference`.
Its executable and dependency plan are checksum-verified. Timings expire after
24 hours and are tied to the exact candidate executable and environment.
`release-gate --fresh` also forces fresh reference timings. Standalone guards
share the release workspace lock. A candidate change requires fresh reference timings. All required names must
exist; malformed/incomplete data cannot pass.

Over-budget, noisy or initially timed-out cases share exactly two adjacent
confirmations, in reverse orders: four processes per family, within a 240-second
budget including fixture setup. Both mean ratios must pass to accept. Clear
excess cost in both is a regression; noisy, conflicting or unfinished comparisons
are inconclusive. Both block release, as do benchmark assertions and execution
errors. Only a run whose failures are all explicitly reported timeouts may supply
partial measurements; every missing case must complete both confirmations.
Candidate recovery accounts for the complete reference inventory, including
cases without historical budgets, and recovers only missing historical rows.
Assertion failures and confirmation timeouts block immediately. Incomplete
reference measurements never enter the timing cache. Retrying is bounded at two
levels: inside a run, a regression needs both confirmations over the ceiling; before
a rerun of the same candidate, the rejected run needs a written attribution
(`<run-id>-attribution.json`, see the [release-gate evidence README](results/release-gates/README.md)).

Raw CSVs, logs, immutable reference identity, executable hashes, dependency plan
and per-case decisions are retained under `keiro/bench/results/release-gates`.
The release driver binds those files into stage receipts and rejects tampering.
A successful reference lookup does not bypass any correctness or artifact check.
Tracing groups acquire bracketed resources only when selected, and release them
before subsequent historical groups; listing/filtering does not force resource
handles. Existing quantity and retained-growth checks stay active.
