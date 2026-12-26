# Keiro Guides Log

## 2026-12-25

* **Update**: Show the at_version query and its refusal codes.

* **Update**: Explain how a version bound affects snapshot selection.

## 2026-12-12

* **Update**: DOC-33 is written in the past tense for 0.28.0.0. It marks `--deny DeprecatedLanguageVersion` as a 0.27.0.0 command, links the open bugs, and adds the stored-data preflight and the operator changes (migration `0034` lock, the `outbox list` column shift, the removed projection-lag gauge). The guide index now repeats its current description.

* **Update**: DOC-7 replaces the removed single-model offline rebuild section with a pointer to the group lifecycle; DOC-17 builds the child workflow id with `mkWorkflowId` instead of the raw constructor.

* **Update**: DOC-1, DOC-4, DOC-10, DOC-12, DOC-13, DOC-15, DOC-23, DOC-24, DOC-26, DOC-27, DOC-28, DOC-29, DOC-30 and DOC-32 describe Language 6 as the only language and drop frozen 0.22.0.0 statements; DOC-28 has a new description, and DOC-13 renames "Keep domain IDs inside structural shapes".

## 2026-12-07

* **Update**: Update workflow operators and Jitsurei examples for checked identities and catalog registration.


## 2026-12-06

* **Update**: Document the Language 6 cutoff and the checked workflow identity constructors in DOC-33.

* **Update**: Point the brownfield codec example to the current Language 6 corpus and its archived comparison in 0.27.0.0.


* **Update**: Show the application-owned lookup queries used by the current Jitsurei routers.


* **Update**: Document the current replay and scaffold proofs and the application-owned adoption boundary in DOC-26 and DOC-28.

* **Update**: Record the published deprecation release and workflow payload cutoff

## 2026-12-05

* **Update**: Distinguish stable Language 6 checked mappings from the earlier candidate releases.

* **Addition**: Document the Language 6 migration and the pre-1.0 source, API and data cutoff.
* **Update**: Record the current data formats for migration rehearsals.

## 2026-11-18
* **Update**: Integration Events With Kafka: add a delegated typed no-op example with delegatedDomainCommand (plan 344).

## 2026-11-17
* **Update**: Document serving the committed service topology at /topology/show and /topology/summary, in code and with --topology FILE (plan 342).

## 2026-11-14

* **Update**: Explain PGMQ ParentAndLink and LinkOnly tuning, sampling, span rename and W3C-only consumer extraction.

* **Update**: Make the integration producer example explicitly preserve draft trace context.

## 2026-11-05
* **Update**: DOC-30: demonstrate the embedded category-consumers HTTP route and its coverage and budgets (plan 324).
* **Update**: Serve Keiro Ops Over HTTP: record count admission, serial query policy and measured operating envelope (plan 325).
* **Update**: Serve Keiro Ops Over HTTP: counts grammar and shared admission/statement limits (plan 325).

## 2026-11-04
* **Update**: DOC-31: projection\_groups feed items include feeding\_subscriptions (plan 327).
* **Update**: DOC-22 and DOC-30: document the credit-limit register demo, current and stored versions, existing read routes, codec contracts and initialized slots (Plan 329).
* **Update**: DOC-30, DOC-22: document jitsurei-ops-http and the shared application host (Plan 328).

## 2026-10-27
* **Update**: Refresh the 0.22 guide entry points, Nix-shell commands, runnable example coverage, and current guarded-command publication status; label the 0.15 record/edition guides as historical migrations.
* **Update**: Correct the queue cohort and partitioned polling cutover, qualify framework SQL names, distinguish candidate language status from package publication, and document published owner inspection applications.
* **Update**: Record HTTP operational package availability in the 0.22.0.0 release cohort.

## 2026-10-26
* **Update**: Qualify structural enum equality using total bindings, exact models, wire expectations, and replay (Plan 322).
* **Update**: Clarify that discovery encodes each response on demand within the ordinary resource limits.
* **Update**: Document adjacent aggregate and manager discovery JSON, mounting, aliases and unknown timer configuration.

## 2026-10-25
* **Update**: Document parsed mutation origins, JSON confirmation, bounded delivery and fresh feed retirement behavior.

## 2026-10-21
* **Addition**: Add DOC-31 for socket feeds, shared driver lifecycle, paired polls, overflow recovery and timer workload limits.
* **Update**: Explain mounting the fulfillment manager inspector, explicit provenance capture and the manager/timer CLI reads.
* **Update**: Explain source-reporting aggregate inspection through explicit descriptors while ordinary hydration retains its existing result path.

## 2026-10-20
* **Addition**: DOC-32 documents one-port composition, public owner applications and shared inspection admission.
* **Update**: Document header presentation limits and fresh observation/schema checks on repeated reads.
* **Update**: Document explicit size failures for workflow continuation and exceptional-key work.
* **Addition**: Document bounded HTTP operations and dedicated inspection pools.

## 2026-10-13
* **Update**: Explain whole-service execution of initial-hole behavior witnesses.

## 2026-10-12
* **Update**: Record completed guarded catalog implementation and owner-directed performance deferral without claiming calibrated throughput or latency.
* **Update**: Link the guarded catalog command adoption guide
* **Update**: Add the guarded catalog command adoption recipe and callback boundary.

## 2026-10-11
* **Update**: Default query models to async delivery, add a post-commit read-your-write response example, and clarify invariant-only inline work and store-wide append costs throughout the guides.

## 2026-09-28
* **Update**: Drop Languages 1–4 guidance: remove the version-2 to version-3 ID migration, the language-4 to 5 preamble note, and version-1/version-2 Hole distinctions, and describe Language 5 as the stable contract with Languages 1–4 deprecated.

## 2026-09-20
* **Addition**: DOC-28 documents the public clean-scaffold path for candidate checked mappings, total binding and file-ownership obligations, generated process-reaction use, application-owned workflow codecs, and reader-first rollout.
* **Update**: Evolution And Replayability adds the four independent checked-mapping release gates, reader-before-writer rollout, and forward-only recovery after incompatible writes; Durable Workflows makes explicit that a step rename creates a new durable action and adds isolated retained-result adoption guidance.

## 2026-09-19
* **Update**: Brownfield Migration And Transducer Modeling and Choosing Keiro DSL use ADR-22's sidecar names, scaffold ledger and Cabal fragment, in place of the retired "scaffold record" and "scaffold manifest" (TERM-22, TERM-26).
* **Update**: Evolution And Replayability documents the cross-build retained-history report, independent evidence inventory, `just replay-compatibility` gate, and the high-water-mark limit of finite evidence.

## 2026-09-18
* **Update**: Integration Events With Kafka corrects the delegated-intake sample to handle `DelegatedCommandError` and documents replay-safe derived producer message IDs, enqueue outcomes, and the ADR-42 cutover.
* **Update**: Work Queues documents the required five-field `Job` with `jobOrdering` validation, `FifoHeads` per-group guarantees and version requirements, and archive-then-purge DLQ operations.
* **Update**: Project Read Models ties the deprecated `Eventual`/`EntireLog` fields to retirement of the frozen Language 4 generator.
* **Update**: Process Managers And Timers adds `Keiro.Timer.cancelTimerTx` for hand-written managers that cancel a timer atomically with an append.
* **Update**: Coordinating Incident Response notes that an accepted-only `FollowCancel` can retire the escalation timer on acknowledgement while the aggregate guard still handles late firings.
* **Update**: Order Fulfillment Overview corrects the Jitsurei example test count to twenty-five.
* **Update**: Evolution And Replayability fixes the plan 224/225 links and adds 0.17 gates for producer name/source/messageIdPrefix identity, reaction dispatch/timer/version identity, delegated-intake idempotence, and fifo-heads ordering changes.
* **Update**: Choosing keiro-dsl scopes `ProcessHoles` to Languages 1–5, describes the candidate Language 6 decoder-only reaction hole and structural nominal features, and explains what opting into candidate Language 6 means.
* **Update**: Brownfield Migration adds a candidate Language 6 section on keeping domain IDs and enums inside structural shapes, keyed maps, declared contract IDs, and the `Optional DeclaredId` wrapper.
* **Update**: The Guarantee Ledger replaces stale evolution-guide line-number citations with heading links.
* **Update**: Guides README lists the four previously unlisted guides and refreshes descriptions for reactions, deterministic producer IDs, the delegated inbox, `FifoHeads`, and candidate Language 6.

## 2026-09-16
* **Update**: Add generated Language 6 timer-free and multi-reaction escalation examples with the decoder-Hole and late-fire boundaries.

## 2026-09-15
* **Update**: Add Kafka consumer guidance for candidate Language-6 delegated intake and downstream command receipts.

## 2026-09-14
* **Update**: Add handwritten reaction once/worker guidance, transaction and replay semantics, timer limits, and identity cutover steps.

## 2026-08-26
* **Addition**: Adopt the shared user-documentation profile for the Keiro guides and assign stable document handles.
