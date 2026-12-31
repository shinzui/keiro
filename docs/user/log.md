# Keiro User Documentation Log

## 2026-12-31

* **Update**: Add accept-conformance arguments and refusal behavior to the DOC-33 command reference.

* **Update**: Explain the conformance review, acceptance, diff and rerun workflow in DOC-32.

## 2026-12-28

* **Update**: Document guarded workflow publication in DOC-8 and abandoned collector recovery in DOC-14.


* **Update**: Explain reviewed awakeable delivery, receipt confirmation and timer recovery in DOC-2 and DOC-8.

* **Update**: Document bounded reads of current workflow headers and selected steps.

## 2026-12-27
* **Update**: Explain reviewed workflow cancellation and the migration 0036 rollout in DOC-8 and DOC-14.

## 2026-12-25

* **Update**: Describe inspectAggregateAt and bounded aggregate views.

* **Update**: Show how to inspect an order before payment.

## 2026-12-21

* **Update**: DOC-27, DOC-26, DOC-23 and DOC-28 document checked arithmetic on `Natural` wrappers: the `natural-arithmetic` clause, the witness and its binding laws, the `as Type(...)` write, the refusals, replay identity, and the keiro-dsl release and keiki series it needs (plan 367).

## 2026-12-12

* **Update**: DOC-17 names the real `--json` flag for `preflight stored-data`; `keiro-ops` has no `--output json`.

* **Update**: DOC-23 is rewritten as the direct description of Language 6. It covers the file kinds with their manifest grammars, the declaration-order rule (any order), and one `## Declarations` subsection for each of the 22 top-level keywords. Each subsection gives the clauses in parser order with their defaults and an example that `keiro-dsl` checks. The "Language 6 addition" table is gone, and DOC-23 has a new description. DOC-21, DOC-26 to DOC-31 and DOC-33 to DOC-35 link the matching declaration subsections.

* **Update**: DOC-18 lists the open bug reports under Known Issues, one line of consequence each, and no longer lists BUG-5, which is fixed.

* **Update**: DOC-23, DOC-26, DOC-27, DOC-28, DOC-29, DOC-30 and DOC-31 make every `keiro` example executable: each block is a complete source that passes `keiro-dsl check`, or carries a `keiro-example` marker (fragment, clause or rejected) that `scripts/check-doc-keiro-examples.py` runs or counts. DOC-30 replaces the standalone read model, which `ReadModelGroupRequired` refuses, with the catalog form.

* **Update**: DOC-2 and DOC-19 no longer present APIs removed in 0.28.0.0: the `Keiro.Workflow.Awakeable.Compatibility` module, `unmanagedReadModel`, and the single-read-model rebuild lifecycle, which is replaced by a pointer to the group lifecycle and the migration guide.

* **Update**: DOC-1, DOC-2, DOC-3, DOC-5, DOC-7, DOC-9, DOC-12, DOC-18, DOC-21, DOC-23, DOC-25, DOC-26, DOC-27, DOC-28, DOC-29, DOC-30, DOC-31, DOC-33, DOC-34 and DOC-35 describe Language 6 as the only language: candidate and Language 5 qualifiers are gone, older sources are refused and migrated with keiro-dsl 0.27.0.0, hand-written positional managers remain supported, and frozen 0.22.0.0 statements name the current release. Three headings lose their candidate suffix, so their anchors are now `#mapped-register-construction`, `#admission-domains` and `#exact-equality-for-structural-enums`. DOC-12 and DOC-21 have new descriptions.

## 2026-12-11

* **Update**: DOC-34 states when `ClockSampled` fires and names the duplicate node and state diagnostics; DOC-31 describes the `AwaitSignalMismatch` report for a signal that names a fragment await.
* **Update**: DOC-33 lists every source refusal that writes a check report, the five new `keiro-dsl new` kinds, and the rule that `--topology-out` may not name the `--comparison-out` file; DOC-23 states that declaration order never affects parsing, names the contextual words, and documents the byte-order mark and the leading-zero refusal.

## 2026-12-10

* **Update**: DOC-28 lists every reference and bound check reaction processes get from check, the binding scopes and the benign-inversion warnings, and corrects which payload fields a schedule supplies.

## 2026-12-08

* **Update**: Document outbox enqueue order, migration 0034 and publisher cutover.

* **Update**: DOC-13 and DOC-14 now point migration verification to the native test suite.

## 2026-12-07

* **Update**: Use current read-model API signatures and update Language 6 examples and workflow topology bindings.


## 2026-12-06

* **Update**: Document Language 6 source selection and retired-source diagnostics in DOC-23.

* **Update**: Document current diagnostics, the language floor, and diff migration guidance.

* **Update**: Document Language 6 member declarations and workspace refusal before scaffold writes.

* **Update**: Document the ledger prerequisites for workspace adoption and older conformance packages.

* **Update**: Point the generated projection example to the Language 6 catalog proof.

* **Update**: Record current projection distance and outbox envelope APIs after removing deprecated aliases

## 2026-12-05

* **Update**: Align the DSL CLI, entry points and roadmap with the Language 6 deprecation release.
* **Update**: Link to the stable Language 6 reference from the documentation index.

* **Update**: Document the Language 6 stable contract, deprecation diagnostics and workspace migration.

## 2026-12-03

* **Update**: Document workflow extension points, separately owned fragments, composition checks and diffs, the workflow recorder and topology schema /3.

* **Update**: DOC-20: several generated live edges for one command out of the initial state share one acceptance probe and one forward/replay probe; a hole-owned initial edge cannot share its command (plan 355, BUG-18).

## 2026-12-02
* **Update**: DOC-27: write expressions cannot read a projected field; the outcome paragraph no longer says writes share the projection scope of guards, and names AggregateExpressionWriteProjectionUnsupported (plan 352, BUG-16).
* **Update**: DOC-15: the timer tracing paragraph states that an untraced re-arm keeps the stored creation context, a supplied one replaces it with its tracestate, and the kept link may name an earlier scheduler (plan 349, BUG-14).

## 2026-11-18

* **Update**: DOC-10, DOC-11, DOC-29, and the API reference: document delegatedDomainCommand, its typed no-op inbox-row receipt, caller obligations, SELECT/INSERT privileges, the reserved key prefix and the retention horizon (plan 344).


* **Update**: DOC-29: the rollout column names the vector's rollout entry, and the Optional-to-required row covers equal-prefix literal/declared moves (plan 345 M5 review).


* **Update**: DOC-29, DOC-7, and the validation guide: give each Optional and discriminator-source change its rollout order, add producer-first to the deploy-ordering vocabulary, report an added Optional field as a consumer-build advisory, and name each Optional decode error's own path (plan 345 M5).

* **Update**: Document Optional contract fields, discriminator from envelope, parse<Contract>PayloadAs and decodeJsonIntegrationEventWith, the two new diagnostic codes, and the nullable topology discriminator (plan 345).

## 2026-11-17

* **Update**: DOC-15, DOC-2, DOC-35: document the mounted service topology, the topology show and summary reads, and the keiro-ui serving handoff with its verified join table (plan 342).


* **Update**: DOC-33, DOC-35: document the --topology-out writability preflight and the --check service-or-manifest and same-version messages (plan 343).


* **Update**: DOC-35: document the aggregate category and dispatch dedupReadModel topology fields (plan 343).


* **Update**: DOC-28, DOC-35 and the Keiro DSL Reference: document candidate Language 6 declared input sources, their two diagnostics, the feeds relation and schema id keiro-dsl/service-topology/2 (plan 341).


* **Update**: DOC-35: document the keiki aggregate machine on topology aggregate nodes, its edge-index and ownership rules, and the conformance suite that proves it (plan 340).

* **Addition**: DOC-35 and DOC-33: document the keiro-dsl/service-topology/1 export, its JSON Schema, the topology command with --check, and scaffold --topology-out (plans 338, 339).

## 2026-11-16
* **Update**: DOC-32 and DOC-15: document the generated Inspection module, its display rule and empty values, and its read-only AppHooks mount (plan 336).

## 2026-11-15

* **Update**: DOC-11: clarify that producer cutoffs require a real global event position, not the zero reported by source-stream reads.


* **Update**: DOC-14: document additive tracing migration 0033 and old-code rollback hint clearing.


* **Update**: Document timer/workflow tracing enablement, hint lifecycle, sampler limits and rollback clearing.

* **Update**: Explain worker creation links, child commands and the inbox transport-span contract.

## 2026-11-14

* **Update**: Update PGMQ API reference with telemetry policy exports and released Shibuya dependency bounds.


* **Update**: Document producer trace-policy adoption, quiescent cutoff activation and policy-aware rollback, plus batch creation links.

* **Update**: DOC-15: document command creation metadata and category span queries.

## 2026-11-05
* **Update**: DOC-15 and DOC-19: document declared category consumers, explicit durable inputs, coverage and bounded pagination (plan 324).
* **Update**: Durable Workflows: record exact count semantics, bounded inspection parallelism and the passing million-row polling envelope (plan 325).
* **Update**: Durable Workflows: exact status counts, snapshot and timeout semantics, no schema or writer maintenance (plan 325).

## 2026-11-04
* **Update**: DOC-15 and DOC-19: document feeding\_subscriptions beside frozen projection status rows (plan 327).

## 2026-10-27
* **Update**: Align getting started, package availability, core concepts, production status, and the roadmap with the eight-package 0.22.0.0 release and current pre-1.0 language policy.
* **Update**: Correct command options, application hooks, codec/DSL API mappings, transactional async deduplication, durable checkpoint observations, and manager discovery; qualify current framework table names.
* **Update**: Document framework/PGMQ migration cutovers, namespace subscription scope, PostgreSQL verification baseline and UUIDv7 fallback, and Nix-shell verification commands; refresh navigation to HTTP, feeds, and composition.

## 2026-10-26
* **Update**: Document candidate structural enum equality, binding qualification, and adapter-release adoption (Plan 322).

## 2026-10-25
* **Update**: Document reaction state inspector modes and correct DLQ reservation/force behavior.
* **Update**: Label positional manager inspection and legacy-only provenance with the pre-1.0 retirement boundary.
* **Update**: Clarify timer read cadence and search costs.
* **Update**: Describe primary-key workflow browsing and filtered read deadlines.

## 2026-10-21
* **Update**: Link operational HTTP serving to shared socket feeds and their recovery/cost runbook.
* **Update**: Document projection status pages, paired HTTP rendering, cursor bounds and observational position semantics.
* **Update**: Document manager inspection, explicit bounded legacy provenance, filter-bound pending timer pages and database-clock shard observations with read costs.
* **Update**: Document that custom aggregate audit-target mappings must resolve metadata and hydration to the same physical stream.
* **Update**: Document aggregate inspection descriptors, command routes, state versions, snapshot observation clocks and bounded raw-page continuation.

## 2026-10-20
* **Update**: Durable workflow inspection now documents read-side classes and existing indexes, with no inspection migration or writer maintenance.
* **Update**: DOC-2 maps bounded workflow, manager, aggregate, timer and projection inspection plus the optional HTTP/feed/composition package.
* **Update**: DOC-15 links the one-port composition recipe and shared feed admission.
* **Update**: Document guarded workflow pages, exceptional key budgets, and manual owner/time read deadlines.
* **Update**: Point tools at bounded workflow inspection routes.
* **Update**: Document workflow status classes, cursors, and bounded reads.
* **Update**: Link HTTP operations and require force for DLQ reads that reserve messages.

## 2026-10-14
* **Update**: DOC-27, DOC-26, and DOC-12 document candidate mapped register construction, pure/total versioned lifts, create-once cases, and replay/adoption boundaries (plan 267).
* **Update**: DOC-34 documents command/event/state removal reports and the normal failing compatibility gate status (plan 314).
* **Update**: DOC-29 clarifies exact List spelling, nominal container-name IDs, and adjacent field boundaries.
* **Update**: Document List fields in integration contracts (Language 6 candidate): element types, codec policy, identity refusal, and evolution rules.
* **Update**: Operations and migrations describe registry-recorded binding views, required privileges, and preserved drift checks.

## 2026-10-13
* **Update**: Document history-backed initial-hole harness evidence and whole-service witness checks.

## 2026-10-11
* **Update**: Align projection, command, and reactor reference guidance with async query defaults, bounded post-commit waits, and minimum synchronous invariant state.

## 2026-09-28
* **Update**: Drop Languages 1–4 from the user documentation: the DSL reference, read-model, API-reference, adoption, status, and roadmap pages now describe only stable Language 5 and candidate Language 6 and mark Languages 1–4 as deprecated and scheduled for removal. Rename the `Projection catalogs` and `Typed domain outcomes` sections.
* **Update**: Split the DSL reference into `keiro-dsl-reference.md` (DOC-23, overview and language versions) and nine topic pages, DOC-26 through DOC-34, and repoint inbound links to the page that now holds each section.
* **Update**: Retitle the DSL reference to cover candidate Language 6, list every candidate addition, and document bare structural values, `Day` and `Set Text`, `mapped refined` base16 values, their frozen wire policies, and `domain=typeid-v5-or-v7` ID admission.
* **Update**: Mark `.keiro` source examples in the DSL reference with the `keiro` code fence.

## 2026-09-19
* **Update**: The API reference names standalone and workspace scaffold ledgers instead of the retired "scaffold records" and "workspace records" (TERM-22).

## 2026-09-18
* **Update**: Describe `messageId` as opaque text derived deterministically by `enqueueProducerEventTx` as `<prefix>_v1_<sha256-hex>`, with explicit callers owning their identity policy.
* **Update**: Fix the `runInboxTransaction` example's missing metrics argument and add a Delegated idempotence section for `runInboxDelegated` and `Keiro.Inbox.Delegated`.
* **Update**: Document delegated inbox wrappers, the guarded PGMQ DLQ API, `FifoHeads` job ordering, partition validation, pgmq 0.6 requirements, `keiro-ops pgmq dlq` commands, and candidate Language 6 DSL AST changes in the API reference.
* **Update**: Add a PGMQ dead-letter queue runbook for `keiro-ops pgmq dlq`, stating that `--force` does not bypass the hidden-row purge refusal.
* **Update**: Correct `new` starters to stable Language 5 and note the appended `processReactions` key in the check report.
* **Update**: Add a Reactions section to process managers and timers, document `cancelTimerTx`, and drop the stale unreleased note on timer inspection reads.
* **Update**: Note that reaction process managers key dispatch ids by target stream and occurrence, so migrating a manager requires a drain.
* **Update**: Add deploy-ordering rules for `FifoHeads` and the PGMQ 1.12 requirement, the deterministic producer message-ID cutover (ADR-42), and switching an intake between table and delegated idempotence.
* **Update**: List process reactions, delegated inbox intake, replay-safe producer identity, `FifoHeads` batching, and guarded DLQ purge in production status and the roadmap, restating the baseline as the published 0.17.0.0 line with Language 6 as a candidate.
* **Update**: Extend the outbox worked example with the producer subscription step that enqueues, condemns on identity conflict, and records the enqueue outcome.
* **Update**: Replace local sibling-package instructions in getting started with Hackage dependencies on the 0.17.0.0 release.
* **Update**: Name `keiro-migrations 0.2.0.0` as the release that introduced the dedicated keiro schema and list the upgrade guide in the README.
* **Update**: Document stable-language skeletons, framed UTF-8 reaction timer identity, canonical fingerprints, and reaction drain metadata.
* **Update**: Document that `ordering fifo-heads` is Language 6 candidate syntax refused by published languages.
* **Update**: Document guarded DLQ inspection, exact-ID archive verification, guarded and forced purge, and original-header redrive behavior.
* **Update**: Document delegated intake syntax, diff denial policy and guard diagnostics, intake identity changes, and the current skeleton language.

## 2026-09-17
* **Update**: Document generated and consumer-bound enum structural leaves, exact declared
wire spellings, constructor defaults, and declaration-scoped arm coverage.
* **Update**: Document surface-specific nominal leaf consequences and historical parity evidence during mapped adoption.
* **Update**: Document nominal leaf codec authority and compatibility duties for opaque-or-Text migrations.
* **Update**: Document candidate Language 6 nominal structural leaves, generated admission and conformance, coverage and diff contexts, and opaque-ID migration.

## 2026-09-16
* **Update**: Document reaction version/fingerprint drain rules and timer removal, identity, payload, and ceiling rollout consequences.
* **Update**: Document generated reaction-manager usage, the typed decoder Hole, runtime Reaction wiring, and transactional cancelTimerTx lowering.
* **Update**: Document candidate Language 6 process reactions, generated ownership, timer semantics, and every reaction validation and evolution diagnostic.

## 2026-09-15
* **Update**: Document delegated inbox receipt ownership, retry and DLQ obligations, cutover boundaries, and measured tradeoffs.

## 2026-09-14
* **Update**: Document the drain required when adopting or changing the process-reaction dispatch identity family.
* **Update**: Document the additive process-manager reaction API, result distinctions, phase boundaries, replay behavior, and transactional timer cancellation.
* **Update**: Document pgmq-hs 0.6 partition premake and default-partition metrics

## 2026-09-10
* **Update**: Point the keiro-ops runbook at ADR-40's inspection-surface boundary (IR-32).

## 2026-09-08
* **Update**: Document guarded timer resume consumer lifecycle, lease recovery, and deployment ordering.
* **Update**: Document reason-preserving timer inspection, bounded literal filters, UUID pagination, and caller authorization.

## 2026-08-26
* **Addition**: Adopt the shared user-documentation profile for the Keiro user guide and assign stable document handles.
