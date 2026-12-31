# Bundle Update Log

## 2026-12-31

* **Completion**: Close IR-79 under Plan 383 with compiled service evidence for explicit acceptance, strict comparisons and unchanged upgrades.

* **Addition**: IR-79 requests a compact report and an explicit acceptance step for changed conformance facts, after one new aggregate changed 416 expectation rows in Daidokoro.

## 2026-12-28

* **Completion**: Close IR-76 with the transaction and collector race evidence from Plan 372.


* **Completion**: Close IR-78 under Plan 371 with guarded delivery, receipt recovery and timer race evidence.

* **Completion**: IR-75 completed under Plan 370 with one bounded workflow read per batch.

## 2026-12-27

* **Complete**: IR-77 now has PostgreSQL evidence for rotation, contention and receipt recovery in Plan 369.


* **Review**: Verified the point-read cost for IR-75 against PostgreSQL and linked [Plan 370](../plans/370-read-current-workflow-headers-and-selected-steps-in-one-bounded-batch.md). The request remains proposed.


* **Review**: Verified IR-78 against the runtime and PostgreSQL tests and linked [Plan 371](../plans/371-resolve-a-pending-awakeable-under-its-reviewed-workflow-guard.md). The request remains proposed.


* **Review**: Verified IR-76 with two PostgreSQL sessions and linked [Plan 372](../plans/372-guard-application-transactions-against-workflow-generation-changes.md). The request remains proposed.


* **Review**: Verified IR-77 against PostgreSQL and linked [Plan 369](../plans/369-cancel-only-the-reviewed-workflow-generation.md). The request remains proposed.


* **Addition**: IR-78 proposes to resolve a pending awakeable under its reviewed workflow guard for Shikigami.

* **Addition**: IR-77 proposes to cancel only the reviewed workflow generation for Shikigami.

* **Addition**: IR-76 proposes to guard application transactions against workflow generation changes for Shikigami.

* **Addition**: IR-75 proposes to read current workflow headers and selected steps in one bounded batch for Shikigami.

## 2026-12-25
* **Addition**: IR-74 requests a bounded aggregate show that folds through a caller-supplied stream version, with typed refusals for a bound that has no settled state, for the keiro-ui aggregate browser.

## 2026-12-21

* **Completion**: IR-73 completed on master under ExecPlan 367: a `natural-arithmetic` clause, checked `+` and `-` on opted-in wrappers, and `as Type(...)`, with generated execution, replay and solver checks. Unreleased.

## 2026-12-18

* **Review**: Reviewed IR-73 and linked Plan 367 for checked Natural wrapper writes. The request remains proposed.

* **Addition**: IR-73 requests direct, type-checked arithmetic on Natural wrappers in aggregate writes, with generated execution and replay checks.

## 2026-12-16
* **Addition**: IR-72 requests an intake whose topics and accepted event types are bound at run time, after Kawa moved its Kafka topics into a table and had to remove its intake from the checked workspace and keep the inbox policy by hand.

## 2026-12-12

* **Completion**: Complete IR-40 and IR-34; both shipped with stable Language 6 in keiro-dsl 0.27.0.0, and the request-metadata validation that held IR-34 open now passes. IR-5 is superseded by ADR-49, because one language leaves no upgrade edge; plan 296 is superseded with it.

## 2026-12-09

* **Metadata**: Backfilled generated provenance on 63 requests using the timestamp from each first committed document. Eighteen requests identify their author in a self-review, including six that identify only Codex. The other 45 use the creation commit’s Git author.

## 2026-12-08

* **Completion**: Complete IR-71 on master for 0.28.0.0 with the requested 0.26.x backport declined.

## 2026-12-06

* **Addition**: IR-71 requests that outbox claims and head-of-line checks order rows by an enqueue sequence instead of (created_at, outbox_id), after Meibo's 42-event backlog reached the Labs meibo.v1 topic in SHA-256 outbox-id order, with eight keys out of order.

## 2026-12-03

* **Completion**: IR-61 completed under ExecPlan 350. The replay-impact report still covers aggregate logs, store-backed helpers retain Store, and cross-repository diff --since runs per unit. The topology consumer handoff is mori://shinzui/keiro-ui/plans/31-show-workflow-fragments-and-extension-points-from-service-topology-schema-3.


* **Update**: IR-61 entered implementation under ExecPlan 350 with the durable workflow benchmark reference.


* **Validation**: Pinned-profile OKF validation passes all 70 concepts. Native Mori validation reports 63 findings, down from 87: every remaining one is a pre-existing missing generated provenance field, which this audit does not invent.


* **Metadata**: Added completedAt to 23 completed requests from the commit that recorded each completion: c0d10a78 for IR-1, IR-2, IR-4, IR-6, IR-11 to IR-14, IR-16 and IR-18 to IR-20; 78da1d1a IR-9; 8d1cd74a IR-15; 3513cf1e IR-23 and IR-24; 3837e1ea IR-32; 240e7203 IR-35 and IR-36; 987f8f92 IR-39; e8277410 IR-62; e7221bbf IR-63; 99a6b8b3 IR-65. IR-17 records supersededBy mori://shinzui/keiki/okf/improvement-requests/concepts/IR-5, which its supersession evidence names. IR-64 and IR-65 record that they shipped in the 0.26.0.0 release.


* **Plan links**: IR-61 links its implementation plan 350 and stays proposed: no milestone has started and no acceptance is recorded. IR-62 links MasterPlan 48 (children 338 and 339) and IR-63 links plan 341, as their Status sections already stated.


* **Status audit**: Reconciled all 70 requests against owner plans, current source and the 0.21.0.0–0.26.0.0 release tags. No lifecycle status changed. IR-5, IR-47 (plans 296, 348 unstarted), IR-7 (plan 232 baseline still deferred), IR-10 (plan 271 evaluation open), IR-33, IR-34, IR-40, IR-49 and IR-68 (plan 353 at 1/3) keep their statuses; IR-66, IR-67, IR-69 and IR-70 have no plan or implementation.


* **Addition**: IR-70 requests that behavior coverage prove a command cell total when its guards form a nested partition, after Kawa's three-guard Source cells reported 12 passing witnesses as unverified.
* **Addition**: IR-69 requests generated producer drafts, catalog writers, scoped rebuilds and dispatch over an application-owned SQL fact source, after Kawa's intake and projection slices both needed adapters for its SQL ledger.
* **Update**: IR-68 in progress: plan 353's first milestone executed the premise in a compiled suite; Keiki reports the enum pair and five other shapes that check passes, and proves the Bool pair; the check diagnostic is not implemented.

## 2026-12-02

* **Update**: IR-68 accepted after source validation in Keiro and Keiki; plan 353 plans a check warning for every same-event guarded pair Keiki cannot prove disjoint, starting with a compiled characterization.
* **Addition**: IR-68 requests that strict check and Keiki validation agree on a same-event guarded pair separated only by a DSL-declared enum register, after Keiei's check passed and its generated aggregate failed with an inversion ambiguity.

## 2026-11-28

* **Addition**: IR-67 requests wire-aware classification of total nominal event field refinements after Keiei reproduced a v1 compatibility refusal with byte-identical old and new codecs.

## 2026-11-25
* **Update**: IR-66 is rescoped from an opaque checked representation to a package-internal visibility rule for consumer ID bindings, with a scaffolder check and a corrected exactness note. Kotei already follows the rule; the representation change is deferred.
* **Addition**: IR-66 requests an opaque checked TypeID representation for consumer bindings, following Danwa’s construction-boundary fix.

## 2026-11-19
* **Update**: IR-47 is tracked by ExecPlan 348 together with BUG-13. The unexplained overshoot is explained: lock_timeout restarts per lock wait, and only the statement_timeout leaked by the promotion-lock helper held the attempt to its deadline. Status remains accepted until the plan is implemented.

## 2026-11-18

* **Completion**: IR-65 completed under ExecPlan 344: Keiro.Inbox.Delegated.delegatedDomainCommand acknowledges a replay-stable typed no-op with a completed inbox row under the reserved marker-scoped key, rechecks the marker after a no-op or rejection, never acknowledges rejections, and is proved through a generated delegated intake in keiro-dsl-conformance-intake-delegated-noop.

* **Update**: IR-64 completed by ExecPlan 345: Optional contract fields and `discriminator from envelope` in candidate Language 6, with `decodeJsonIntegrationEventWith` in keiro-core (ADR-65). Ships in the next keiro-dsl and keiro-core release.


* **Update**: IR-64 in progress under ExecPlan 345, which adds `Optional <scalar>` contract fields and `discriminator from envelope` to candidate Language 6.


* **Addition**: IR-64 filed from mori://tan/agent-reputation-service: optional contract fields and contracts without a body discriminator, so a Keiro service can mirror an event owned by another producer instead of hand-writing its payload decoder.

* **Addition**: IR-65 filed from mori://tan/agent-reputation-service: let delegated intake acknowledge a command that returned a typed no-op, since table mode can't run a Keiro command and delegated mode refuses commands that append no event.

* **Update**: IR-65 accepted and linked to ExecPlan 344, which adds a `delegatedDomainCommand` adapter that records a completed inbox row as the receipt for a typed no-op.

## 2026-11-17

* **Completion**: IR-63 completed under ExecPlan 341: candidate Language 6 input sources (from intake … event …), InputSourceUnresolvedIntake and InputSourceEventNotAccepted, the feeds relation under keiro-dsl/service-topology/2, and an in-repository byte-identity proof replacing the jitsurei criterion.

* **Completion**: IR-62 completed under ExecPlans 338 and 339: keiro-dsl topology emits keiro-dsl/service-topology/1 with the projection catalog, scaffold --topology-out, topology --check, DOC-35 and a gated JSON Schema; contract differences from the draft recorded in the request.

## 2026-11-16
* **Request**: IR-62 proposed from `mori://shinzui/mori`: add `keiro-dsl topology` emitting a byte-stable `keiro-dsl/service-topology/1` document (nodes, node-to-node edges, member digests), with `scaffold --topology-out` and a freshness check for service gates.
* **Request**: IR-63 proposed from `mori://shinzui/mori`: let a process or router input declare the intake that feeds it, check that the intake accepts the events the input is built from, and expose the link as a service-topology edge.
* **Request**: IR-61 proposed from `mori://shinzui/shikigami`: declare workflow fragments from separate packages, so the labels a separately built package journals inside a host workflow are visible to check, diff and replay-impact, with a store-free recording interpreter for label inventories.

## 2026-11-05
* **Update**: IR-59 completed: Jitsurei category lookup, explicit durable-input metadata and bounded CLI/HTTP pass 956 examples; focused allocation evidence retained (plan 324).
* **Update**: IR-59 accepted: implementing category-consumer lookup under plan 324 with user-scoped verification.
* **Completion**: IR-58 completed under ExecPlan 325: exact status counts, Jitsurei parity, retained million-row and final paired runtime evidence, all six benchmark guards passing, no schema changes.
* **Update**: IR-58: user approved planner-selected scans with no schema changes; library/CLI/HTTP and Jitsurei parity pass, runtime evidence pending (plan 325).
* **Update**: IR-58 implementation started under ExecPlan 325: retain exact-count prototype and million-row feasibility evidence; index-backed acceptance and transport/runtime measurements remain open.
* **Completion**: IR-57 completed under ExecPlan 327: feeding\_subscriptions beside the frozen status row, with paired SQL and fifty-trial writer evidence including fixed idle replication and reported uncertainty.

## 2026-11-04
* **Update**: IR-57 accepted under ExecPlan 327: sorted feeding\_subscriptions beside the unchanged v1 relation; corrected jitsurei subscription identity.
* **Completion**: IR-55 completed under ExecPlan 328: jitsurei-ops-http, Jitsurei.Ops, the host recipe, and the HTTP hook-route guide.
* **Update**: IR-55 accepted under ExecPlan 328: jitsurei-ops-http serves jitsurei's full AppHooks through an exported keiro-ops-http host.
* **Status audit**: Reconciled all 60 requests against owner plans, the current source,
retained acceptance evidence and the 0.22/0.23 publication records. Existing local
plan links and Markdown file targets resolve. No implementation plan was created.
* **Completion**: IR-26 through IR-31 are completed. MasterPlan 45's six implementation
children and integrated interference evidence are complete; release commit `fb6e3cff`
shipped Keiro 0.22.0.0 after the accepted `b2be482b` gate. Plan 326's published consumer
builds exact-version released packages and serves a healthy composed `/keiro/health`
response with no schema drift. The 0.23.0.0 consumer proof in `e643c696` repeats it.
Added completion timestamps for this reconciliation and resolutions pointing to the
retained evidence. Plan 303's older unchecked release milestones lag those records.
* **Status correction**: IR-34 is in-progress: Plan 267's mapped-register feature and
repository qualification are implemented, but its explicit native metadata acceptance
gate remains open. IR-33 is in-progress with its structural scope delivered and the
semantic engine deferred; this replaces the native validator's unsupported `implemented`
lifecycle value. Plans 265/266 retain their completed structural scope.
* **Plan links**: IR-58 is accepted under Plan 325, with all three implementation milestones
open. IR-59 links Plan 324 and stays proposed, as that plan explicitly directs until
acceptance. Added release-proof Plan 326 to IR-26 through IR-31 and the respective
hardening plans 317, 318 and 319 to IR-30, IR-27 and IR-29.
* **Publication correction**: IR-54, IR-56 and IR-60 retain their implementation-completed
dispositions and now acknowledge inclusion in the published 0.22.0.0 package set.
Originating-consumer adoption remains separate. IR-54's parser follow-up Plan 313 is
complete; its earlier skeleton description was stale.
* **Unchanged gates**: IR-7 still awaits Plan 232's generation baseline and regression
wiring. IR-40 still awaits supported-language delivery and originating-consumer replay
evidence. IR-49 still lacks its full competing-count startup/external rerun evidence,
although its upstream owner plan and downstream implementation are complete. IR-47 is
accepted without an implementing plan. IR-55 and IR-57 remain proposed without one.
Other proposed, completed and superseded dispositions retain their recorded scope.
* **Consistency**: Corrected stale pending/unreleased prose in IR-20, IR-35, IR-36,
IR-50 and IR-53; retained the dated pre-release evidence and existing completion scope.
* **Review**: Added bounded status-and-plan-link audit records for IR-55 through IR-60,
which lacked the pinned profile's recommended reviews. Historical reviews, authorship,
and completion timestamps were preserved; runtime test suites were not rerun.
* **Validation**: In Nix, strict pinned-profile OKF validation passes all 60 concepts;
all 165 local Markdown targets and 97 structured plan targets resolve, every lifecycle
value is supported, and `git diff --check` passes. Native Mori validation still reports
79 pre-existing metadata findings: 58 missing `generated`, 20 missing historical
`completedAt`, and one missing `supersededBy`. These remain separate from the passing
pinned profile and IR-34's open native acceptance gate.

## 2026-10-26
* **Update**: Complete IR-60 implementation and repository qualification under Plan 322; publication and downstream adoption remain separate.
* **Update**: Record IR-60 implementation evidence and pending final repository qualification (Plan 322).
* **Completion**: IR-56 completed under ExecPlan 323: metadata-only discovery, 919 focused examples, retention and the full release gate pass. The user accepts the observed approximately 0.009% allocation overhead and timing results without supported regressions; the final cohort meets the revised criteria, with original evidence retained. Publication remains separate.
* **Update**: IR-56 accepted and linked to ExecPlan 323; implementation and no-regression performance acceptance remain pending.
* **Update**: IR-60 accepted and linked to ExecPlan 322; implementation and release qualification remain pending.

## 2026-10-25
* **Addition**: IR-60 requests exact equality guards for mapped structural enums; Kotei continues with its checked native-enum adapter until upstream support is released.

## 2026-10-21
* **Addition**: IR-59 requests the categories each projection consumes, filed by the keiro runtime console.
* **Addition**: IR-58 requests workflow instance counts by status class, filed by the keiro runtime console.
* **Addition**: IR-57 requests the feeding subscription on projection status rows, filed by the keiro runtime console.
* **Addition**: IR-56 requests a pm types read listing the mounted process managers, filed by the keiro runtime console.
* **Addition**: IR-55 requests a runnable inspection host that mounts jitsurei's aggregate and process-manager hooks, filed by the keiro runtime console.
* **Update**: Record IR-27 local feed implementation and 37 passing HTTP cases while composition, interference and release remain open.
* **Update**: Record IR-29 local manager, timer and shard implementation evidence while integrated performance and release work remain open.
* **Update**: IR-28 records aggregate read implementation, specialized ordinary hydration and focused state/page evidence; release completion remains open.

## 2026-10-20
* **Update**: IR-31 records implemented prefix composition and real owner protocol checks; release remains open.
* **Update**: Record IR-30 guarded paging evidence and the remaining performance/publication gates.
* **Implementation**: IR-30 implements workflow pages, JSON, CLI and HTTP routes; performance and release gates remain open.
* **Implementation**: IR-26 begins the bounded HTTP transport with parser-derived routes and fail-closed schema verification.

## 2026-10-14
* **Update**: Record implemented candidate mapped construction and executable proof under plan 267; all repository recipe gates pass; acceptance remains pending 73 existing native Mori request-metadata errors in other requests.
* **Completion**: IR-50 completed under ExecPlan 314 in 3cd98914: own-revision removal classification, complete CLI reports, ten focused regressions, all 58 DSL suites, and clean corpus/documentation gates pass.
* **Status audit**: Reviewed all 54 requests against the current tree at `a0c82a42`,
their implementation-plan progress, release tags and Hackage metadata, and retained
consumer evidence. IR-42 through IR-46 move from in-progress to completed: MasterPlan 44
records the coherent Keiro 0.18.0.0 release and the reader-first production rollout in
`mori://shinzui/rei/plans/241-adopt-checked-keiro-value-mappings-with-a-reader-first-rollout`.
Its final twin-clone comparison at high-water 42,667 selected 11,152 streams with identical
reports, zero unexpected failures, and zero rejected checked values. Completion timestamps
record this reconciliation; the release and rollout occurred in September.
* **Status correction**: IR-5 is accepted under the revised, unstarted Plan 296, which plans
a checked Language 5 → 6 upgrade recipe and Mori inventory rather than an upgrade engine.
IR-49 is in-progress: commit `2c3a5389`, included in Keiro 0.20.0.0, rejects shard-count
mismatches before inserting rows and has a passing no-write regression. Its full
competing-count startup acceptance and external scenario rerun are not recorded.
* **Plan links**: Added structured links for IR-5 (296 and its prerequisite/retirement
context), IR-16 (310), IR-18 (309), IR-26 through IR-31 (release closeout 303),
IR-40 (288 and 304), IR-42 through IR-46 (MasterPlan 44), and IR-48 (related upgrade
and retirement plans, with no linter implementation). IR-49 links its actual owner,
`mori://shinzui/kiroku/plans/85-release-the-subscription-hardening-cohort-and-coordinate-downstream-adoption`.
IR-50 links the new working-tree Plan 314 skeleton and remains proposed; IR-54 links
the new Plan 313 parser follow-up skeleton without reopening its accepted completed scope.
* **Unchanged gates**: IR-7 still awaits Plan 232's committed generation baseline and
regression wiring. IR-26 through IR-31 and IR-34 remain accepted with implementation
milestones open; IR-40 remains in-progress with supported-language and originating-consumer
acceptance open. IR-33 retains the bundle's existing implemented status for the completed
accepted structural scope, with its semantic engine explicitly deferred. IR-53 and IR-54
remain completed under their recorded accepted scopes. Other proposed, completed, and
superseded dispositions have no contradictory implementation evidence in this audit.
* **Update**: IR-54 completed under ExecPlan 312: candidate Language 6 scalar lists, strict array codecs, identity refusal, admission-aware evolution, and compiled conformance pass all repository gates; release handoff remains separately tracked.
* **Update**: IR-54 implementation started under ExecPlan 312.

## 2026-10-13
* **Planning**: IR-54 accepted and planned as ExecPlan 312: List of an admitted scalar in contract fields (RES-18 Option B), gated on candidate Language 6, lowered to a Haskell list and an ordered JSON array with strict per-element admission, refused as outbox or dedupe identity, and classified by diff as public contract evolution.

## 2026-10-12
* **Update**: Complete the guarded catalog request with the delivered API and passing correctness checks; defer exhaustive performance validation at owner direction.
* **Update**: IR-53 retains an interrupted two-pair continuation after competing workloads start; five evidence-reporting tests pass and the 190-comparison completeness gate keeps performance acceptance open.
* **Update**: IR-53 retains two fixed-budget runs and CPU/allocation diagnostics; six ordinary cases pass in the repeat, but throughput fails in the seventh. Performance acceptance remains open pending an idle/isolated runner.
* **Update**: Record the final 754-example correctness suite and retained performance diagnostics
* **Update**: Record the implemented guarded runner and expanded PostgreSQL correctness evidence; performance and adoption remain pending

## 2026-10-11
* **Update**: Refine IR-53 to separate synchronous identity authority from async rich views; require paused-worker, independent-fence, and post-commit freshness evidence in ExecPlan 306.
* **Planning**: IR-53 accepted for planning under ExecPlan 306: scope the opt-in guard to synchronous catalog commands, validate fences and serving bindings before the guard, and require same-database concurrency proofs and mixed-workload benchmarks for the global append lock cost. Implementation, publication, and downstream adoption remain separate work.
* **Addition**: IR-53 proposes atomic consumer-owned relational preconditions for catalog domain commands, raised from mori://shinzui/rei/plans/249-expose-categories-and-custom-properties-with-shared-typed-assignment-semantics. Owner evaluation must precede implementation; no package or release change is authorized.

## 2026-10-07
* **Addition**: IR-54 requests list fields in integration contracts (`List <declared id | typeid | text | int>`), lowered to a Haskell list and a JSON array by the generated codec and governed by diff as public contract evolution, because a contract today admits only four scalar types while private events carry `List`; raised from mori://tan/notification-render-service, whose change signal must name every template one event touched and is hand-writing its codec meanwhile.

## 2026-10-01
* **Addition**: IR-52 requests that Keiro populate Kiroku's typed correlationId and causationId on every appended event and every process-manager-dispatched command, seeded from a caller-supplied correlation id, because the codec writes both as Nothing today; raised from mori://shinzui/shoko for migration and keiro-native verification (RES-1).

## 2026-09-30
* **Update**: IR-26 through IR-30 are coordinated by MasterPlan 45, which adopts plans 274 through 278, settles their shared artifacts (cursor codec, pending-timer read, hydration source, kiroku-store 0.10.0.0 listing gate, migration and handle allocation), and adds the release plan 303 that will complete them.
* **Planning**: IR-31 is planned as ExecPlan 302 (the composition module Keiro.Ops.Http.Compose in keiro-ops-http, stable prefixes keiro/kiroku/shibuya/pgmq, CORS once, prefix routing only) under MasterPlan 45.

## 2026-09-27
* **Addition**: IR-51 requests an explicit timer fire outcome and a terminal state for a fire that completed without an event, because Maybe EventId's Nothing silently requeues a finished fire forever; raised from mori://shinzui/rei, where 134 reminder and dormancy timers were stuck firing.

## 2026-09-24
* **Addition**: IR-50 requests that keiro-dsl diff classify the removal of a command together with its emitted event and target state instead of failing fold output resolution; raised from mori://tan/notification-hub plan 81.
* **Added**: Proposed atomic rejection of sharded subscription count mismatches after external reproduction.

## 2026-09-22
* **Revision**: IR-48 is narrowed to Language 5 and Language 6 sources because Languages 1–4 are
being retired. The legacy-unversioned and compatibility-only advisory class and acceptance item 2
are withdrawn. Sources outside 5–6 are refused, not linted. A `definite` rule is required only
when a real Language 5 → 6 instance exists. Preamble upgrades are covered by Plan 296's
check-and-diff recipe.
* **Addition**: IR-48 requests version-aware, read-only modernization linting for Keiro DSL. It
separates provable replacements from consumer-evidence candidates and blockers, reports stable
source-located diagnostics against an explicit target language, and leaves source rewriting to
IR-5.

## 2026-09-21
* **Addition**: IR-47 requests that the versioned-cutover lock budget be bounded to its guarded statements. Migration 0029 applies it transaction-locally and never restores it, so the rest of the promotion transaction — including the table renames and external read reconciliation — inherits a statement timeout sized for acquiring a lock. A first fix (migration 0033) was reverted: it makes VersionedRebuildSpec's two-contended-relation bound fail 5/5 at \~0.779s against a shared 500ms deadline, and the \~280ms overshoot is unexplained.

## 2026-09-20
* **Implementation**: IR-42 through IR-46 move to in-progress after Plans 290–294 and Plan 295's integrated repository replay evidence land. Package/language publication eligibility is recorded separately; adoption by `mori://shinzui/rei` remains pending real retained-history capture, so none is marked completed.

## 2026-09-19
* **Addition**: IR-42 requests named bare-container structural mappings with unchanged wire shapes.
* **Addition**: IR-43 requests calendar-day scalars with explicit date codec semantics.
* **Addition**: IR-44 requests structural set mappings with explicit ordering and duplicate policy.
* **Addition**: IR-45 requests a separate, compatibility-visible refined scalar contract.
* **Addition**: IR-46 requests explicit legacy ID admission domains while preserving the v7 default.
* **Status**: IR-41 completed: docs/terminology publishes 27 TERM-N terms under okf-profiles v0.17.0's documentation.terminology profile, gated by just terminology-validate; the request's sidecar/slot-ledger premise was corrected to ADR-22's actual renames.

## 2026-09-18
* **Addition**: IR-41 requests publishing keiro's controlled vocabulary as a docs/terminology catalog under the shared documentation.terminology profile, hard-depending on okf-profiles IR-6 (requested by mori plan 268).

## 2026-09-17
* **Implementation**: ExecPlan 288 Milestone 1 adds generated and consumer-bound nominal enums
as structural leaves with declared-spelling codecs, constructor defaults, coverage, fold identity,
and nested diff contexts, delivering IR-1's deferred nested-enum composition under candidate Language 6.
* **Implementation**: Record repository implementation complete while supported Language 6 publication and consumer adoption/replay evidence remain pending.
* **Status**: Implementation began under ExecPlan 287 after reproducing the nested nominal resolver failure.

## 2026-09-16
* **Accepted**: IR-40 accepted after in-repository validation and linked to ExecPlan 287, which
adds nominal leaves to the structural type graph under candidate Language 6.
* **Review**: IR-40 records a Claude Code technical-accuracy review at Keiro `3da4d437`: the
`MappedUnresolvedName` reproduction, the `mapped nominal` boundary, the Optional-opaque
rejection, and the `CoverageOpaqueSurface` escalation all reproduce with keiro-dsl 0.16.0.0.
* **Addition**: IR-40 requests checked nominal TypeID references inside structural records, unions, and containers, preserving identity, codecs, coverage, and compatibility without an opaque workaround.
* **Completed**: Close IR-39 after Plans 279 and 273 deliver the reaction runtime, Language 6 checking and generation, conformance, evolution gates, and documentation.
* **Review**: Refresh every request against Keiro `708aa215`. All 39 now carry the
profile-recommended `reviews` field; the 11 that lacked one (IR-22, IR-26 through IR-32, IR-37,
IR-38, IR-39) were reviewed for the first time and the other 28 gained a current record.
Every `plan`/`relatedPlans` link resolves and every status matches its plan's progress: the
completed requests link fully checked plans, IR-7 matches plan 232's single open item, IR-33
matches plans 265 and 266 with the semantic engine still deferred, and IR-26 through IR-31 and
IR-34 match plans 267 and 274 through 278, none of which has started. IR-39's closure was
in-flight when this refresh began and completed during it, when plan 273 closed M6 at commit
`987f8f92`. No status changed by this refresh.
* **Revision**: IR-5 corrected a stale CLI enumeration — `keiro-dsl` offers `parse`, `pretty`,
`check`, `inspect`, `behavior-obligations`, `scaffold`, `diff`, and `new`, not four commands — and
now names `scaffold --apply-name-migrations` and `--apply-generated-haskell-edition` to say why
generated-Haskell migration does not overlap `.keiro` source rewriting; the request stands
unimplemented. IR-38 gained a re-confirmation anchor at `708aa215` naming commits `3cdbe90a` and
`844d3062`, which changed the outbox modules after its originally inspected commit without
touching any behavior it cites. IR-34 pinned its reproduction to the `keiro-dsl` 0.14.0.0 it was
reviewed against and re-confirmed the gap at the current 0.16.0.0 release. IR-37's anchor was
re-verified as still exact: neither cited module has changed since commit `250d3007`.

## 2026-09-15
* **Implemented**: Implemented the accepted structural scope of Plans 265 and 266; semantic guard proofs remain deferred in the IR-33 review.
* **Update**: Audit non-completed request statuses against their plans and the current tree. No
accepted request is complete: plans 265–267 and 274–278 have not started implementation, and
IR-7 still awaits plan 232's committed generation baseline and `bench-regression` wiring. IR-39
moves to in-progress because its runtime prerequisite plan 279 shipped (closed at `edd142c1`)
and plan 273's M0 accepted it; the DSL milestones M1–M6 remain pending. IR-31 moves to accepted,
matching ADR-40's disposition; it has no ExecPlan yet and follows plan 276.
* **Revision**: IR-5's status no longer waits on plan 160, which is complete; it stays proposed
with no implementing plan. IR-25 gains a retargeting note: Language 5 is stable, so the request
now targets the candidate Language 6. IR-8, IR-10, IR-37, and IR-38 remain proposed with no
change; nothing on the current tree addresses them.

## 2026-09-11
* **Completed**: Close IR-3: plan 165's terminal outbox rejection outcome shipped in Keiro
0.14.0.0 (implementation commit c237424a is in the `keiro-0.14.0.0` tag; Hackage lists the
release). Close IR-22: all five MasterPlan 41 child plans are complete and shipped in Keiro
0.12.0.0.
* **Update**: Reconcile request status and plan links with the plans that already exist. IR-7 is
in-progress (plans 231 and 232; only the DSL generation baseline and its `bench-regression`
wiring remain). IR-26..IR-30, IR-33, IR-34, and IR-39 are accepted and linked to ExecPlans 276,
277, 278, 274, 275, 265/266, 267, and 273/279 respectively, none of which has started
implementation. IR-10 links evaluation plan 271 and stays proposed until that plan decides
whether to proceed. IR-35 and IR-36 gain their missing links to plans 270 and 272.

## 2026-09-10
* **Completed**: Close IR-32: ADR-40 records the inspection-surface boundary (state browsing and
safe operator actions over supported library APIs in opt-in sister packages; metrics and traces
stay in OpenTelemetry) and disposes of IR-26..IR-31's premise; `docs/why-keiro.md` §5.6, ADR-28,
the operations runbook, and CAP-16 point at it.
* **Planning**: IR-28: record ExecPlan 278 (source-reporting hydration reused for inspection, application-owned display encoding, database-clock snapshot health, listing via kiroku plan 88's prefix-filtered listStreams once released, keiro-ops aggregate commands as the IR-26 endpoint substrate); status remains proposed.
* **Planning**: IR-27: record ExecPlan 277 (feeds as diffed re-reads over supported reads driven by Keiro.Wake with a bounded fallback, a new `findPendingTimers` library read, `timer pending list` and `projection status` keiro-ops commands as the paired poll routes through plan 276, the `/ws` protocol with sequence and trigger fields, and the killed-LISTEN degradation proof); status remains proposed.
* **Update**: IR-26: record ExecPlan 276, which plans the `keiro-ops-http` sister package
(mechanical read/write split over `isMutation`, preview/confirm mutations disabled by
default, whole-surface schema-drift refusal, allowlist CORS); retain proposed status
pending implementation and release evidence.
* **Planning**: IR-30's library half (cursor-paged workflow reads, status vocabulary, cursor contract, JSON rendering, keiro-ops adoption) is specified by plan 275; endpoint exposure stays with the IR-26 sister package.
* **Update**: IR-29: record ExecPlan 274 (provenance metadata on manager appends, kiroku listing primitive via kiroku IR-8, keiro-ops commands as the IR-26 endpoint substrate); status remains proposed.
* **Addition**: IR-39 requests multiple typed and conditional process reactions,
optional and multiple timers, and executable generated coordination behavior.
It includes explicit state-decision authority, dispatch/timer identity evolution,
and honest custom-hole coverage requirements.

## 2026-09-09
* **Revision**: Rewrite IR-37 around native read-model query consistency across
rebuild lifecycle transitions. Separate dead outbox recovery into IR-38. Both
requests use Keiro API/state terminology; consumer context is provenance only.
* **Addition**: IR-37 requests owner investigation of Koyomi's directory-read
consistency during rebuilds and selected terminal delivery recovery. Existing
API guidance may resolve either need. The reverted implementation is not proposed;
any confirmed runtime gap requires focused correctness and performance evidence.

## 2026-09-08
* **Completed**: IR-35 and IR-36 are delivered in Keiro 0.16.0.0. Verified Hackage and upstream
package tags, Kioku public-API recovery/CLI/migration acceptance, and the corrected Rei
background-deferral and foreground-resume regression. Consumer package release/deployment
remains separate from the completed Keiro capabilities.
* **Implementation**: Record IR-36 guarded timer resume implementation; release and downstream acceptance remain pending.
* **Update**: IR-35: record plan 270 public API and 19 passing timer cases; retain proposed status pending coordinated release and downstream adoption.
* **Addition**: IR-35 requests public reason-bearing dead timer reads and filtered listings;
IR-36 requests atomic guarded dead-to-firing claims with concurrency, attempt-accounting,
and crash-recovery guarantees. Both originate from
`mori://shinzui/kioku/plans/41-configure-all-kioku-ai-features-through-baikai-and-honor-host-execution-policy`
and require a released public API before Kioku can complete authorized deferred listing/resume
and Rei foreground acceptance.

## 2026-08-21
* **Review**: Approve IR-33 with a narrowed scope after validating Plans 265 and 266 against Keiro
master at ad0c04da and Mori's committed domain sources. The 39 findings have one cause:
guardTighteningDiff pairs each candidate live transition with the first baseline sibling, and Mori
declares a no-op branch before each emitting branch; the count of second-and-later live siblings is
exactly 39. Accepted: exact multiset family cancellation shared with replay impact, no-emit
exclusion, outcome-free twins, AggGuardRelationUnknown for unpairable families (Plan 265);
replay-body guard unions, removed-body hazards with the old transition as twin, shared syntactic
loosening, by-construction twin coverage, and render/parse/validate-gated remedies with
AggGuardRemedyUnavailable (Plan 266). Deferred: the three-valued satisfiability engine, because
finite-domain witnesses would turn every Text/Int/Time/ID tightening into Unknown with no twin, and
exact-equivalence twin coverage would make the safe old-guard-verbatim twin a perpetual finding.
Revival conditions are recorded in the request.
* **Review**: Approve IR-34 after narrowing it from all mapped-register writes to constructed
mapped values. Keiro already generates same-typed mapped copies, but current published
`keiro-dsl` 0.14.0.0 still cannot write a target declaration's `initial` value or a typed mapped
lift. Rei's Intention evidence is not an operator error: the removed register was absent from
guards, outputs, snapshots, and consumers, while every observable timestamp is folded from the
stored event. The implementation belongs in the successor-language expression surface of
`mori://shinzui/keiro/packages/keiro-dsl`. Reject the originally suggested mixed
guard-plus-`EdgeBuilder` Hole because it violates ADR-17's exclusive behavior ownership; retain
generated guard/slot authority and use a declared versioned lift or a strictly term-valued,
fold-versioned write hook.
* **Addition**: IR-34 requests a way for a guarded transition to construct a mapped-register
value, after Rei's Intention root proved that `AggregateTransitionOwnershipConflict`,
`TransitionUnguardedSibling`, and `TransitionDuplicateUnguarded` compose into a gap with no
escape hatch: an edge constructing a mapped-register value cannot be either side of a guarded
pair. Rei worked around it by dropping a write-only register; an aggregate whose register is
read would have been undeclarable.
* **Addition**: IR-33 requests idempotent, semantically exact aggregate guard diffing after the
published `keiro-dsl` 0.14.0.0 binary reported 39 `AggGuardTightened` advisories for Mori's
byte-identical Language-5 workspace while simultaneously declaring the diff replay-neutral.
The request preserves the replay-only remedy for genuine tightenings, but requires a real,
satisfiable removed region before Keiro prints that remedy.

## 2026-08-19
* **Addition**: IR-26..IR-32 filed by the keiro runtime UI initiative (origin mori://shinzui/keiro-ui): serve the keiro-ops surface over HTTP, WebSocket live feeds over Keiro.Wake, aggregate inspection reads, process-manager inspection reads, workflow inspection primitives for HTTP, composed runtime surface mounting, and recording the inspection-UI boundary in an ADR.

## 2026-08-12
* **Implemented**: MasterPlan 38 completes IR-23 and IR-24. Candidate Language 5 now derives
query supply from target ownership, puts `delivery` only on projection owners and `freshness`
only on query models, generates truthful cursor-aware runtime builders, and distinguishes the
two policies in diagnostics, identity, diff, ledger, workspace, and compiled conformance facts.
Languages 1–4 remain frozen; the runtime compatibility names remain deprecated through 0.12.
* **Planning**: IR-23 and IR-24 are release-gating work under
[MasterPlan 38](../masterplans/38-finalize-projection-ownership-and-query-freshness-before-stable-language-5.md).
[Plan 243](../plans/243-make-projection-owners-authoritative-for-catalog-bound-query-models.md)
makes target ownership authoritative for query supply;
[Plan 244](../plans/244-introduce-truthful-query-freshness-runtime-apis-with-compatibility.md)
adds the runtime compatibility layer and canonical identity revision; and
[Plan 245](../plans/245-separate-language-5-projection-delivery-from-query-freshness.md)
finalizes the Language 5 surface. Completed MasterPlan 36 remains closed. IR-25 is intentionally
deferred beyond 0.12 because it expands generated aggregate behavior rather than repairing this
projection contract.
* **Addition**: IR-25 requests total typed field mappings at Language 5 aggregate emit sites,
including deterministic derived values, mapped constructors, and conditional field expressions.
It preserves Keiki's static per-edge event vector and hidden-input replay invariant: conditional
event presence remains disjoint guarded edges, and a derived field cannot be the only carrier of
a command input. Raised by `mori://tan/notification-render-service`; generalizes IR-13 without
reopening the separate collection-register gate in Plan 166.
* **Addition**: IR-24 separates projection delivery from query freshness. Language 5 catalog
projection owners become the sole source of inline/subscription delivery, while query models use
truthful immediate/head-wait/position-wait terminology instead of the confusing
`feed = inline` plus `consistency = Eventual` combination. It preserves Languages 1–4 and requires
a compatibility path for the released `ConsistencyMode` API. Raised by
`mori://tan/notification-render-service`; depends conceptually on IR-23's authoritative owner/query
relationship but remains a separate runtime and language migration.
* **Addition**: IR-23 requests that Language 5 let one catalogued inline projection owner supply
several separately typed query models over its targets. It replaces the misleading requirement
that every inline model be named by the aggregate's single standalone `projection` clause, while
preserving Languages 1–4 and keeping the broader `feed`/`consistency` vocabulary redesign separate.
Raised by `mori://tan/notification-render-service`, whose boot-time Catalog activation must update
three validation targets atomically without collapsing independent queries into one tagged union.

## 2026-08-11
* **Runtime closeout**: Plan 231 completes IR-7's handwritten runtime latency,
allocation, one-dispatch residency, committed command baseline, and shared
regression evidence. Keep IR-7 proposed only for Plan 232's independent
committed DSL generation baseline and `bench-regression` wiring.

## 2026-08-10
* **Implemented**: Close IR-9 after Plan 230 delivers checked bounded Language 5 router selection, generated runtime integration, stable-union PostgreSQL conformance, coordination-impact reporting, durable selection metadata, and the custom-unverified fallback.
* **Addition**: IR-22 requests that read models become safely readable by out-of-process
consumers — a fence a database-level reader observes, documented projection status metadata,
zero-downtime versioned rebuild with atomic cutover, and targeted per-stream reprojection.
Raised by `mori://tan/notification-render-service`, whose TypeScript render process reads live
published content over SQL and therefore participates in none of the in-process fence checks in
`runQuery`, `runCommandWithCatalogProjections`, or `applyAsyncProjectionFromCatalog`. Extends
IR-20 to a reader class its offline in-place rebuild did not have to consider.
* **Runtime**: Plan 231 delivers the additive handwritten runtime contract across direct, SQL, projection, router, process-manager, retry, and bounded telemetry paths; keep IR-7 proposed until Plan 232 completes DSL generation and quiet-host performance evidence is recorded.
* **Implemented**: Close IR-15 after Plan 229 benchmarked and removed repeated suffix scans while
preserving exact spans and parser compatibility.
* **Completed**: Close IR-21 after MasterPlan 34 and Plan 222 deliver checked semantic locality, stable behavior source maps, impact reporting, restoring mutations, the pinned Mori replay, and a byte-clean corpus; migrate legacy implemented statuses to the current completed vocabulary.

## 2026-08-09
* **Review**: Correct IR-21 technical scope to current command, private-event, and register roots
and separate service-owned declaration laws from aggregate-use evidence.
* **Addition**: IR-21 requests semantically local workspace regeneration and stable behavior
source anchors so a mapped-shape change rewrites only reachable aggregate outputs while
whole-service conformance and current source-located diagnostics remain complete.
* **Implemented**: Reconciled IR-20 after [MasterPlan 32](../masterplans/32-build-typed-projection-catalogs-and-safe-coordinated-rebuilds.md)
and all five child plans completed; follow-up
[MasterPlan 33](../masterplans/33-make-subscription-checkpoint-lifecycle-explicit-before-the-next-release.md)
extends missing-checkpoint lifecycle semantics without reopening the typed catalog request.
* **Implemented**: Reconciled IR-16 from
[Plan 190](../plans/190-guarantee-idiomatic-haskell-names-for-generated-declarations.md)'s
completed checked Haskell naming, migration, conformance, and documentation evidence.
* **Implemented**: Reconciled IR-4 from
[Plan 157](../plans/157-unify-aggregate-type-capabilities-and-lower-time-and-natural.md)'s
completed aggregate Time/Natural lowering, conformance, and repository validation evidence.
* **Implemented**: Reconciled IR-1 after
[MasterPlan 25](../masterplans/25-structural-consumer-type-ergonomics-and-soundness-preserving-adoption-for-keiro-dsl.md)
delivered and released the structural/opaque consumer-owned type contract, and Mori recorded the
upstream prerequisite as already satisfied.

## 2026-08-08
* **Acceptance and planning**: IR-20 requests one typed runtime catalog for projection ownership,
physical read-model targets, registration, and rebuild adapters, with structural
missing/duplicate-owner validation and explicit brownfield-safe reconcile policy. MasterPlan 32
and plans 209–213 define the implementation; Kiroku IR-1 is a non-blocking bounded-read companion.

## 2026-08-05
* **Implemented**: Close IR-19 after Plan 198 ships role-bearing sidecar names, explicit lossless migration, and a forward-compatible conformance ledger.
* **Implemented**: Close IR-18 after Plan 191 unifies source-wide transition identity and proves replay-only initial conformance across single, workspace, and generated service paths.
* **Planning**: IR-19 is revised and planned by
[Plan 198](../plans/198-rename-keiro-dsl-sidecars-to-explicit-slot-ledger-names-with-one-durability-contract.md)
under MasterPlan 29. The planning review kept the diagnosis and changed the solution: the
machine-owned stem is `ledger` rather than `lock` (lockfiles are regenerable; these files are
not), the workspace/context slots are explicit literal segments so collision-freedom needs no
proof, the conformance ledger keeps its qualifier, and migration rides the refuse-then-apply
`--apply-name-migrations` rail as lossless file moves instead of silently falling back to old
names and marking them superseded.
* **Implemented**: Close IR-6 after Plan 192 separates DSL, generated-selector, and wire-key identities across aggregate and contract fields with compiled conformance and diff/replay evidence.
* **Addition**: IR-19 requests honest names for the scaffolder's four generated sidecars — the files
named `record` are the machine-read ledgers while the file named `manifest` is never parsed — with
an old-name fallback so a rename cannot silently discard scaffold history, and one durability
contract so the conformance ledger tolerates unknown rows like the workspace ledger already does.
* **Superseded**: IR-17 will not add reviewed aggregate validation-policy allowlists. Keiki
0.9.0.0 implements `mori://shinzui/keiki/okf/improvement-requests/concepts/IR-5` and proves
Mori's motivating `openSteps > 1` / `openSteps == 1` guards disjoint despite opaque sibling
predicates; Mori can remove its temporary override when it adopts that release.
* **Planning**: IR-18 is planned by
[Plan 191](../plans/191-unify-generated-transition-layout-for-replay-only-conformance.md), which
gives generated runtime assembly, predicate verification, behavior attribution, and live
initial probes one source-wide transition layout with compiled single/workspace conformance.

## 2026-08-04
* **Addition**: IR-18 requires generated harnesses, predicate verification, and behavior
conformance to treat replay-only transitions from the initial vertex as replay-only, including
correct cumulative edge indices when one source appears in non-contiguous transition blocks.
* **Addition**: IR-17 requests exact aggregate-level allowlists for reviewed narrowable Keiki
validation warnings, with matching runtime options, generated harness assertions, diff evidence,
and service conformance while mandatory replay-contract checks remain non-disableable.
* **Addition**: IR-16 requires a checked naming invariant so Keiro never scaffolds
non-idiomatic Haskell module or value names from snake\_case DSL identifiers, while preserving
independent wire and SQL spellings.

## 2026-08-01
* **Addition**: IR-15 requests measurement and, if justified, removal of repeated remaining-input
scans during Keiro DSL source-span capture while preserving exact spans and frozen parser
compatibility; it is a parse-time tooling concern, not a generated-service runtime blocker.
* **Implemented**: Close IR-12 after Plan 170 adds declaration-scoped ID and enum equality, exact consumer KindID and finite-enum domains, conservative legacy generated-ID verification, type-confusion diagnostics, replay/workspace conformance, and mutation evidence.
* **Implemented**: Close IR-11 after Plan 167 recognizes preambles only before `context`, moves
released feature markers to their owning grammar productions, preserves version-1 diagnostics,
and passes library, CLI, scaffold, workspace, full-suite, all-package, and Nix validation.
* **Implemented**: Close IR-13 after Plan 159 makes total `fields(Command)` event outputs
generated-owned, removes identity-copy Holes from runtime authority, and proves the boundary with
compiled single-spec/workspace conformance and restoring mutations.
* **Implemented**: Close IR-2 after Plan 168 gives shared generated IDs and enums one context-level Haskell owner with cross-aggregate compile, deterministic planning, and non-destructive 0.6 adoption evidence.
* **Dependency baseline**: Keiki public `master` implements
`mori://shinzui/keiki/okf/improvement-requests/concepts/IR-2`,
`mori://shinzui/keiki/okf/improvement-requests/concepts/IR-3`, and
`mori://shinzui/keiki/okf/improvement-requests/concepts/IR-4`, and the local release tree packages
them as `0.7.0.0`. Keiro IR-12, IR-13, and IR-14 and their plans now treat that API as the
development baseline, so work can start without waiting on more producer implementation. Keiro
may also adopt `>=0.7 && <0.8`: Hackage now publishes `0.7.0.0`, and `v0.7.0.0` resolves to
release commit `7c5d433ef4455e9e626347f89cb3a416bad62e72` with the required APIs.
* **Planning**: IR-11 is planned by Plan 167 under MasterPlan 27, covering grammar-positioned
preambles, parsed feature gates, lexical collision regressions, and released-version parity.
* **Planning**: reopened IR-2 is planned by Plan 168 under MasterPlan 27, giving every shared
generated nominal declaration one Haskell owner and adding a compiled two-aggregate proof.
* **Planning**: IR-12 is planned by Plan 170 under MasterPlan 27 and targets the Keiki `0.7.0.0`
implementations of `mori://shinzui/keiki/okf/improvement-requests/concepts/IR-3` and
`mori://shinzui/keiki/okf/improvement-requests/concepts/IR-4` for conservative projection
exactness and exact domain-constrained reconstructible witnesses.
* **Planning**: IR-13 reuses and updates unfinished Plan 159 under MasterPlan 27 instead of creating
a duplicate output/conformance plan.
* **Planning**: IR-14 is planned by Plan 171 under MasterPlan 27, with Plan 169 supplying the
effective semantic language contract required for versioned enforcement and legacy replay.

## 2026-07-31
* **Review finding**: IR-2 remains incomplete in Keiro 0.6.0.0 because workspace scaffolding emits
separate nominal Haskell declarations for one shared logical `ProjectId` in each aggregate
module; its status now records this release-blocking acceptance failure.
* **Addition**: IR-14 requests a versioned, enforceable runtime contract for declared ID prefixes
without silently breaking persisted legacy events.
* **Addition**: IR-13 requests generated-owned event output mappings when `fields(Command)` already
specifies a total identity copy.
* **Addition**: IR-12 requests type-safe equality for generated and consumer-bound nominal IDs and
enums in aggregate expressions.
* **Addition**: IR-11 requests grammar-aware language-preamble and feature detection after Keiro
0.6.0.0 misclassified Mori's nested `language` field as a file preamble.
* **Review and planning**: IR-3 was revalidated against the current outbox implementation and is
linked to plan 165 for its public outcome, durable rejected status,
ordering, crash/recovery, telemetry, migration, and compatibility implementation.
* **Addition**: IR-10 requests an optional atomic async-projection mode whose user SQL, fencing,
and Kiroku checkpoint advancement commit together through released store/adapter APIs.
* **Addition**: IR-9 requests a bounded declarative dynamic-router selection language while
retaining effectful resolver holes as an explicit unchecked escape hatch.
* **Addition**: IR-8 requests first-class atomic multi-stream command coordination above Kiroku's
lower-level transaction substrate.
* **Addition**: IR-7 requests typed application rejection and no-op outcomes instead of reducing
every business refusal to generic `CommandRejected`.
* **Addition**: IR-6 requests independent DSL, generated Haskell-selector, and JSON wire-key names
for direct aggregate fields.
* **Addition**: IR-5 requests sequential version-aware `keiro-dsl upgrade` transforms and later
Mori-aware fleet rewrite planning after the declared-language-version foundation lands.
* **Review**: IR-4 passes an in-repository technical-accuracy review against the current Keiro
implementation and the released Keiki `Natural` capability. The review corrected the
description of Haskell `Natural` subtraction from saturation to `Underflow` and records that
the required capability is published in Keiki `0.5.0.0` on Hackage with a matching upstream tag.
* **Addition**: IR-4 requests truthful direct aggregate lowering for `Time` and `Natural`, plus a
shared validation/scaffolding capability model so a clean check cannot fail later on type
lowering.

## 2026-07-30
* **Addition**: IR-3 requests an explicit terminal outbox rejection outcome so downstream
applications can finalize intentional refusals without retrying or reporting success.

## 2026-07-29
* **Addition**: IR-2 requests first-class multi-file service composition for per-aggregate Keiro specs, including shared declaration resolution, whole-service validation/diffing, and atomic context-level scaffolding.

## 2026-07-28
* **Review**: IR-1 records an OpenAI Codex review with gpt-5.6-sol at xhigh effort after
in-repository verification against Keiki constraints and Keiro architecture principles.
* **Addition**: IR-1 requests structural consumer-owned record and union support in keiro-dsl for Mori EP-171.
