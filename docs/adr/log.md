# Bundle Update Log

## 2026-12-31
* **Update**: Record exact mapped facts and explicit application-owned baseline edits in ADR-20.

## 2026-12-28

* **Update**: Record shared workflow locks through application commit and the collection boundary in ADR-73.


* **Update**: Distinguish guarded awakeable delivery and committed receipt confirmation in ADR-6.


* **Update**: Record authoritative awakeable suspension evidence and legacy rollout in ADR-23.

* **Update**: Clarify the embedded workflow batch contract in ADR-28.

## 2026-12-27
* **Update**: Record the reviewed cancellation transaction, receipt retention and collection claims in ADR-27.

## 2026-12-25
* **Update**: Document exact bounded aggregate replay and snapshot eligibility in ADR-54.

## 2026-12-21
* **Update**: [ADR-12](0012-structural-consumer-mappings-use-one-schema-authority-and-total-bindings.md) admits an owner-supplied `NaturalWitness` on a one-field record, checked against the binding, and owner symbols in the type's own module without a skeleton (plan 367).
* **Update**: [ADR-18](0018-runtime-semantics-use-capability-profiles-and-frozen-fold-identity.md) defines the `natural-wrapper-writes=` fold field, its policy token, and the rule that a wrapper write form is admitted only with its fold evidence (plan 367).
* **Update**: [ADR-16](0016-source-language-provenance-wraps-the-semantic-keiro-dsl-graph.md) and [ADR-71](0071-the-language-6-surface-is-frozen-and-its-capabilities-are-the-profile-floor.md) record one owner-approved addition to the released Language 6, the `NaturalWrapperSyntax` feature, with the four properties it rests on and its cost (plan 367).

## 2026-12-13

* **Update**: [ADR-72](0072-the-keiro-dsl-library-is-a-named-module-list-and-scaffold-ledgers-are-a-frozen-row-contract.md) records that the owner accepted the single-library boundary fallback (plan 360).
* **Update**: [ADR-15](0015-workspace-scaffold-history-is-workspace-keyed-with-attributable-adoption.md) notes that its name- and edition-migration flags were removed after 0.28.0.0, per ADR-72 (plan 360).
* **Update**: [ADR-22](0022-generated-sidecars-use-role-bearing-names-and-forward-compatible-ledgers.md) notes, per ADR-72, that retired sidecar names are refused rather than renamed and that the `semantic-impact` row is required (plan 360).
* **Update**: [ADR-19](0019-generated-haskell-has-an-explicit-edition-and-local-extension-contract.md) notes, per ADR-72, that only `idiomatic-v2` is read and that a predecessor edition is refused with a pointer to 0.27.0.0; both apply flags are removed (plan 360).
* **Create**: [ADR-72](0072-the-keiro-dsl-library-is-a-named-module-list-and-scaffold-ledgers-are-a-frozen-row-contract.md) names the twenty supported keiro-dsl library modules as a documented, checked contract with the command line as the generation interface, freezes the three ledgers as required, optional and ignored rows, and refuses retired ledger formats and sidecar names with a pointer to 0.27.0.0 instead of migrating them (plan 360, F13–F15).
* **Update**: [ADR-18](0018-runtime-semantics-use-capability-profiles-and-frozen-fold-identity.md) states that registration refuses a profile below the Language 6 capability floor, per ADR-71 (plan 359).
* **Update**: [ADR-16](0016-source-language-provenance-wraps-the-semantic-keiro-dsl-graph.md) marks its support and maturity paragraph superseded in part by ADR-71: maturity, lifecycle and the non-stable support labels are removed (plan 359).
* **Create**: [ADR-71](0071-the-language-6-surface-is-frozen-and-its-capabilities-are-the-profile-floor.md) freezes the Language 6 surface: its fifteen runtime capabilities are a floor every registered profile must contain, and the capability-absent arms, predecessor parser branches, unproducible grammar types and emitter-less diagnostic codes are deleted, with profile identifiers and serialized labels unchanged (plan 359, F10–F12).

## 2026-12-12

* **Update**: [ADR-68](0068-outbox-publication-follows-enqueue-sequence.md) states that migration `0034` holds an exclusive outbox lock for the whole rewrite, waits at most five seconds for it, and that the schema fingerprint records the enqueue sequence's identity (plan 362, F26).
* **Update**: [ADR-68](0068-outbox-publication-follows-enqueue-sequence.md) fences every outbox finalization on the claim's `attempt_count`; only a claim and the fenced skip write that column, and an operator replay must not lower it (plan 362, BUG-5).
* **Update**: [ADR-53](0053-the-http-operational-surface-is-a-transport-over-the-ops-command-tree.md) makes `/health` liveness outside admission with `/ready` as readiness, reads the confirmation before admission, and answers database failures with fixed bodies (plan 362, F24, F25).
* **Update**: [ADR-53](0053-the-http-operational-surface-is-a-transport-over-the-ops-command-tree.md) and [ADR-57](0057-compose-allocated-inspection-applications-without-changing-their-routes.md) check every request's Host against an allow-list before routing, CORS or an upgrade, and the same-origin fallback holds only for an allowed Host (plan 362, F22).

* **Update**: Add the retained-sent family to [ADR-58](0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md): outbox claims against 200,000 retained published rows, pinned to the commit that added the workload; the release gate now has eight guards.

## 2026-12-11

* **Addition**: Record that Language 6 source meaning is independent of declaration order and formatting (ADR-69).

* **Addition**: Record that stored data in a retired format is counted, parked and reported (ADR-70).

* **Update**: Extend ADR-70 with one live workflow identity per journal stream: the stream-key index, the `stream_share` marks and the collection rule (plan 365).

* **Update**: ADR-58 requires a written attribution before a rejected release candidate is rerun, and binds the accepted manifest to the commit that is tagged (plan 364).

## 2026-12-08

* **Addition**: Record enqueue sequence as the publication order for outbox rows (ADR-68).

## 2026-12-06

* **Update**: Record the published deprecation version, removal candidate, and current support boundary in ADR-49.

* **Update**: Record the Language 6 source-selection cutoff in ADR-16.

* **Update**: Require explicit scaffold ledger provenance and use 0.27.0.0 to migrate historical context adoption and conformance records.


* **Update**: ADR-24 records the retirement of historical dispatch probes and deterministic awakeable adoption.

* **Update**: Require arming generation on workflow-sleep payloads after the compatibility cutoff

## 2026-12-05

* **Update**: ADR-49 records the tested distinction between current direct nominal ID replay and new admission.


* **Update**: ADR-16 and ADR-49 record Language 6 stable admission and the independent deprecation lifecycle.

* **Addition**: ADR-67 records locked, configuration-keyed conformance build workspaces and keeps Buck2 through cabal-buck2 an optional developer pilot (plan 305).

## 2026-12-03

* **Addition**: ADR-66 records fragment ownership, composition validation, evolution verdicts and database-free recording.


* **Update**: ADR-62 adds schema /3 for workflow fragments and extension points.

* **Update**: ADR-58 adds the workflow release guard and pins an immutable recording source per CSV family.

## 2026-12-02
* **Update**: ADR-60: re-arming a scheduled timer without a context keeps the stored traceparent/tracestate pair; a supplied context replaces both columns (plan 349, BUG-14).

## 2026-11-18

* **Update**: ADR-43: delegatedDomainCommand acknowledges a replay-stable typed no-op with a completed inbox row under a marker-scoped reserved key, rechecks the marker after a no-op or rejection, and never acknowledges rejections or lost receipts (plan 344).


* **Update**: ADR-65: Optional to required with an equal-prefix literal/declared move is also producer-first (plan 345 M5 review).


* **Update**: Amend ADR-65: the registration producer names the event in its own event-type header, and contract evolution records the producer-first and producer-last rollouts and the consumer-build advisory for an added Optional field (plan 345 M5).


* **Addition**: ADR-65: integration contracts admit Optional scalar fields (omitted key on write, omitted key or null on read) and envelope-discriminated payloads decoded through decodeJsonIntegrationEventWith (plan 345).

* **Update**: ADR-20: add the opt-in runServiceBehaviorChecks facade action behind the generated runner's --behavior-complete flag; the default run is unchanged (plan 337).

## 2026-11-17

* **Update**: ADR-62: record that keiro-ops serves the topology opaquely and checks each schema id's vocabulary at mount (plan 342).


* **Update**: ADR-63: record the corpora the topology machine proof now covers and its every-generated-aggregate rule (plan 343).


* **Update**: ADR-62: record that aggregate nodes carry the inspector category for live-inspection joins (plan 343).

* **Addition**: ADR-62, ADR-63 and ADR-64: the service topology is a versioned keiro-owned contract under the lowest sufficient schema id; topology machines are derived from the specification and proven against keiki; declared input sources are checked documentation with no runtime or identity effect (MasterPlan 48).

## 2026-11-16
* **Addition**: ADR-61: generated aggregate inspector catalogs cover every DSL aggregate (plan 336).

## 2026-11-15

* **Update**: Account for the full reference benchmark inventory when recovering missing historical timing rows; keep functional-only omissions blocking.


* **Update**: Batch flagged benchmark confirmations into four bounded fixture lifecycles; recover only explicit known-inventory timeouts with two complete passing confirmations.


* **Update**: Keep benchmark limits fixed while comparing immutable recording source on the current machine; scope tracing resources to selected tests and checksum supplementary release evidence.


* **Update**: ADR-60: distill traced entry transaction sharing and the direct untraced timer path after initiative review.


* **Update**: Require indexed origin-reference discovery before payload joins; preserve read hooks and bounded resume work.


* **Update**: Persist timer and workflow creation contexts with bounded, decoded exact-wake and origin links.

* **Update**: Extend ADR-60 with shared subscription processing spans, adapter-owned policy, settled outcome classifiers and synchronous inbox transport scope.

## 2026-11-14

* **Update**: Revise ADR-1: both PGMQ execution paths use the released shared process helper and explicit parent/link policy while preserving settlement differences.


* **Update**: Extend ADR-60 with deterministic producer trace cutover and bounded root batch links; preserve ADR-42 equality and ADR-59 activation/rollback.


* **Update**: ADR-60: force bounded scalar outcome projections after an actual retained-span no-op probe demonstrated payload retention.


* **Update**: ADR-60: store command creation context in event metadata and correlate durable work through evaluated span identities.

* **Update**: Accepted durable trace adoption, exact workflow wake attribution, and retained-span ownership constraints for MasterPlan 47.

## 2026-11-05
* **Update**: ADR-28 and ADR-53: record compiled input-consumer metadata, durable hook and shared bounded transport (plan 324).
* **Update**: ADR-40: bound inspection query parallelism after measured count-burst interference; preserve schema and ordinary writer policy (plan 325).
* **Update**: ADR-28 and ADR-40: owning exact count API, planner-selected scans, unchanged schema and measured runtime isolation requirement (plan 325).

## 2026-11-04
* **Update**: ADR-35: use a conditional scalar probe to avoid an added join per projection status row (plan 327).
* **Update**: ADR-35: skip subscription probes when the frozen basis and existing constraint prove the array empty (plan 327).
* **Update**: ADR-35: page metadata carries registered subscription sets beside frozen v1; fence the added lookup under generic plans (plan 327).
* **Update**: ADR-54: distinguish application-owned register displays from raw persisted JSON and independent snapshot health observations (Plan 329).
* **Update**: ADR-53: application hosts share the exported Keiro.Ops.Http.Host lifecycle with the standalone executable (Plan 328).

## 2026-10-27
* **Update**: ADR-58: exclude Markdown execution plans and master plans from runtime input identity so progress updates do not repeat successful checks; retain strict policy, guide, inventory and executable source inputs.
* **Update**: ADR-58: require preflight and serialized release writers; replace uninterrupted-log acceptance with matching fresh stage receipts, exact archive checksums and isolated HTTPS consumer proofs (plan 326).

## 2026-10-26
* **Update**: Gate structural enum equality in Language 6 and scope fold identity to actual use (Plan 322).
* **Update**: Derive exact structural enum equality from total bindings and finite declaration-tagged projections (Plan 322).
* **Update**: Keep direct metadata JSON encoding inside the host byte/deadline budget with fresh schema verification and no catalog-response cache.
* **Update**: Retain the optimized custom-policy regression test and opaque metadata-only label boundary for the Nix GHC 9.12.4 toolchain.
* **Update**: Preserve fresh schema verification and shared route/resource policy for metadata-only pm types.
* **Update**: Record pure mounted-manager discovery, lookup aliases, snapshot codec semantics and unknown timer capability.

## 2026-10-25
* **Update**: Accept uninterrupted red and green release gates at a4332cfe, retaining the sole-command negative perturbation, restoration, all six statuses and process exits.
* **Update**: Link accepted five-sample baseline recording, actual producer attribution, added-cost refusal and three consecutive complete guard passes.
* **Update**: Record fixed alternating full-workload producer ratio comparisons with the existing 1.10 ceiling and mandatory added-cost negative control.
* **Update**: Accept the isolated fixture evidence in [ADR-58](0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md): stored counts, fixed rebuilds, five growth blocks and three alternating pairs; baseline and release acceptance remain open.
* **Update**: Record shared checkpoint coupling and selected preparation barriers in [ADR-58](0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md), retaining raw diagnostics and pending unprobed acceptance.
* **Update**: Require adjacent sequential controls and representative stream cardinality in [ADR-58](0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md); retain actual-count and refusing-gate diagnostics while final acceptance remains open.
* **Update**: Record accepted reaction state inspection with explicit unavailable provenance and no inferred witnesses.
* **Update**: Record fresh timer resubscription, per-view schema refusal and distinct retirement cleanup behavior.
* **Update**: Record parsed mutation origins, JSON confirmation and bounded response delivery with Warp cancellation evidence.
* **Update**: Record accepted v2 unfiltered range evidence and the filtered-work boundary.
* **Update**: Replace the withdrawn workflow wide-key split with primary-key browsing and honest filter envelopes.

## 2026-10-21
* **Addition**: ADR-58: require isolated fixed benchmark workloads and attributed reproducible baselines for release gates; implementation evidence remains open.
* **Update**: ADR-56: preserve fresh per-refresh schema verification and clock-bearing snapshot presentation (plan 318).
* **Update**: ADR-55: reaction state inspection cannot reconstruct source or dispatch evidence; preserve explicit unavailable provenance (plan 319).
* **Update**: ADR-53: record planned bounded delivery and shared-health admission recovery, pending implementation evidence (plan 318).
* **Update**: ADR-40: limit the planned primary-key scan guarantee to unfiltered ranges; retain measured filtered-query envelopes (MasterPlan 46).
* **Addition**: ADR-56 records shared bounded feed drivers, active-only wake cursor ownership, strict queue/in-flight accounting and scoped shutdown under the shared inspection budget.
* **Update**: Extend ADR-35 with bounded group-key-first projection-status reads through the unchanged v1 owner relation, preserving writer indexes.
* **Update**: Extend ADR-55 and ADR-28 with source-reporting manager views, owner API adapters, raw cursor continuation and database-clock timer/shard observations without writer-side indexes.
* **Addition**: ADR-55 records explicit default-off bounded legacy reaction provenance, unchanged write identities and unavailable modern-family evidence.
* **Update**: Bind aggregate membership, metadata and hydration to the same physical stream while preserving custom audit-target handles.
* **Addition**: ADR-54 records shared hydration with a specialized ordinary result and explicit aggregate display and page contracts.
* **Update**: ADR-28 records application-owned aggregate display, versioned state observations and raw-page cursor advancement.
* **Update**: Clarify that inspection performance acceptance protects core command and worker paths; inspection and combined-process allocation have no blanket percentage target.

## 2026-10-20
* **Update**: ADR-40 records rejection of inspection-only workflow writer DDL after a matched capacity loss; read-side classification preserves writer schema.
* **Update**: ADR-48 records shared enumeration retention in heap probes and the strict-counter requirement before assigning runtime ownership.
* **Addition**: ADR-57 records pure prefix routing over allocated inspection applications, raw path preservation and shared CORS policy.
* **Update**: Bound header presentation reuse while retaining exact fresh row checks, live schema policy and unchanged OpsResult and mutation protocols.
* **Update**: Record exact bounded header-image sessions, identity checks and timestamp parity for pure presentation reuse.
* **Update**: ADR-9 and ADR-28 record line-safe catalog fingerprints, guarded workflow key indexes, bounded exceptional reads, and isolated demo verification.
* **Update**: Bound workflow page continuations by the shared cursor decoder limit in ADR-28.
* **Update**: ADR-53 records live server-side schema comparison, shared prepared values, bounded pure parsing, and timer-manager deadlines without caching live observations.
* **Update**: Record canonical workflow pages, pure pre-admission validation, and open query/write-cost gates.
* **Update**: Link the HTTP transport decision and clarify that reservation reads are mutations.
* **Addition**: Record parser-derived HTTP operations, bounded inspection pools, and explicit DLQ reservation confirmation.

## 2026-10-14
* **Update**: ADR-18 freezes conditional compact-JSON used-lift identity and own-revision conservative construction replay comparison (plan 267).
* **Update**: ADR-17 preserves generated guard/slot ownership for contextual mapped construction and rejects recursive projections and mixed Hole ownership (plan 267).
* **Update**: ADR-12 records declaration-owned total scalar write lifts, finite cases, typed create-once obligations, and backward-readable ledger provenance (plan 267).
* **Update**: ADR-3 records manual mapped-lift versioning, snapshot invalidation, and retained-history limits (plan 267).
* **Update**: ADR-18 requires own-revision resolved fold evidence; ADR-4 requires complete removal reports before compatibility gate exit (plan 314).
* **Update**: ADR-52 clarifies contextual, case-sensitive List applications and legal nominal ID names under plan 313.
* **Update**: ADR-46 clarifies that literal/declared public ID transitions require equal admission and shape, as implemented by ADR-52.
* **Addition**: ADR-52 admits List fields of scalar types in integration contracts (Option B of RES-18) for IR-54.
* **Update**: ADR-9 records registry-aware verification, identity-only exclusions, and guarded catalog fallback under plan 311.
* **Addition**: ADR-51: derive generated declaration names from whole logical names and audit known sibling exports
* **Update**: Clarify inspection isolation: default-off bounded provenance, admission and feed resource limits, and measured runtime interference before release.

## 2026-10-13
* **Update**: ADR-17: harness evidence follows transition ownership (plan 309).

## 2026-10-12
* **Update**: Reconcile completed guarded catalog implementation with owner-directed performance deferral; retain bounded SQL and global-lock constraints.
* **Update**: Require observed durable PostgreSQL and normal vacuum for guarded-command performance acceptance.
* **Update**: Distill promotion-first admission evidence and the ReadCommitted joined-snapshot boundary
* **Update**: Record protected guard bindings and append serialization requirements.
* **Update**: Distinguish transactional precondition rollback from pure domain refusal.
* **Update**: Record fence-first guards and inline-only command sets.

## 2026-10-11
* **Update**: Clarify delivery selection: async query defaults, minimal atomic invariant indexes, post-commit reader freshness, and global append-lock costs.

## 2026-10-10
* **Addition**: ADR-50: atomically resize stopped shard leases with the released public Kiroku checkpoint API.

## 2026-10-05
* **Update**: Clarify that the ADR-49 support cutoff can retire both old identity bridges while current identity remains frozen and old consumers need separate adoption readiness.
* **Update**: Scope retained-history requirements to supported contracts and link the explicit ADR-49 retirement of old readers, coverage, and recurring comparison gates.
* **Decision**: Adopt the staged pre-1.0 Language 6-only coverage and current-data support baseline; migrate retained functionality tests and ask every known consumer to migrate before the breaking cutoff.

## 2026-09-25
* **Update**: ADR-48 records isolated command retention gates and the process-wide verification bound
* **Update**: ADR-48 counts active Haskell threads in the verification retention leg
* **Update**: Extended the post-major retention gate with isolated command, hydration, and Kiroku-tail legs and a process-wide sampled seed-verification bound; the matched command soak attributes BUG-2 to mori://shinzui/kiroku/okf/bug-reports/concepts/BUG-3.
* **Update**: ADR-48: distinguish append and probe controls and paced worker evidence
* **Addition**: ADR-48: gate worker retention with isolated post-major heap legs

## 2026-09-20
* **Update**: ADR-12 preserves historical missing-key semantics for root-optional mapped event fields and records the type-alias canonical-identity boundary; ADR-47 records the immutable Rei adoption proof, explicit empty workflow result, and exact bounded ActionId authoring retirement (plan 295).
* **Initial update**: ADR-47 recorded package/language eligibility while `mori://shinzui/rei` adoption and implementation retirement were still pending; the later Plan 295 entry above supersedes that interim state after the immutable rehearsal.
* **Update**: ADR-12 and ADR-46 record explicit UUIDv5-or-v7 admission, exact runtime/symbolic agreement, direct and nested replay identity, and application-owned immutable identity boundaries (plan 294).
* **Update**: Record RefinedBase16Mappings as a non-fold capability whose frozen policy identity enters only mapped byte-refinement surfaces (plan 293).
* **Implementation**: Added the explicit mapped refined base16-bytes v1 contract, total bytes binding boundary, supported composition paths, and unsupported key/symbolic/workflow ownership boundaries.
* **Update**: Record TextSetMappings as a non-fold capability whose versioned policy identity enters only mapped set surfaces (plan 292).
* **Update**: Record structural text-set schema authority, canonical normalization, transitive dependency planning, and application-owned boundaries (plan 292).
* **Update**: Record CalendarDayMappings as a non-fold capability whose frozen codec identity enters only mapped wire surfaces that use Day (plan 291).
* **Update**: Record candidate Language 6 calendar-day mappings as a Keiro-owned, full-carrier structural leaf with total bindings and explicit producer-last rollout limits (plan 291).
* **Update**: ADR-12, ADR-18, and ADR-46 define named bare container authority, transitive nullability/defaults, fold-neutral runtime capability registration, and nested nominal admission (plan 290).

## 2026-09-19
* **Update**: ADR-4 clarifies retained workflow readers and forbids treating a step rename as decoder migration; ADR-47 establishes complete replay evidence and DSL retirement gates.

## 2026-09-18
* **Update**: Extend ADR-24 with the candidate Language 6 framed UTF-8 reaction timer and fired-event derivation (plan 285).
* **Update**: Tie removal of deprecated read-model compatibility APIs to retiring the frozen Language 4 generator in a later major release (plan 286).

## 2026-09-17
* **Update**: Extend ADR-46 with declared contract IDs, required-path nominal expressions and router selection, identifier-keyed maps with canonical ordering, and direct-optional wrapper guidance (plan 288).
* **Update**: Extend ADR-46's nominal-leaf decision to generated and consumer-bound enums with
declared-spelling codec authority and constructor defaults (plan 288).
* **Update**: Link ADR-12 single structural schema authority to ADR-46 nominal leaf decision (plan 287).
* **Decision**: Add ADR-46: nominal declarations are structural leaves with Keiro-owned admission (plan 287).

## 2026-09-16
* **Decision**: Add ADR-45: preserve PGMQ-owned provisioning, bound local partition validation, and withhold supplemental-index guidance pending full-workload evidence (plan 118).
* **Decision**: Add ADR-44: jobs declare ordering, grouped heads are the strict FIFO failure barrier, and legacy FIFO strategies are restricted to batch size one (plan 116).
* **Update**: Amend ADR-28 so destructive authorization does not bypass the typed visibility refusal for PGMQ DLQ purge (plan 117).
* **Update**: Extend ADR-41 with input-only DSL guards, checked acceptance ownership, coordination fingerprints, and generated-versus-Hole ownership.

## 2026-09-15
* **Update**: Share complete replay-body union classification between diff and replay impact without changing frozen fold bytes (plan 266).
* **Update**: Gate replay-only remedies through candidate-language round trips and report unknown or unavailable remedies explicitly (plan 266).
* **Update**: Classify guard evolution by complete replay-body unions and advertise only source-validated replay-only remedies (plan 266).
* **Update**: Record conservative guard-family ambiguity diagnostics and selective diff denial.
* **Update**: Share exact order-independent transition-family cancellation between ordinary diff and replay-impact analysis.
* **Addition**: Record downstream event receipts as the ownership boundary for delegated inbox intake.
* **Update**: Record producer identity allocation and exact-equality optimizations without changing the frozen byte contract.
* **Update**: Freeze version-1 producer identity, retained-content comparison, and cutover/retention boundaries.

## 2026-09-14
* **Decision**: Accept additive process-manager reactions with exact saga witnesses, separate target recovery, and a target-keyed deterministic identity family (plan 279).

## 2026-09-10
* **Decision**: Add ADR-40: sanction bounded inspection-and-operations surfaces over supported library APIs in opt-in sister packages while metrics and traces stay in OpenTelemetry (IR-32).
* **Update**: ADR-28: point the future-console consequence at ADR-40.

## 2026-09-08
* **Update**: Clarify ADR-39 absent-row refusal before guarded mutation; prevent concurrent insertion from bypassing the initial row lock.
* **Decision**: Add ADR-39: expiring foreground timer ownership, recovery to Dead, and consumer rollout boundary.
* **Update**: Define timer inspection ownership, observational pagination, and application authorization boundaries.

## 2026-08-30
* **Update**: Restore the abstract constructor boundary while retaining concise keiro-dsl record labels (plan 269).

## 2026-08-29
* **Update**: ADR-19: make legacy-v1 and idiomatic-v1 explicit idiomatic-v2 adoption inputs with one-run legacy composition (ExecPlan 268).
* **Update**: ADR-15: gate every recorded pre-current generated edition, compose legacy name migration, and regenerate remediation reports (ExecPlan 268).

## 2026-08-23
* **Update**: Accept idiomatic-v2 generated records with DuplicateRecordFields, NoFieldSelectors, and OverloadedRecordDot defaults, explicit newtype accessors, and compiler-checked access (plan 177).
* **Update**: Extend generated-Haskell adoption with an explicit, preflighted, backup-backed idiomatic-v1-to-idiomatic-v2 migration that never rewrites Hole bodies (plan 177).

## 2026-08-21
* **Add**: Define terminal outbox rejection audit truth, ordered-successor release, committed-progress reporting, and the at-least-once pre-commit callback boundary (plan 165).

## 2026-08-14
* **Update**: Publish Language 5 as the sole stable authoring contract and pin Language 4 conformance as published compatibility evidence (plan 263).
* **Update**: Amend ADR 0024: isolate generation-0 awakeable probes behind the compatibility module and require generated workflows to allocate opaque declared awaits (plan 260).
* **Update**: Amend ADR-31, ADR-32, and ADR-34 with database-backed dedup staging, persisted admission identity, durable promotion preparation, absolute attempt deadlines, cumulative target locking, and recovery semantics (plan 259 M2).
* **Update**: Bind projection revisions to exact inline or subscription delivery capabilities and advance canonical catalog/slice identity (ADR-26, ADR-31, ADR-34; plan 259 M1).
* **Update**: Bound targeted per-stream reprojection with an exact locked-stream event admission limit before the group-wide writer fence (ADR-26, ADR-34; plans 257 and 259).
* **Update**: Define stream-scoped projection ownership, serving-revision repair, transactional dedup backfill, and catalog/slice v6/v5 identity for targeted per-stream reprojection (ADR-26, ADR-31, ADR-32, ADR-34; plan 257).
* **Add**: Require versioned execute-only guarded SQL contracts for out-of-process projection reads (ADR-36, plan 255).
* **Update**: Reconcile catalog, slice, online generation, and frozen-status decisions with the guarded external-read contract (ADR-26, ADR-32, ADR-34, ADR-35; plan 255).
* **Update**: Candidate Language 5 now owns located `external-read` syntax while lowering derives its result shape from the checked query graph (ADR-16, plan 255).
* **Update**: Advance catalog/slice identity to v5/v4 and include the complete versioned external-read SQL contract (plan 255).
* **Update**: Bind online serving and candidate lifecycle to the frozen public status vocabulary (plan 254).
* **Update**: Persist catalog-derived group cursor authority during registration and adoption (plan 254).
* **Update**: Cover ordered public-view signatures in live schema verification (plan 254).
* **Add**: Freeze the owner-rights projection-group status v1 SQL contract (plan 254).

## 2026-08-13
* **Decision**: Accepted schema-versioned target generations for online projection rebuilds.
* **Decision**: Defined canonical identity placement for projection revisions, schema provisioners, generations, and external read contracts.
* **Decision**: Required protected source history and transactional dedup backfill for targeted stream repair.
* **Decision**: Defined operator ownership for application-provisioned schema generations and embedded cutover commands.
* **Decision**: Clarified that applications own desired DDL while ADR-34 delegates schema-generation orchestration to Keiro.
* **Update**: Amend ADR 0025 so advanced counts append-witnessed durable movement and due replay-only sleeps become an actionable blocked category (plan 251).
* **Update**: Amend ADR 0023 so due-hint rediscovery reports sleepDue instead of advanced while remaining discoverable for timer-worker repair (plan 251).
* **Update**: Amend ADR-31 with atomic promotion-time async dedup backfill, multi-member checkpoint advancement, and typed missing-row recovery (plan 258).
* **Update**: Amend ADR-32 with scoped registry-complete adoption, reviewed old-name deletion, and truthful v2 operator reporting (plan 249).
* **Update**: Add the failed -\> rebuilding lifecycle transition for explicitly requested fresh rebuilds (ADR-26).
* **Update**: Record the pre-canonical sentinel recovery path: always-abandonable stranded runs, fenced stale-format adoption, and typed resume refusal (ADR-32).
* **Update**: Amend ADR 0032 to pin replay-adapter application order in contract-v4 while keeping registration and abandonment slice-scoped (plan 247).

## 2026-08-12
* **Update**: Amend ADR 0028 so destructive numeric parameters are rejected before database access when a duration is non-finite, negative, or unrepresentable as PostgreSQL `timestamptz` (plan 241).
* **Update**: Amend ADR 0024 with the frozen pre-UTF-8 dedup and awakeable-adoption bridge, residual collision ambiguity, and operator-attested unified removal window (plan 240).
* **Update**: Adopt Kiroku 0.6's public visible-global-head effect and transactional statement while preserving ADR 0033's reachable-head semantics (plan 238).
* **Update**: Amend ADR 0025 so bounded workflow drains continue on durable advances and report paced and unregistered blocked work (plan 239).
* **Update**: Amend ADR 0023 so awakeable cancellation and suspend arbitration share the per-step lock and terminal awakeable rows keep owners discoverable (plan 239).
* **Update**: Amend ADR 0028 so operator checkpoint commands report authoritative and visible heads and derive global position distance from the visible head (plan 238).
* **Add**: Define reachable visible event heads for consistency waits and projection distance while retaining the authoritative append counter for operator reporting (plan 238).
* **Update**: Advance catalog, group-slice, replay-contract, and runner identity for normalized owned targets plus query freshness and cursor authority (plan 244).
* **Update**: Assign delivery to the projection owner, freshness to the query, and waiting cursor authority to one compatible validated owner handler (plan 244).
* **Update**: Amend ADR 0032 so query suppliers are derived from existing owner/observed-target identity, while any owned-target normalization requires a future prefix revision (plan 243).
* **Update**: Amend ADR 0026 so one projection owner may authoritatively supply several catalog-bound query models without duplicating handlers or legacy ownership clauses (plan 243).
* **Update**: Amend ADR 0031 so checkpoint policy changes affect only owning group slices and require explicit metadata adoption (plan 237).
* **Update**: Amend ADR 0028 with the compiled-catalog capability boundary and supported rebuild-adoption command (plan 237).
* **Update**: Amend ADR 0026 with canonical group-slice lifecycle identity, replay format v2, and explicit catalog adoption (plan 237).
* **Add**: Define injective canonical catalog fingerprints, slice-scoped rebuild lifecycle identity, whole-catalog provenance, and explicit transactional adoption (plan 237).
* **Update**: Make opaque CheckedService the lazy sharing point for whole-spec type-graph analysis and require cache-refreshing spec replacement (plan 236).
* **Update**: Make scaffold planning and planning-backed checks indexed-only; retire the Spec-only wrappers with migration guidance (plan 235).
* **Update**: Amend ADR 0026: catalog-bound read models observe an unordered target set and bind by name to one target-owned physical identity (plan 234).
* **Update**: Require successor-language syntax to use feature-gated contextual keywords without globally reserving identifiers from published languages (plan 233).

## 2026-08-11
* **Update**: Extend ADR-31 with the required candidate-Language-5 policy syntax, direct lowering, earliest-boundary validation, and identity-compatible stop-the-world evolution classification
* **Add**: Record subscription checkpoint policy as catalog identity and replay safety
* **Add**: Define checked bounded declarative router selection, physical-target normalization, stable-union redelivery, frozen dispatch identity, and versioned coordination evidence (plan 230).

## 2026-08-10
* **Add**: Define typed domain decisions as successful additive command outcomes while preserving exact-edge authority, CommandError failures, legacy APIs, bounded telemetry, and worker retention (plan 231).
* **Update**: Classify mapped queue evolution as WorkqueueHistory with workers-first drain or application-owned transitional-codec remediation, never event upcasters (plan 224).
* **Update**: Report typed workqueue structural, opaque, and Json boundaries as a separate persisted coverage surface (plan 224).
* **Update**: Share one resolved mapped codec lowering across aggregate events and candidate typed workqueues while preserving required queue keys and legacy scalar bytes (plan 224).
* **Update**: Assign mapped queue and atomic read-model query syntax to candidate language 5 without widening released predecessors or aggregate runtime semantics (plan 223).
* **Update**: Register candidate-language mapped queue/query roots, one codec-agnostic consumer type plan, and event-authority-derived projection consumers (plan 223).
* **Update**: Amend ADR 0020 with the checked mapped-root boundary and release qualification requirements for semantically local service conformance (plan 222).
* **Update**: Define the additive semantic-impact ledger row, absent-versus-empty baseline semantics, and strict known-row validation (plan 221).
* **Update**: Record source-independent semantic-impact snapshots, honest legacy baselines, separate generated-artifact roles, and byte-aware standalone idempotence (plan 221).
* **Update**: Require behavior-source joins through stable semantic subjects and one exact context source map (plan 220).
* **Update**: Move behavior positions from aggregate contracts and witness comments into the checked context source map (plan 220).

## 2026-08-09
* **Update**: Compose normalized member-local source indices without relocating points; retain LineMap only for compatibility diagnostics (plan 219).
* **Update**: Keep exact aggregate state and transition provenance in a checked source index beside ParsedSource and project compatibility APIs from the same parse (plan 219).
* **Update**: Run mapped declaration laws once through the runtime-owned facade without adding them to review-owned facts (plan 218).
* **Update**: Record one context StructuralConformance owner, aggregate closure-local harness evidence, and single facade execution (plan 218).
* **Updated**: Defined checked semantic-impact authority, aggregate-local closures, service-wide declaration ownership, and the current mapped-root boundary.
* **Update**: Record Kiroku 0.4 durable checkpoint inventory ownership, member-floor semantics, and global-position-distance naming (plan 214).

## 2026-08-08
* **Add**: Define the supported-library, schema-ownership, force-preview, schema-handshake, and embedding boundaries for operator commands (plan 206).
* **Update**: Amend terminal arbitration so distinct completion, cancellation, failure, and rotation markers share one generation lifecycle lock (plan 205).
* **Add**: Define append-only, first-writer-wins workflow lifecycle markers and supported operator cancellation (plan 205).
* **Add**: Define the typed projection catalog's four identities, independent reset and replay policies, closed-world validation, and unchecked consumer-owned SQL boundary (plan 209).

## 2026-08-06
* **Add**: Record the worker-loop contract: isolate per pass and per item, and report finished work rather than attempted work (plan 203).
* **Add**: Freeze the deterministic-id derivation on UTF-8 seed bytes: ASCII ids are byte-identical, non-ASCII seeds no longer collide into a wedged append (plan 202).
* **Update**: Amend ADR 0006: the append transaction declines delivery into a terminally cancelled or failed workflow, and a refused wake source still settles its own durable row (plan 201).
* **Add**: Record exact workflow discovery: the keiro\_workflows row is the complete wake ledger, and the suspend write arbitrates against wake delivery under the per-step advisory lock (plan 200).
* **Update**: Amend ADR 0007: only a fresh journal append is a successful sleep fire, so a stale re-fire never clears a live wake\_after hint (plan 200).
* **Update**: Amend ADR 0004: a warning policy may only name a code the selected command can emit (plan 199).
* **Update**: Amend ADR 0013: coverage findings obey the invocation's warning policy and enter the check report; severity unchanged (plan 199).

## 2026-08-05
* **Update**: Amend ADR 0021: wire-key aliases are exempt from the case convention and validated structurally (whitespace, control characters); collision planning uses the emitted selector (plan 199).
* **Update**: Amend ADR 0004: refuse the eight accepted-but-unimplemented spec surfaces on the language-4 tiering; only emit source/key/discriminant names stay descriptive-only (plan 199).
* **Update**: Amend ADR 0020: the authoritative generated build inventory is the role-bearing Cabal fragment, not keiro-dsl-manifest.\* (plan 199).
* **Update**: Replace historical record/manifest path authority with current explicit-slot ledger and Cabal-fragment names (plan 198).
* **Add**: Define role-bearing sidecar names, explicit ledger slots, lossless migration, and forward-compatible conformance history (plan 198).
* **Update**: Record strict, warning, and descriptive-only boundaries for every accepted service surface (plan 197).
* **Update**: Require explicit signatures, semantic import planning, and zero-warning generated conformance output under -Wall (plan 196).
* **Update**: Clarify generated behavior evidence with stable human-attributable subjects and actual/expected runtime values (plan 196).
* **Update**: Define tracked record and manifest twins as clean-checkout conformance history
* **Update**: Record located empty-node and pure scaffold-planning refusals at check, with one shared defense-in-depth gate pipeline (plan 194).
* **Update**: Record effective-language notices, explicit language floors, per-invocation warning denial, and the check-report/1 machine contract (plan 193).
* **Update**: Record mode-aware initial live probes, source-wide transition edge identity, and duplicate generated-declaration preflight (plan 191).
* **Update**: Add the field-identity validation, selector-only build advisory, and aggregate/public wire-key evolution boundaries (plan 192).
* **Update**: Make the generated occurrence reserved set exactly the 23 GHC-rejected term identifiers and record the contextual-word compile probe (plan 192).
* **Add**: Define independent DSL, generated-selector, and wire-key identities for direct aggregate and contract fields (plan 192).

## 2026-08-04
* **Update**: Define the generated Haskell naming edition and idiomatic occurrence policy (plan 190).
* **Update**: Record explicit backup-backed source moves for generated-name migrations (plan 190).
* **Update**: Route generated Haskell references through the checked naming plan while preserving consumer identities (plan 190).

## 2026-08-03
* **Add**: Record one opt-in service conformance package, an explicit runtime-package authority, one runtime-owned facade, and create-once service expectations (plan 188).
* **Add**: Record the generated Haskell language and local-extension contract (plan 185).
* **Update**: Record deterministic module-level Haskell import planning: unique consumer types use explicit unqualified imports, collisions and external APIs use stable short aliases, complete identities remain semantic provenance, and create-once modules stay untouched (plan 184).
* **Update**: Make language 4 the stable authoring and primary conformance contract (plan 183).

## 2026-08-02
* **Update**: Record stamped generated banners and the 0.9 generated-API hygiene contract (plan 182).
* **Update**: Record runtime capability profiles, the frozen canonical fingerprint encoder, and the widened snapshot hash (plan 181).
* **Update**: Record check-time policy, duplicate, identity, and envelope gates (plan 180).
* **Update**: Collapse version-2 checked guards and writes into one readable authoritative transducer and make stale generated cleanup depend on exact-banner provenance plus unchanged-byte evidence (plan 179).
* **Update**: Record language-4 typed integration-contract TypeID admission and rollout semantics (plan 178).

## 2026-08-01
* **Update**: Record explicit released syntax/runtime profiles and structured span-aware frontend failure phases (EP-175).
* **Update**: Record located surface syntax and explicit lowering before the normalized Spec graph.
* **Update**: Record language-3 TypeID-v7 admission authority, safe-public and legacy-internal generated ownership, exact nominal domains, snapshot miss behavior, and boundary-specific evolution classification (plan 171).
* **Update**: Record declaration-scoped nominal equality authority, shared-owner projection witnesses, exact consumer ID and enum domains, conservative legacy generated IDs, and generated-transition Hole omission (plan 170).
* **Update**: Amend ADRs 0016 and 0004 with the checked service-level effective semantic contract, explicit legacy `Spec` wrappers, contract-aware planning/fingerprints, additive history, and refusal-before-write boundary (plan 169).
* **Update**: Define the context-level generated Nominals authority, aggregate use-closure imports, and non-destructive Keiro 0.6 layout adoption (plan 168).

## 2026-07-31
* **Update**: Accept ADR 0017 after authoritative scalar transducer conformance landed, and align ADRs 0003, 0004, 0012, and 0016 with generated/Hole ownership, exact arithmetic, conservative verification, and fold-version remedies (plan 161).
* **Update**: Extend ADR 0012's total-binding inventory to consumer-owned direct IDs, enums, and nominal scalars (plan 158).
* **Update**: Extend ADR 0004's earliest-boundary inventory with nominal declaration, provenance-diff, and bound-ID decoder-tightening gates (plan 158).
* **Add**: Propose explicit generated or Hole behavior ownership for aggregate transitions so the escape hatch remains permanent without allowing silent overrides.
* **Update**: Accept ADR 0016 after source-language dispatch, provenance inspection, workspace composition, scaffold history, and replay-neutral diff conformance landed (plan 160).
* **Added**: Record source-language parser dispatch, per-document provenance around semantic Spec, and provenance-only compatibility (plan 160).
* **Update**: Amend ADR 0004 with earliest-boundary direct aggregate type, initial-value, and guard-capability diagnostics (plan 157).
* **Update**: Amend ADR 0012 with the single resolved aggregate type/capability authority and total lowering contract (plan 157).

## 2026-07-29
* **Update**: Record whole-workspace diff composition plus OwnershipMoved and WorkspaceAuthorityChanged advisory boundaries (plan 155).
* **Added**: Record workspace-keyed scaffold history, per-module source ownership, and attributable adoption from per-context records (plan 154)
* **Update**: Draw the diagnostic-code boundary at composition: manifest syntax refusals stay uncoded like spec parse errors (plan 153)
* **Added**: Record the service workspace identity, single-owner member composition, and manifest authority rules (plan 153)

## 2026-07-28
* **Update**: Amend ADR 0004 with reporting-only coverage, opt-in opacity gates, and consumer-compiled historical codec evidence ownership (plan 152).
* **Added**: Record reporting-first mapped-type coverage, named structural/opaque boundaries, and explicit operator-owned opacity gates (plan 152).
* **Update**: Record create-once binding skeletons and exact nominal generic derivation as downstream conveniences under ADR 0012 (plan 151).
* **Update**: Amend ADR 0004 with structural binding, mapped-codec golden, fixture-coverage, and scaffold-drift gate ownership (plan 150).
* **Update**: Accept ADR 0012 after structural binding, codec, projection, replay, mutation, and benchmark conformance landed (plan 150).
* **Update**: Record the landed checked graph, total traversal algebras, root-path expansion, wire-only fingerprints, and synthesized-evidence policy.
* **Update**: Add mapped declaration, recursive evolution, provenance, and weak-golden evidence boundaries to the gate inventory.
* **Update**: Record the compatibility-vector refinement of the diff classification contract.
* **Update**: Record the generated-harness forward/replay equality assertion as the conformance-CI gate for forward-versus-replay state divergence (plan 147).
* **Update**: Name defaultStateCodecWithFold and FoldVersion as the first-class hand-written fold-discriminator contract.
* **Added**: Record one private-event schema authority, total structural bindings, explicit snapshot-cache invalidation, and schema-derived Keiki projection provenance.

## 2026-07-27
* **Update**: Add the scope-sequenced close rule: an unclosed Kafka consumer keeps polling and starves its partitions, so close must never be deferred to the garbage collector.
* **Update**: Extend the consumer contract with the converse obligation: routine partition conditions and idle commits must not kill a consumer, and trace context is per-record.
* **Added**: Record the Kafka consumer fatal-observability contract: fatals are reported in-band as RdKafkaRespErrFatal from every poll in both callback poll modes, via a commit-pinned hw-kafka-client fork.
* **Migration**: Adopt the shared architecture-decision profile.
