# Bundle Update Log

## 2026-12-21
* **Update**: BUG-26 records and fixes a `check` crash when an owner symbol lives in the mapped type's own module (plan 367).

## 2026-12-12

* **Update**: BUG-5, BUG-20 to BUG-23 and BUG-25 record `fixedVersion: 0.28.0.0`; the 0.28.0.0 release commit tags their fixes.

* **Update**: BUG-14 to BUG-19 record `fixedVersion: 0.27.0.0`; each fix commit is an ancestor of the 0.27.0.0 tags, and the 0.27.0.0 changelogs describe them. BUG-5, BUG-20 to BUG-23 and BUG-25 stay `unreleased` until the 0.28.0.0 tag.

* **Update**: BUG-5 fixed on master under plan 362, which supersedes plan 299: every outbox finalization takes an OutboxClaim and matches the claim's attempt_count, so a reclaimed publisher's late mark changes nothing; no migration.

## 2026-12-11

* **Update**: BUG-25 fixed on master under plan 365: migration 0035 admits one live workflow identity per journal stream, marks and parks the members of streams already shared, and collection deletes a shared stream only with its last member.
* **Addition**: BUG-25, reproduced on master under plan 365 M1: two accepted workflow identities that split one string at different hyphens share a journal stream, replay each other's steps, and collecting one deletes the other's journal; plan 365 plans the repair.
* **Update**: The index rows of BUG-21, BUG-22 and BUG-23 now show them fixed under plan 358, as their reports already did.
* **Update**: BUG-21, BUG-22 and BUG-23 fixed on master under plan 358: declarations parse in any order, pretty prints silent no-action only where the source has it, and an all-accepted domain-outcomes aggregate generates a classifier that compiles.
* **Addition**: BUG-24, found under plan 358 M5: an enum constructor named Nothing or Never passes check and the generated modules do not compile; not planned yet.

## 2026-12-10

* **Addition**: BUG-21, BUG-22 and BUG-23 from REV-21 findings F2, F3 and F7, reproduced on master: declaration order changes whether a source parses, pretty adds silent no-action, and an all-accepted domain-outcomes aggregate generates a classifier with unused bindings; plan 358 plans the repairs.
* **Update**: BUG-20 fixed on master under plan 357: check resolves every reference and bound of a reaction process before the typed checker and reports one error per wrong clause; fixedVersion is unreleased.
* **Addition**: BUG-20 from REV-21 finding F1, reproduced on master: check accepts a reaction process with an undeclared target, an illegal saga category and other unresolved or unsafe clauses; plan 357 plans the repair.

## 2026-12-03

* **Update**: BUG-10, BUG-11 and BUG-12 fixedVersion unreleased → 0.21.0.0: the plan 309, 310 and 311 fix commits (dd7244f4, 3081a9b2, b13d814d/943a2a09) are contained in the 0.21.0.0 tags of keiro-dsl, keiro-migrations and keiro-ops, the keiro-dsl and keiro-ops changelogs record the fixes, and keiro-dsl 0.21.0.0 is on Hackage. Current-status prose and the index table now say so.


* **Status audit**: Reconciled all 19 reports against plan progress, current source and the keiro 0.21.0.0–0.26.0.0 release tags. No lifecycle status changed: BUG-3 to BUG-9 remain reported (plans 299, 300 and 301 are unstarted; BUG-3, BUG-8 and BUG-9 have no plan, and the BUG-9 Show rendering is still in Keiro.Ops.Pgmq), BUG-13 remains confirmed with plan 348 unstarted, and BUG-14 to BUG-19 remain fixed and unreleased because no release tag contains their fix commits.

* **Update**: BUG-18 fixed on master under plan 355: one acceptance probe and one forward/replay probe per command; a hole-owned transition sharing its command with another initial transition is still refused.
* **Update**: BUG-17 fixed on master under plan 354: RegFieldsOf is imported only for a command-rooted alias and parse<Id> only for a parsed literal.
* **Addition**: BUG-19 found by the owner and fixed under plan 354: a transition that reads only registers bound the command payload as d unused.
* **Addition**: BUG-18 found by the owner: two guarded transitions for one command out of the initial state are refused by a harness name collision and an internal planning invariant; reproduced, no plan.
* **Addition**: BUG-17 found by the owner: a transducer whose guards have only register-rooted nominal comparisons imports RegFieldsOf, and parse<Id> for a guard literal, unused; reproduced, no plan.

## 2026-12-02
* **Update**: BUG-16 fixed on master under plan 352: check refuses a projected field in a write expression with AggregateExpressionWriteProjectionUnsupported; accepting the source was abandoned because Keiki reports ProjectionOutsideGuard; fixedVersion is unreleased.
* **Update**: BUG-15 fixed on master under plan 351: the comparator keeps an absent live guard union distinct from the true guard, reports AggGuardTightened beside a partial replay-only twin and writes the report; fixedVersion is unreleased.
* **Update**: BUG-16 confirmed on master: a register-rooted projection in a write expression names an owner type the transducer import plan never collected; plan 352 plans the repair.
* **Update**: BUG-15 confirmed on master from a reduced fixture: a removed replay body with a partial replay-only twin forces the empty guard union; the suggested Nothing fix is unsound; plan 351 plans the repair.
* **Addition**: BUG-16 reported by Keiei: strict check ends in an uncaught MissingHaskellReference for a mapped register projection in a write expression; read in source, not reproduced by the owner.
* **Addition**: BUG-15 reported by Keiei: keiro-dsl diff ends in NonEmpty.fromList on an empty replay body list and writes no report; read in source, not reproduced by the owner.
* **Update**: BUG-14 fixed on master under plan 349: an untraced re-arm keeps the stored traceparent/tracestate pair and a traced one replaces it; the durable tracing regression failed before the fix and the full keiro-test suite and just verify pass; fixedVersion is unreleased.

## 2026-11-19

* **Update**: BUG-14 confirmed and tracked by ExecPlan 349: scheduleTimerStmt on master clears both trace columns on an untraced re-arm on PostgreSQL 18.6; the candidate statement keeps the stored pair and replaces it on a traced re-arm; transcript appended to the evidence file.


* **Update**: BUG-13 confirmed and tracked by ExecPlan 348: the 0029 lock helpers leave transaction-local statement_timeout and lock_timeout set, later statements and the relation-lock statement can be cancelled outside the handlers, and the leak is what holds a two-relation attempt to its deadline; evidence retained. The gate failure under load was not re-run. Same root cause as IR-47.

* **Addition**: BUG-14 records that scheduleTimerTx re-arms a scheduled timer with traceparent/tracestate taken unconditionally from the new request, so an untraced reschedule clears the stored creation context and the fire span is unlinked; SQL reproduced on PostgreSQL 17.11, evidence retained.

## 2026-11-18
* **Update**: BUG-13 reported: a 100 ms versioned cutover deadline surfaced as UnexpectedServerError 57014 under full-gate load; suspected transaction-local statement_timeout left by the 0029 lock helpers.

## 2026-10-14
* **Update**: BUG-12 fixed on master under plan 311: registry-aware comparison passes runtime, migration, operator, CLI, and full just verify gates; fixedVersion is unreleased.
* **Update**: BUG-12 confirmed: compiled all-rows contract fixture reproduces unexpected binding-view drift on master; evidence retained and regression pending plan 311.
* **Update**: BUG-11 fixed: whole-name generated stems and bounded import audit pass Language 6 keyword-segment conformance and full verification
* **Update**: BUG-11 in progress: Language 6 conformance suite reproduces GHC-61689
* **Update**: BUG-10 fixed/unreleased: history-backed aggregate and whole-service proofs, all eight witness mutations, corpus freshness, and the full Nix-shell verification gate pass.

## 2026-10-13
* **Update**: BUG-10 confirmed: the compiled history-dependent fixture fails both initial clear harness rows while its behavior report passes.
* **Update**: BUG-12 is tracked by ExecPlan 311, which makes live-schema verification consult keiro.keiro\_managed\_read\_objects so runtime-created binding views are expected while unregistered views stay reported; status remains reported until the compiled fixture fails.
* **Update**: BUG-11 is tracked by ExecPlan 310, which derives every generated declaration stem once from the whole logical name, shares the read-model stem between the definition and the harness import, adds a compiled keyword-segment conformance suite, and audits generated-to-generated explicit imports before scaffold writes.
* **Update**: BUG-11 is confirmed by the owning repository: the report's minimal specification reproduces on master after 0.20.0.0 with keiro-dsl scaffold and GHC 9.12.4 (GHC-61689 on the untouched read-model harness; the renamed control type-checks); the transcript is retained under evidence/.
* **Update**: BUG-10 is tracked by ExecPlan 309, which validates the generator diagnosis from source, reproduces the generated probe shape in keiro, and plans witness-backed harness rows for hole-owned initial edges; status remains reported until the compiled fixture fails.
* **Addition**: BUG-10 records false failing initial-hole acceptance and forward/replay probes for Rei's history-dependent ClearProperty. Retain consumer gate evidence, generator diagnosis and repair acceptance; owner investigation remains pending, separate from completed IR-18.

## 2026-10-03
* **Addition**: BUG-9 records that `keiro-ops --json pgmq dlq read` renders `dlq_message_id` with pgmq-core's derived `Show` instead of a number.
* **Addition**: BUG-8 records a parent left suspended permanently when its child's process dies between the child's completion marker and the parent wake.

## 2026-09-30
* **Update**: BUG-7 is tracked by ExecPlan 301, which confirms from adapter and shibuya source that the retry ceiling runs on the adapter's source stream before the supervised runner opens the process span, and plans the fix inside keiro's handler.
* **Update**: Audit all seven lifecycle statuses and plan coverage: BUG-1/BUG-2 remain duplicate with completed plans 297/298; BUG-4/BUG-6 link unimplemented plan 300; BUG-5 links unimplemented plan 299; BUG-3/BUG-7 remain reported with no plan addressing their specific failures. Add per-report implementation notes and the index summary.
* **Addition**: BUG-12 records keiro-ops reporting Keiro's own `external_read_<function>_binding` view as schema drift, because the expected snapshot is generated from migrations alone; every mutating operator command on a service with an all-rows external-read contract refuses without `--allow-schema-drift`.

## 2026-09-28
* **Addition**: BUG-11 records released read-model generation producing different definition and harness-import spellings when a snake-case name contains the Haskell keyword segment `type`; an untouched minimal harness fails compilation and a renamed control succeeds.

## 2026-09-25
* **Update**: BUG-2 attribution controls pass with released Kiroku 0.9.0.1 and bounded verification threads
* **Update**: BUG-1 and BUG-2 duplicates now point to released kiroku-store 0.9.0.1
* **Update**: BUG-2 is a duplicate of mori://shinzui/kiroku/okf/bug-reports/concepts/BUG-3: a single-change Kiroku publisher fix reduced matched command-soak post-major live growth from 93.13 MB to 1.63 MB.
* **Update**: BUG-1 is a duplicate of mori://shinzui/kiroku/okf/bug-reports/concepts/BUG-3: both released worker profiles identify the Kiroku publisher thunk, and a strict-update comparison removes the large-object growth.

## 2026-09-24
* **Addition**: BUG-7 records a pre-handler retry-ceiling DLQ delivery that has no per-message process span despite traced enqueue.
* **Addition**: BUG-6 records a six-processor long-poll stall on the fixed three-connection job runtime pool; a one-processor replacement recovered the queued job.
* **Report**: Recorded a durable stale-publisher finalization race after outbox maintenance reclaims a row.
* **Addition**: BUG-3 records a continuous job worker exiting after polling backend termination; BUG-4 records long-poll read attempts consumed without handler delivery after process death. Both were reproduced by the Kenshou queue scenarios and remain reported pending upstream investigation.
* **Update**: BUG-1 and BUG-2 are tracked by ExecPlans 297 and 298, which attribute the retention across keiro, kiroku, and the Kenshou harness before any fix.
* **Addition**: BUG-1 records process-manager and router worker heap growth in
the steady write-side soak; BUG-2 records command-workload heap growth with
seed verification disabled. Both remain reported pending component isolation.

## 2026-09-23
* **Bootstrap**: Establish the bug-report bundle under the shared
`coordination.bugReports` profile.
