---
okf_version: "0.2"
---

# Bug Report

- [Process-manager and router worker heaps grow during steady write-side load](1-write-side-workers-retain-heap-during-steady-soak.md) - Process-manager and router workers retain increasing post-major-GC heap during a five-minute steady write-side workload.
- [Command workload retains heap with seed verification disabled](2-command-workload-retains-heap-with-seed-verification-disabled.md) - Post-major-GC live heap grows during a command soak with a 10000-event history even when seed verification is disabled.
- [Job worker exits after polling backend termination](3-job-worker-exits-after-polling-backend-termination.md) - A continuous worker exits after its polling backend is terminated and leaves later jobs queued.
- [Long-poll job worker consumes a read attempt without handler delivery](4-long-poll-job-worker-consumes-read-attempt-without-handler.md) - Long polling can consume retry budget after process death without a corresponding handler call.
- [Stale outbox publisher finalizes another publisher's reclaimed claim](5-stale-outbox-publisher-finalizes-reclaimed-claim.md) - A resumed publisher can mark a newer claim failed or dead after its publisher reported success.
- [Six long-poll processors can leave a job queued on the three-connection runtime pool](6-long-poll-processors-starve-the-job-runtime-pool.md) - Excess long-poll processors can leave a job queued until a smaller worker takes over.
- [Continuous worker dead-letters an exhausted job without a process span](7-pre-handler-dead-letter-has-no-process-span.md) - A pre-handler retry-ceiling dead letter emits no per-message process span.
- [Child completion crash strands the waiting parent](8-child-completion-crash-strands-the-waiting-parent.md) - A child workflow process killed after its completion marker commits and before the parent wake commits leaves the parent suspended permanently.
- [pgmq dlq read JSON renders the DLQ message id with a derived Show](9-pgmq-dlq-read-json-renders-message-id-with-show.md) - keiro-ops --json pgmq dlq read emits dlq_message_id as the Haskell Show rendering "MessageId {unMessageId = N}" instead of a number.
- [Initial hole harness requires acceptance from empty registers despite history-backed witnesses](10-initial-hole-harness-requires-acceptance-from-empty-registers.md) - DSL 0.20.0.0 falsely fails Rei's valid guarded clear in both generic initial acceptance and forward/replay probes.
- [Read-model harness imports an inconsistent name for a keyword segment](11-read-model-harness-imports-inconsistent-keyword-segment-name.md) - Keiro DSL accepts a read-model name ending in the snake-case segment type, but its generated definition and harness import disagree on capitalization and fail compilation.
- [Operator schema verification flags Keiro's own external-read binding view as drift](12-ops-schema-verification-flags-keiro-managed-binding-view.md) - keiro-ops compares the live keiro schema against a migrations-only snapshot, so the binding view Keiro creates for every all-rows external-read contract is reported as drift and every mutating operator command refuses without --allow-schema-drift.
- [A versioned-rebuild cutover deadline can surface as an untyped statement timeout](13-versioned-cutover-deadline-surfaces-as-statement-timeout.md) - Under load, resuming a versioned rebuild whose target relations are held past the cutover lock deadline returned UnexpectedServerError 57014 instead of VersionedCutoverDeadlineExceeded.
- [An untraced timer reschedule clears the stored trace context](14-untraced-timer-reschedule-clears-stored-trace-context.md) - scheduleTimerTx re-arms a scheduled timer with trace columns taken unconditionally from the new request, so an untraced reschedule clears the creation context and the fire span is unlinked.
- [keiro-dsl diff crashes on an empty replay body list and writes no report](15-diff-crashes-on-an-empty-replay-body-list.md) - The released compatibility comparator terminated with NonEmpty.fromList: empty list while comparing a changed aggregate fold, so the consumer received neither a verdict nor a JSON report.
- [keiro-dsl check crashes on a mapped register projection used in a write expression](16-check-crashes-on-a-mapped-register-projection-in-a-write-expression.md) - Strict check terminated with an uncaught MissingHaskellReference raised from the scaffold planner when a write expression subtracted a field projected from a mapped structural register.
- [A transducer with only register-rooted nominal comparisons imports names it does not use](17-transducer-imports-unused-names-for-register-rooted-nominal-guards.md) - The generated transducer imports RegFieldsOf, and parse<Id> for a guard literal, when no command-rooted alias or parsed literal uses them, so it fails to compile under -Werror.
- [Two guarded transitions for one command out of the initial state are refused by a generated-name collision](18-initial-state-guarded-pair-refused-by-harness-name-collision.md) - check refuses two transitions for one command out of the initial state with a harness name collision and an internal planning invariant, while the same pair out of any other state passes.
- [A transition that reads only registers binds the command payload unused](19-transducer-binds-the-command-payload-unused-for-a-register-only-transition.md) - The generated transducer names the payload binder d for any guarded or writing transition, so one that never reads the command fails to compile under -Werror.
- [keiro-dsl check accepts reaction processes with unresolved references and unsafe values](20-check-accepts-reaction-processes-with-unresolved-references.md) - check validates a reaction process only through the typed reaction checker, so an undeclared target, an illegal saga category or a zero timer ceiling passes and scaffold generates wrong code.
- [A declaration after an aggregate fails to parse when its first word is not reserved](21-a-declaration-after-an-aggregate-fails-to-parse-when-its-first-word-is-not-reserved.md) - An aggregate ending in a transition or a states line reads a following target, fragment, rebuild-group, external-read or language line as its own, so a valid source parses only in some declaration orders.
- [keiro-dsl pretty adds silent no-action to a reaction process that omits it](22-pretty-adds-silent-no-action-to-a-process-that-omits-it.md) - pretty prints silent no-action after every accepted block, so a source check refuses with ProcessSilentArmMissing is accepted after pretty.
- [An all-accepted domain-outcomes aggregate generates a silent classifier that does not compile](23-an-all-accepted-domain-outcomes-aggregate-generates-a-classifier-with-unused-bindings.md) - The generated SilentDecision classifier binds registers and command and never uses them when every transition is outcome accepted.
- [An enum constructor named like a Prelude or runtime constructor generates code that does not compile](24-an-enum-constructor-named-like-a-prelude-or-runtime-constructor-generates-code-that-does-not-compile.md) - check accepts enum constructors named Nothing or Never, and the generated Nominals and EventStream modules do not compile because the name is ambiguous with an unqualified import.

## Status and plan coverage

Audited on 2026-09-30 against plan progress, recorded validation, current source,
and implementation commits, and re-audited on 2026-12-03 against release tags and
plan progress for all nineteen reports. All nineteen reports have valid lifecycle statuses under
`mori/bug-reports-profile.dhall`. Plan coverage is recorded separately from the bug
status: an unimplemented plan does not make a report `in-progress` or `fixed`.
`confirmed` requires reproduction by the owning repository; the local reproduction
steps in plans 299, 300, and 301 are still unchecked.

| Report | Status | Plan | Implementation |
| --- | --- | --- | --- |
| [BUG-1](1-write-side-workers-retain-heap-during-steady-soak.md) | `duplicate` | [297](../plans/297-isolate-and-fix-write-side-worker-heap-retention-under-steady-subscription-load.md) | Completed; upstream publisher fix released in kiroku-store 0.9.0.1. Full live-worker soak remains a follow-up. |
| [BUG-2](2-command-workload-retains-heap-with-seed-verification-disabled.md) | `duplicate` | [298](../plans/298-isolate-and-fix-command-runner-heap-retention-over-long-snapshotted-histories.md) | Completed; attribution and retention controls validated, independent verification bound implemented. |
| [BUG-3](3-job-worker-exits-after-polling-backend-termination.md) | `reported` | No plan for this failure | Open; earlier transient-poll retry work does not resolve this observation. |
| [BUG-4](4-long-poll-job-worker-consumes-read-attempt-without-handler.md) | `reported` | [300](../plans/300-poll-pgmq-client-side-for-long-poll-job-workers-to-fix-bug-4-and-bug-6.md) | Unimplemented; 0/15 progress items checked. |
| [BUG-5](5-stale-outbox-publisher-finalizes-reclaimed-claim.md) | `fixed` | [362](../plans/362-close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock.md) (supersedes [299](../plans/299-fence-outbox-finalization-by-claim-generation-to-fix-bug-5.md)) | Fixed on master; finalization is fenced on the claim's attempt_count; 0.28.0.0. |
| [BUG-6](6-long-poll-processors-starve-the-job-runtime-pool.md) | `reported` | [300](../plans/300-poll-pgmq-client-side-for-long-poll-job-workers-to-fix-bug-4-and-bug-6.md) | Unimplemented; 0/15 progress items checked. |
| [BUG-7](7-pre-handler-dead-letter-has-no-process-span.md) | `reported` | [301](../plans/301-trace-pre-handler-dead-letters-on-the-continuous-job-worker-to-fix-bug-7.md) | Unimplemented; 0/12 progress items checked. |
| [BUG-8](8-child-completion-crash-strands-the-waiting-parent.md) | `reported` | No plan for this failure | Open; reported from the Kenshou child completion crash-window scenario. |
| [BUG-9](9-pgmq-dlq-read-json-renders-message-id-with-show.md) | `reported` | No plan for this failure | Open; reported from the Kenshou operator cross-check scenario. |
| [BUG-10](10-initial-hole-harness-requires-acceptance-from-empty-registers.md) | `fixed` | [309](../plans/309-prove-hole-owned-initial-edges-through-history-backed-witnesses-in-generated-harnesses-to-fix-bug-10.md) | Completed; history-backed initial-hole acceptance and persisted-codec replay pass aggregate and whole-service proofs, all eight witness mutations fail by name, and the full verification gate passes. Fixed version: `0.21.0.0`. |
| [BUG-11](11-read-model-harness-imports-inconsistent-keyword-segment-name.md) | `fixed` | [310](../plans/310-derive-generated-declaration-stems-from-whole-logical-names-to-fix-bug-11.md) | Implemented; keyword-segment conformance suite compiles and the full verification gate passes. Fixed version: `0.21.0.0`. |
| [BUG-12](12-ops-schema-verification-flags-keiro-managed-binding-view.md) | `fixed` | [311](../plans/311-recognise-runtime-managed-read-objects-in-schema-verification-to-fix-bug-12.md) | Registry-aware verification implemented; runtime, migration, operator, CLI, and full verification checks pass. `fixedVersion: 0.21.0.0`. [Original reproduction](evidence/BUG-12-master-binding-view-drift.txt). |
| [BUG-13](13-versioned-cutover-deadline-surfaces-as-statement-timeout.md) | `confirmed` | [348](../plans/348-bound-versioned-cutover-lock-waits-without-leaking-transaction-timeouts-to-fix-bug-13-and-ir-47.md) | Unimplemented. The leaked transaction-local timeouts and both escape paths for 57014 reproduce on the 0029 helpers; the gate failure under load was not re-run. Same root cause as IR-47. [Owner reproduction](evidence/BUG-13-leaked-cutover-timeouts.txt). |
| [BUG-14](14-untraced-timer-reschedule-clears-stored-trace-context.md) | `fixed` | [349](../plans/349-preserve-stored-timer-trace-context-across-untraced-reschedules-to-fix-bug-14.md) | Re-arm keeps the stored trace pair when untraced and replaces it when traced; the durable tracing regression failed before the fix, and the full suite and verification gate pass. `fixedVersion: 0.27.0.0`. [Original reproduction](evidence/BUG-14-untraced-reschedule-clears-trace-context.txt). |
| [BUG-15](15-diff-crashes-on-an-empty-replay-body-list.md) | `fixed` | [351](../plans/351-make-keiro-dsl-diff-total-over-empty-replay-body-lists-to-fix-bug-15.md) | The comparator classifies a removed replay body beside a partial replay-only twin and writes the report; the unit and command-line regressions failed before the fix. `fixedVersion: 0.27.0.0`. [Owner reproduction](evidence/BUG-15-master-partial-replay-twin-crash.txt). |
| [BUG-16](16-check-crashes-on-a-mapped-register-projection-in-a-write-expression.md) | `fixed` | [352](../plans/352-plan-transducer-imports-for-write-expression-root-types-to-fix-bug-16.md) | `check` refuses a projected field in a write expression with a located error instead of crashing; Keiki admits projections in guards only, so the source is unsupported. `fixedVersion: 0.27.0.0`. [Owner reproduction](evidence/BUG-16-master-write-projection-import-crash.txt). |
| [BUG-17](17-transducer-imports-unused-names-for-register-rooted-nominal-guards.md) | `fixed` | [354](../plans/354-emit-transducer-imports-only-for-names-the-module-uses-to-fix-bug-17.md) | Imports follow use; compiled regression in `keiro-dsl-conformance-initial-guarded-pair`. `fixedVersion: 0.27.0.0`. [Reproduction](evidence/BUG-17-master-unused-transducer-imports.txt). |
| [BUG-18](18-initial-state-guarded-pair-refused-by-harness-name-collision.md) | `fixed` | [355](../plans/355-probe-an-initial-state-command-once-so-guarded-initial-pairs-scaffold-to-fix-bug-18.md) | One probe per command; a hole-owned transition sharing its command is still refused. `fixedVersion: 0.27.0.0`. [Reproduction](evidence/BUG-18-master-initial-state-pair-harness-collision.txt). |
| [BUG-19](19-transducer-binds-the-command-payload-unused-for-a-register-only-transition.md) | `fixed` | [354](../plans/354-emit-transducer-imports-only-for-names-the-module-uses-to-fix-bug-17.md) | Found by the BUG-17/18 regression suite and fixed with it. `fixedVersion: 0.27.0.0`. [Reproduction](evidence/BUG-19-master-unused-payload-binder.txt). |
| [BUG-20](20-check-accepts-reaction-processes-with-unresolved-references.md) | `fixed` | [357](../plans/357-validate-every-reference-and-safety-rule-in-reaction-processes.md) | Every reference and bound of a reaction process is checked before the typed checker; one error per wrong clause. `fixedVersion: 0.28.0.0`. [Owner reproduction](evidence/BUG-20-master-reaction-process-unvalidated.txt). |
| [BUG-21](21-a-declaration-after-an-aggregate-fails-to-parse-when-its-first-word-is-not-reserved.md) | `fixed` | [358](../plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md) | Every ordered pair of declarations parses; `DeclarationOrderSpec` pins it. `fixedVersion: 0.28.0.0`. REV-21 finding F2, reproduced on master with the aggregate starter and a following rebuild-group block. [Owner reproduction](evidence/BUG-21-master-declaration-order.txt). |
| [BUG-22](22-pretty-adds-silent-no-action-to-a-process-that-omits-it.md) | `fixed` | [358](../plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md) | `pretty` prints silent no-action only where the source has it. `fixedVersion: 0.28.0.0`. REV-21 finding F3, reproduced on master with `process-reactions-silent-missing.keiro`. [Owner reproduction](evidence/BUG-22-master-pretty-adds-silent-no-action.txt). |
| [BUG-23](23-an-all-accepted-domain-outcomes-aggregate-generates-a-classifier-with-unused-bindings.md) | `fixed` | [358](../plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md) | The all-accepted classifier binds only the edge reference and compiles under `-Werror`. `fixedVersion: 0.28.0.0`. REV-21 finding F7; the generated classifier is quoted from a master scaffold. [Owner reproduction](evidence/BUG-23-master-all-accepted-classifier.txt). |
| [BUG-24](24-an-enum-constructor-named-like-a-prelude-or-runtime-constructor-generates-code-that-does-not-compile.md) | `confirmed` | — | Not planned. Found under plan 358 M5; reported to the owner. [Evidence](evidence/BUG-24-master-enum-constructor-name-collision.txt). |
| [BUG-25](25-two-workflow-identities-can-share-one-journal-stream.md) | `fixed` | [365](../plans/365-prevent-two-workflow-identities-from-sharing-one-journal-stream.md) | Migration `0035` admits one live identity per journal stream; a second start fails with `WorkflowStreamShared`, and collection keeps a shared stream until its last member is gone. `fixedVersion: 0.28.0.0`. Two accepted identities split one string at different hyphens and share `wf:<name>-<id>`. [Reproduction](evidence/BUG-25-master-shared-workflow-journal-stream.txt). |
| [BUG-26](26-check-crashes-when-an-owner-symbol-lives-in-the-mapped-types-own-module.md) | `fixed` | [367](../plans/367-support-checked-arithmetic-on-natural-wrappers-in-aggregate-writes.md) | No skeleton is planned for a module that defines the type its own symbols refer to; `check` no longer ends with an uncaught `HaskellSelfImport` |

BUG-10 was added on 2026-10-13 after the historical audit above. Its two failing
assertions share one reproduction. Later that day the owning repository validated the
generator diagnosis from source and wrote plan 309. Its compiled aggregate and
generated whole-service fixtures reproduce the two failures, while its behavior
report passes. Plan 309's repair now passes the full verification gate and all
witness mutations, so BUG-10 is `fixed`; the repair first shipped in 0.21.0.0. It is separate from
completed IR-18's replay-only mode/layout repair.

BUG-11 was merged from GitHub PR #6 on 2026-10-13. The owning repository reproduced
it on master the same day, set `confirmed`, and wrote plan 310. The compiled
Language 6 regression reproduced GHC-61689 before the repair; it and the full
verification gate now pass. The report is `fixed`; the repair first shipped in 0.21.0.0.

BUG-12 was merged from GitHub PR #7 on 2026-10-13. The owning repository confirmed the
cause from master source the same day and wrote plan 311. The compiled owner fixture
reproduced the exact binding-view drift on 2026-10-14. Registry-aware verification
and the full gate now pass; status is `fixed`, and the repair first shipped in 0.21.0.0.

BUG-13 and BUG-14 were reported from this repository on 2026-11-18 and 2026-11-19. The
owning repository validated both on 2026-11-19, set `confirmed`, and wrote plans 348 and
349. BUG-13's confirmation covers the defect in the helpers, reproduced with the
migration SQL on a scratch database; the intermittent gate failure was not re-run.
BUG-14's compiled regression reproduced the cleared pair through `scheduleTimerTx` on
2026-12-02, and the pair-preserving statement landed the same day; status is `fixed`
with `fixedVersion: unreleased`.

BUG-15 and BUG-16 were reported by Keiei on 2026-12-02 from its friction entries FRIC-11
and FRIC-15. The owning repository reproduced both on master the same day, set
`confirmed`, and wrote plans 351 and 352. BUG-15's suggested fix of returning `Nothing`
for an empty guard list is unsound and is recorded as such in the report.
Both were fixed the same day. BUG-16 was resolved by refusing the source, not by accepting
it as its plan first intended: Keiki's default validation refuses a projection in an
edge update.

BUG-17 and BUG-18 were found by the owning repository on 2026-12-03 (UTC) while building the
replay disjointness characterization suite of plan 353. Both reproduce from reduced
specifications. Both were fixed the same day under plans 354 and 355, whose regression
suite found BUG-19, fixed under plan 354. One part of BUG-18 remains: a hole-owned
initial transition that shares its command with another is still refused.

BUG-20 comes from review REV-21 (finding F1) and was reproduced on master on 2026-12-10
(UTC) with the reaction process starter and ten single-clause edits, nine of which
`check` accepts. It was fixed the same day under plan 357, under MasterPlan 49.

BUG-21, BUG-22 and BUG-23 come from review REV-21 (findings F2, F3 and F7) and were
reproduced on master on 2026-12-10 (UTC). They were fixed on 2026-12-11 under plan 358,
under MasterPlan 49.

BUG-24 was found on 2026-12-11 (UTC) while implementing plan 358 and has no plan yet.

BUG-25 was found while drafting plan 365 on 2026-12-09 and reproduced on master on
2026-12-11 (UTC) under its milestone M1. Plan 365, under MasterPlan 49, fixed it on master.

BUG-26 was found while drafting plan 367 on 2026-12-20 and fixed on master under it on
2026-12-21 (UTC).
