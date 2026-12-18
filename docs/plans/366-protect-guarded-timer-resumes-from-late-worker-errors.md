---
id: 366
slug: protect-guarded-timer-resumes-from-late-worker-errors
title: "Protect guarded timer resumes from late worker errors"
kind: exec-plan
created_at: 2026-12-18T15:07:59Z
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-18T15:07:59Z
---

# Protect guarded timer resumes from late worker errors

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

A foreground user must be able to retry a deliberately parked timer after a crash or session loss.
Today a background worker that finishes late can replace the reason for parking with its own error
message. The next authorized retry then fails the exact reason check. After this fix the original
reason, work and attempt count survive the late error, and the next legitimate claim succeeds. A
failing background action still records its error on an ordinary firing timer and the worker keeps
processing other timers.

[IR-36](../improvement-requests/support-atomic-guarded-dead-timer-resume.md) shipped in Keiro
0.16.0.0 under [ExecPlan 272](272-support-atomic-guarded-dead-timer-resume.md). This plan repairs a
later regression in that guarantee. Keep the completed request and its release evidence intact.


## Progress

- [ ] A background error report leaves a guarded timer entirely unchanged, including after expiry,
  while reports on ordinary firing rows still succeed.
- [ ] An exception from an older worker leaves the next authorized resume eligible. PostgreSQL tests
  prove the full sequence, independent owner and reason checks, and ordinary worker behavior.


## Surprises & Discoveries

On 2026-12-18 at `7ad0e30a`, the error writer introduced by `d56c2850` checked only the ID and
firing state. In an isolated PostgreSQL database I ran the claim, error and expiry recovery
statements from `keiro/src/Keiro/Timer/Schema.hs`. Starting with one attempt and reason `deferred`,
I compared the current error statement with the same statement restricted to rows without a resume
token. Each trial started from the same committed foreground claim using transaction rollback. The
columns below show the trial, state, attempts and reason.

```text
current_error|firing|2|late failure
current_error|dead|2|late failure
guarded_error|firing|2|deferred
guarded_error|dead|2|deferred
```

All 28 existing Keiro.Timer examples and the separate ordinary throwing callback example passed
in the Nix shell on this revision. None exercises the late error after a foreground claim.

The SQL trial demonstrates the storage defect. The worker test below must also demonstrate that a real callback
can reach this sequence.


## Decision Log

On 2026-12-18 we chose to enforce the existing ownership rule in the error update itself. The token
already identifies every guarded firing row. Checking it in a separate read would allow ownership to
change before the write. Expiry alone cannot authorize an ordinary write because recovery still
needs the original reason. This fix leaves the separate problem of distinguishing two successive
ordinary, unleased attempts outside scope.


## Outcomes & Retrospective


## Context and Orientation

A timer is a row in `keiro.keiro_timers`. The ordinary worker claims due `Scheduled` rows, changes
them to `Firing` and increments attempts. A consumer can park work as `Dead`, storing the reason in
`last_error`. After checking the payload, authorization and session availability, the consumer can
call `Keiro.Timer.claimDeadTimer` with the ID, owner (process manager name), literal reason, total
attempt ceiling and lease duration. A lease grants temporary authority to a holder of an opaque
token. A successful claim goes directly to `Firing`, increments attempts and keeps the reason.
Parking or recovering an expired claim returns it to `Dead` with that reason.

[ADR-39](../adr/0039-foreground-timer-resume-uses-expiring-token-ownership.md) requires writes using
only a timer ID to leave guarded claims alone, even after expiry. The constraint in
`keiro-migrations/migrations/0032.sql` pairs the token with a deadline and permits them only on
firing rows.
[ADR-28](../adr/0028-operator-commands-wrap-supported-library-apis-and-respect-schema-ownership.md)
keeps the mutation in Keiro and application policy with the consumer.

[ADR-70](../adr/0070-stored-data-in-a-retired-format-is-counted-parked-and-reported.md) and
[ExecPlan 361](361-make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade.md)
explain why a thrown callback records a diagnostic and the drain continues. In
`keiro/src/Keiro/Timer.hs`, `claimAndFireOne` runs that callback after the ordinary claim commits.
Its exception handler calls `recordTimerFireError` by ID. Another connection can park that timer and
claim it in the foreground before the handler runs. Both kinds of claim use `Firing`, so the current
update can overwrite the foreground reason and `updated_at` without changing the token. The next
recovery faithfully retains the wrong reason.


## Plan of Work

### Milestone 1. Protect the stored reason from an ID-only error report

In `keiro/test/Main.hs`, import `Keiro.Timer.Schema` qualified as `TimerSchema`. Add an example
named `rejects late fire errors on guarded claims` in the existing `Keiro.Timer` group. Use the
fresh store, `counterTimerRequest`, `scheduleTimerTx` and `claimDueTimer dueTimerTime`. On the
ordinary firing row, require `TimerSchema.recordTimerFireError tid "ordinary failure"` to return
`Right True` through `Store.runStoreIO` and inspect that exact error. Call `deadLetterTimer tid
"deferred"`, then `claimDeadTimer` with the original owner, reason `deferred`, ceiling 3 and a
60-second lease. Require a real handle and attempt count 2.

Before and after reporting `"late failure"`, read all persisted columns with `Store.runTransaction
(Tx.statement () timerReadSnapshotStmt)`. Require successful reads, identical snapshots and `Right
False` for the error write. Run `expireTimerResumesTx` in a test transaction and repeat with a new
baseline before recovery. Require recovery to return 1 and inspection to show `Dead`, reason
`deferred` and two attempts. The first focused command below should initially fail because the
update returns true.

In `keiro/src/Keiro/Timer/Schema.hs`, change only the eligibility condition of
`recordTimerFireErrorStmt`, following `markTimerFiredStmt`. Keep the existing parameter encoding,
timestamp update and affected-row result. Use this predicate.

```sql
WHERE timer_id = $1
  AND status = 'firing'
  AND resume_claim_token IS NULL
```

Run the first two focused commands. Both the new refusal test and the ordinary callback test must
pass. Leave claim acquisition, token validation and recovery unchanged.


### Milestone 2. Exercise a late callback through the worker and prove retry remains possible

In the `Keiro.Timer foreground consumer` group of `keiro/test/Main.hs`, add `preserves a guarded
resume when the old worker throws`. Use its two stores connected to the same fresh database.
Schedule `counterTimerRequest` and run `runTimerWorker Nothing dueTimerTime` through the first
store. Inside the callback, use `liftIO` and the second store to dead-letter the same ID with
`deferred`, then claim it with the original owner, ceiling 3 and a 60-second lease. Capture the
successful handle and full row snapshot in an `IORef` (a mutable test variable initialized to
`Nothing`) before raising `ioError (userError "late failure")`. This forces the order without
sleeps. Check the captured results outside the callback because the worker catches synchronous
exceptions, including failed assertions. Fail if the handoff never completed.

Require the worker to return its original claimed row at attempt 1 and the persisted snapshot to
match the foreground claim at attempt 2. Park with the captured handle, verify the original reason
and verify `claimDueTimer` sees nothing. With one attempt left, try the wrong owner only and then
the wrong reason only. Each must yield `Right (Right Nothing)` without changing the snapshot taken
after parking. Pattern match the two successful result layers and check `isNothing` on the inner
value. The opaque handle has no equality or display instance. These checks isolate the two guards
because the existing refusal example already reaches its ceiling before testing the mismatches. A
matching request must now claim the same timer at attempt 3 with the original payload, correlation
and due time. The old handle must fail completion and the new one must succeed. Run all focused
checks and the package suite below.

Clarify the documentation of `recordTimerFireError` in `keiro/src/Keiro/Timer/Schema.hs` and
`runTimerWorkerWith` in `keiro/src/Keiro/Timer.hs`. Only ordinary firing rows receive the diagnostic
and timestamp. The failed callback still counts toward `keiro.timer.fire.errors`, retains existing
tracing and allows the drain to continue. Add a short fix entry under Unreleased in
`keiro/CHANGELOG.md`. At completion review ADR-39 and ADR-70 together. This restores the existing
rule. If the durable decision changes, follow `agents/skills/exec-plan/ADR.md` and validate any
amended record.


## Concrete Steps

Run these commands from the repository root. The first selects the new storage test. Run it before
and after the SQL change. The second selects the existing ordinary failure example in
`keiro/test/RetiredStoredDataSpec.hs`.

```bash
nix develop -c cabal test keiro-test --test-show-details=direct --test-options='--match "rejects late fire errors on guarded claims"'
nix develop -c cabal test keiro-test --test-show-details=direct --test-options='--match "records a throwing fire action"'
```

Each should report one example and zero failures after the fix. For the second milestone, run the
following from the same directory.

```bash
nix develop -c cabal test keiro-test --test-show-details=direct --test-options='--match "preserves a guarded resume when the old worker throws"'
nix develop -c cabal test keiro-test --test-show-details=direct --test-options='--match "Keiro.Timer"'
nix develop -c cabal test keiro-test --test-show-details=direct
nix develop -c git diff --check
```

Expect one example for the first command, both new examples among the timer tests for the second,
zero failures for each suite and no whitespace errors. A filter selecting zero tests gives no
evidence. If ADRs change, also run `nix develop -c just adr-validate` and require success.


## Validation and Acceptance

The two test paths must agree. A delayed error changes no column on either a live or an expired
guarded row. Recovery and explicit parking both preserve the exact reason. Only a matching request
within the ceiling can resume the same work, and the due poller cannot take it. Confirm the existing
race still has one winner and stale tokens still fail. The ordinary callback test must still record
`billing is down` on the first row and fire the second. Record the failing observation before the
fix and passing counts after it in this plan.


## Idempotence and Recovery

The tests use disposable PostgreSQL databases. Run them repeatedly without changing a shared
database or an applied migration. The expiry helper changes every guarded row in its fixture, so
keep it inside the isolated test. No data repair is needed for validation. For deployment, drain
affected background writers before relying on the fix and upgrade all writers. If rolling back to a
vulnerable build, suspend foreground resumes and drain or recover outstanding claims first. Never
infer or overwrite a previously lost reason from an error string. A consumer needs independent
evidence and fresh authorization before retrying such work.


## Interfaces and Dependencies

`Keiro.Timer.Schema.recordTimerFireError` remains a store operation taking a timer ID and text and
returning a Boolean. The schema module is exposed by `keiro/keiro.cabal`. Use it directly for the
storage test. Keep the exports of `Keiro.Timer`, the worker callback, the opaque claim handle and
the database schema unchanged. No new dependency, package bound, migration, downstream change or
publication is required for this fix. The lease protects database writes. Consumers remain
responsible for authorization, stopping work on ownership loss and deduplicating external effects.
