# Bundle Update Log

## 2026-12-05

* **Update**: CAP-14 records the Language 6 deprecation release and compiled starter evidence.

## 2026-11-15

* **Update**: Add durable timer/workflow correlation and snapshot-independent combined-chain evidence.

* **Update**: Add all-worker, real Kiroku command-chain and subscription payload-ownership evidence to CAP-15.

## 2026-11-14

* **Update**: Add both-path PGMQ correlation, delayed/retry and retained-payload evidence to CAP-15.


* **Update**: Record producer cutoff and bounded batch link evidence for CAP-15.

* **Update**: CAP-15: record command event creation context, category span names and no-tracer behavior.

## 2026-10-27
* **Update**: Set CAP-20/CAP-21 introduction to 0.22.0.0, reconcile CAP-16 socket availability and the eight-package catalog, and replace superseded pending-interference wording with retained cohort acceptance.

## 2026-10-21
* **Update**: Extend CAP-20 and CAP-16 with shared bounded socket feeds, active-only wake ownership, focused lifecycle evidence and unreleased cohort status.
* **Update**: Extend CAP-7 and CAP-16 with bounded process-manager, pending-timer and shard observations through supported library APIs.
* **Update**: Add CAP-21 aggregate inspection and extend command, snapshot and ops interfaces with source reporting, observation clocks and catalog hooks.

## 2026-10-20
* **Update**: CAP-20 exposes the pure composed inspection router and owner-preserving prefix semantics.
* **Update**: Record default-branch workflow inspection APIs; performance acceptance remains open.
* **Addition**: Record the default-branch HTTP operational surface; release remains pending.

## 2026-09-10
* **Update**: CAP-16: point the operational console at ADR-40's inspection-surface boundary (IR-32).

## 2026-09-08
* **Update**: Document CAP-7 unreleased guarded foreground timer resume and rollout boundary.
* **Update**: CAP-7: record locally validated unreleased timer inspection, literal filters, bounded pages, and application authorization.

## 2026-08-21
* **Update**: Extend the transactional outbox with bounded terminal rejection, ordered-successor release, committed summaries, and explicit at-least-once pre-finalization recovery (plan 165).

## 2026-08-15
* **Audit**: Reconcile the catalog with the published 0.12.0.0 package set,
exported modules, release notes, user guides, focused runtime tests, DSL
conformance corpus, and commits since the initial bundle.
* **Add**: Record the independently adopted `keiro-ops` console (CAP-16),
guarded external read-model SQL contracts (CAP-17), and typed domain command
outcomes (CAP-18).
* **Add**: Split the independently versioned canonical integration-event
envelope (CAP-19) from CAP-1, with its own public module, guide, and test
evidence.
* **Update**: Mark typed projection catalogs as shipped in 0.12.0.0 and extend
CAP-6 through canonical catalog adoption, truthful freshness, resumable ordered
replay, online schema-versioned cutover, retired-generation cleanup, and bounded
targeted stream reprojection.
* **Update**: Bring the command, read-model, coordinator, workflow, DSL, and
telemetry records up to the 0.12 public APIs; add a published-package coverage
table and remove the obsolete sharding documentation-gap note.
* **Fix**: Replace stale or inaccurate examples and guarantees for codec
versions, snapshot compatibility, command arguments, inbox/outbox transactions,
dead-letter replay, work-queue runners, and legacy migration tooling.

## 2026-08-11
* **Update**: Extend CAP-6 evidence through required candidate-Language-5 checkpoint policy, direct generation, replay-safe validation, and identity-preserving stop-the-world diff classification

## 2026-08-08
* **Add**: Adopt the shared OKF capability profile (okf-profiles
`coordination/capabilities` v0.9.0) and author the initial keiro capability
catalog: 15 capabilities (CAP-1 … CAP-15) derived from packages, exported
modules, the `keiro/test/Main.hs` suite, the `keiro-dsl` conformance suites,
the `jitsurei` worked examples, the user guides, and release history. All
records are `shipped`/`experimental` reflecting keiro's uniform pre-1.0
compatibility policy; `since` is `0.1.0.0` for every capability present in the
initial Hackage release (2026-07-05) and `unreleased` for CAP-6 (typed
projection catalogs), which exists only on the default branch.
* **Note**: The evidence requirement surfaced sharded subscription workers
(`Keiro.Subscription.Shard*`) as public and well-tested but without a
conceptual adoption guide, and `keiro-test-support` as consumer-facing test
infrastructure rather than a runtime capability; both are recorded under
"Deliberately excluded" in `index.md` rather than as capability records.
