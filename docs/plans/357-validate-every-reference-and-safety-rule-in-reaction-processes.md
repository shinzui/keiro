---
id: 357
slug: validate-every-reference-and-safety-rule-in-reaction-processes
title: "Validate every reference and safety rule in reaction processes"
kind: exec-plan
created_at: 2026-12-10T00:27:36Z
intention: "intention_01m9enj4v5e5z8ek8vm51j02wy"
master_plan: "docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-10T00:27:36Z
---

# Validate every reference and safety rule in reaction processes

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Purpose / Big Picture

A reaction process is the Keiro DSL declaration that says "when this event arrives, advance
a saga, send commands to a target aggregate, and schedule or cancel timers". Since 0.28 it
is the only process form the language has. Today `keiro-dsl check` accepts a reaction
process that names an aggregate that does not exist, correlates on a field its input does
not have, uses a stream category the runtime will reject, or sets a timer attempt ceiling
of zero, and `keiro-dsl scaffold` then writes Haskell that fails in GHC, fails at runtime,
or silently does something other than what the source says.

After this plan, every clause of a reaction process is checked. An author who runs
`keiro-dsl check` on a process with any single wrong reference or unsafe value gets a
non-zero exit and one diagnostic naming the clause and a stable code such as
`ProcessUnresolvedRef` or `SagaCategoryIllegal`, and `scaffold` writes nothing. A source
that is valid today stays valid and generates the same bytes. To see it working, print the
starter with `keiro-dsl new process`, change `target Incident` to `target Nope`, and run
`check`: before this plan it prints `OK`; after, it prints
`error[ProcessUnresolvedRef]: target 'Nope' does not resolve to a declared aggregate` and
exits 1. A test that corrupts the starter one clause at a time keeps it that way: a clause
added later without a validation rule fails that test.


## Progress

- [ ] M1. The defect is filed as a bug report with a reproduction transcript, and
  `nix develop -c just bug-reports-validate` passes.
- [ ] M2. Every name a reaction process refers to (saga, target, category, correlation
  field and derivation, projections, dispatch and fire targets, commands and keys) is
  resolved by `check`; the reference fixtures fail with their codes and every existing
  valid source still passes.
- [ ] M3. Every binding list (advance, dispatch, schedule, timer fire) and timer payload is
  checked for unknown, out-of-scope, runtime-owned, duplicate and missing fields.
- [ ] M4. Every bounded value and outcome arm (timer ceiling, dead-letter text, identity
  expressions, fire offset, dispatch and fire outcomes, `decode unknown-status`) is
  checked, and the two confirmed-inversion warnings are emitted again.
- [ ] M5. The starter mutation test with its clause-coverage guard passes, the user
  documentation and changelogs describe the rules, the bug report is marked fixed, and
  `nix develop -c just verify` passes with generated output unchanged.


## Surprises & Discoveries

These were found while drafting, by reading the code at commit `43edc0f6` and running the
`keiro-dsl` 0.28.0.0 binary built from it. They differ from, or add to, finding F1 of the
review record `docs/reviews/keiro-0-22-to-0-28-candidate-review.md`.

- The review says no test references the fourteen orphaned codes. `ProcessBenignInversion`
  is referenced: `keiro-dsl/test/Main.hs` asserts a router does not produce it and a
  comment in the skeleton test explains that process services cannot use
  `--deny-warnings` because of it; `docs/user/keiro-dsl-validation-and-evolution.md` lists
  it as a live warning; and the test "accepts the hospital-surge spec (no errors;
  benign-inversion warnings only)" names warnings that are no longer produced. No test
  asserts the code is emitted, so the finding stands.
- The review lists "a binding to an unknown input field" as accepted. It is accepted only
  when the binding's own name is not a field of the target command. `advance NoteIncident
  { incidentId=input.nope }` is already refused with `ProcessStateAccessUnsupported`;
  `{ incidentId nope=input.bogus }` is accepted.
- The review lists a zero timer offset as a defect. `fireAt input.observedAt + 0m` means
  "fire at the injected time" and the shared window rule (`windowSecondsBounded` in
  `keiro-dsl/src/Keiro/Dsl/Validate.hs`) accepts zero for every other node kind. The
  overflow is real: `+ 9000000000000000h` passes `check` and generates
  `addUTCTime -4493488147419103232`.
- A comment in `validateRouter` says "The process twin of this rule is in
  'validateProcess'" about `on-appended`. There is no such twin: `on-appended Retry` on a
  process dispatch passes `check`.
- The generator, `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`, ignores more of the source than the
  review lists, so more single edits are accepted and generate wrong code. A dispatch to an
  aggregate other than the process `target` is rendered against the target
  (`dispatch IncidentSaga@… NoteIncident` generates `Target.NoteIncident`). A dispatch key
  of `correlationId` is rendered as an unbound Haskell identifier. A timer fire key other
  than `correlationId` is rendered as a string literal
  (`Stream.entityStream … "input.incidentId"`). A quoted literal in a fire binding
  generates `decoded."lit"`. An empty binding list generates `NoteIncidentData {  }`. The
  field after `<>` in a timer `id` or `fired-event-id` is never read; the correlation id is
  always used. The `not-mine` arm is never read; the generated code always retries.
- `projections [ … ]` generates nothing in a reaction process: the generator always writes
  `targetProjections = const []` (one fixture, `keiro-dsl/test/fixtures/surge-service.keiro`,
  lists a projection). This plan resolves the names and does not change the generated
  line; see the Decision Log.
- Two rules of the deleted 0.27 validator do not match the generator at HEAD and are not
  restored as written: "timer fire target must be the saga or the target aggregate" (the
  generator imports any declared aggregate) and "a dispatch key may be `correlationId`"
  (the generator cannot render it).


## Decision Log

- Decision: Put the new rules in one accumulating function in
  `keiro-dsl/src/Keiro/Dsl/Validate.hs` that runs before `checkProcessReaction`, and run
  the typed checker only when that function reports no error.
  Rationale: the rules need names, not types, so they can run when the type graph failed;
  an accumulating list reports every wrong clause at once, where `checkProcessReaction`
  stops at the first; and running the typed checker second means it never has to explain
  an unresolved name with a type-mismatch code. No new module is added, so the cabal
  `exposed-modules` list, which another plan owns, is untouched.
  Date: 2026-12-10

- Decision: Emit every new refusal with `mkErr` (always an error), not with
  `mkSurfaceRefusal` or a guard on `enforcesSpecSurfaceClosures`.
  Rationale: those helpers downgrade a refusal to a warning for predecessor languages.
  Language 6 is the only language, and
  `docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`
  removes that gating; new code should not add to what it must remove.
  Date: 2026-12-10

- Decision: Change the code reported for three sources that are already refused: an
  undeclared aggregate or command in an advance, dispatch or fire moves from
  `ProcessBindingTypeMismatch` to `ProcessUnresolvedRef`; a `fireAt` field that is missing
  or not `:Time` moves from `ProcessStateAccessUnsupported` or
  `ProcessReactionGuardNotBoolean` to `ProcessFireAtNotInjected`; a binding value outside
  the input scope moves from `ProcessStateAccessUnsupported` to `ProcessBindingUnscoped`.
  Rationale: the present codes describe a different defect (the second prints "reaction
  guard must have Boolean type" for a schedule), and the constructors that name these
  defects exist and have no emitter. The codes are part of the JSON check report, so the
  change is listed under Breaking Changes. The owner may overturn this and keep the old
  codes; the rules themselves do not depend on it.
  Date: 2026-12-10

- Decision: Emit `ProcessBenignInversion`, `PolicyDeadLetterUnused` and
  `AmbiguousFollowsRejectedPolicy` for reaction processes as warnings, as 0.27 did for the
  deleted process form.
  Rationale: the user documentation and two tests already describe them as live. They do
  not refuse any source, but a process that passes `check --deny-warnings` today will not
  afterwards; the documented practice for process services is a selective `--deny` list.
  The owner may overturn this, in which case `ProcessBenignInversion` is reported in
  Outcomes as a constructor left without an emitter.
  Date: 2026-12-10

- Decision: Keep a zero `fireAt` offset legal and refuse only offsets that overflow.
  Rationale: zero is a meaningful deadline and the shared window rule accepts it
  everywhere else; see Surprises & Discoveries. Owner may overturn.
  Date: 2026-12-10

- Decision: Resolve `projections` names and leave `targetProjections = const []` as
  generated.
  Rationale: the parent plan states this plan adds refusals only and leaves generated
  bytes unchanged. Whether a resolved projection should be wired into the generated
  manager, or the clause refused when non-empty, is a language decision for the owner and
  is reported in Outcomes.
  Date: 2026-12-10

- Decision: Add three constructors where no existing one fits: `ProcessBindingDuplicate`,
  `ProcessCommandBindingIncomplete` and `ProcessTimerPayloadDuplicateField`. An unknown
  `via` derivation reuses `ProcessUnresolvedRef`, and an empty identity prefix reuses
  `RuntimeIdentityInvalid`.
  Rationale: the parent plan asks for existing names where one fits; these three defects
  (a field bound twice, a command field left unbound, a payload field declared twice) had
  no rule in any release.
  Date: 2026-12-10

- Decision: If the baseline in M2 shows that a rule below refuses a source that is valid
  and compiles today, narrow the rule and record it here; do not edit the fixture.
  Rationale: the plan's contract is refusals for wrong sources only.
  Date: 2026-12-10


## Outcomes & Retrospective

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original purpose. Before marking the plan complete,
distill durable project context from the Decision Log, Surprises & Discoveries, and
this section into docs/adr/. Keep task-local execution details here.

(To be filled during and after implementation.)


## Context and Orientation

Keiro is a Haskell event-sourcing framework. `keiro-dsl` is its specification toolchain: a
`.keiro` source file declares aggregates, processes, routers and other nodes; `keiro-dsl
check FILE` validates it and prints diagnostics; `keiro-dsl scaffold FILE --out DIR` writes
generated Haskell modules; `keiro-dsl new KIND` prints a minimal valid source for one node
kind, called the starter. "Language 6" is the only source language version the toolchain
executes (`language keiro-dsl 6` on the first line).

Terms used below. An aggregate is a state machine with commands, events and transitions. A
process (also "process manager") reacts to incoming events. A saga is the aggregate that
holds the process's own state, one stream per correlation id; the correlation id is a text
value derived from one field of the input event. The target is the aggregate the process
sends commands to. A dispatch is one command sent to the target. A timer is a durable
row that fires at a time and then runs a fire dispatch, a command sent when it fires. A
binding is one `field` or `field=value` entry inside `{ }` that supplies a command or
payload field. A diagnostic code is the constructor name printed in brackets, for example
`error[ProcessUnresolvedRef]`; codes appear in the JSON check report
(`check --report-out`) and in `--deny` lists, so they are a public contract.

The starter, printed by `keiro-dsl new process` from `processSkeleton` in
`keiro-dsl/src/Keiro/Dsl/Skeleton.hs`, shows every clause of the form:

```keiro
process IncidentProcess
  name "incident-process"
  reactions version 1
  input IncidentInput { incidentId:IncidentId observedAt:Time }
  correlate input.incidentId via idText
  saga IncidentSaga category "incidentSaga"
  target Incident
  projections [ ]

  on IncidentInput
    advance NoteIncident { incidentId }
    dispatch Incident@input.incidentId AcknowledgeIncident { incidentId }
      on-appended AckOk ; on-duplicate AckOk ; on-failed Retry
    schedule followUp fireAt input.observedAt + 5m { incidentId }

  dispatch-id strategy=uuidv5 from=(name, correlationId, sourceEventId, targetStreamName, occurrence)
  rejected => halt
  poison => halt

  timers max-attempts 5 dead-letter "incident follow-up exceeded ceiling"

  timer followUp
    id uuidv5 "incident-follow-up-timer:" <> correlationId
    payload { kind="incident-follow-up" incidentId:IncidentId }
    fire dispatch IncidentSaga@correlationId MarkTimerFired { incidentId timerId=timer.id }
      fired-event-id uuidv5 "incident-follow-up-fired:" <> correlationId
      on-ok Fired ; on-reject Fired ; on-ambiguous Retry ; on-error Retry ; not-mine Retry
    decode unknown-status => Cancelled
```

The code involved. The parser for this form is `pReactionProcessBody` and its helpers in
`keiro-dsl/src/Keiro/Dsl/Parser/Coordination.hs`; it produces `ProcessNode`, `ReactionBody`,
`ReactionNode`, `AdvanceReaction`, `DispatchNode`, `ScheduleNode`, `TimerPolicy`,
`ReactionTimerNode`, `FireNode`, `IdExpr` and `FieldBinding` values declared in
`keiro-dsl/src/Keiro/Dsl/Grammar.hs`. The parser already fixes some clauses, so they need
no rule: the `dispatch-id` line accepts only the exact text shown, `rejected` and `poison`
accept only `halt`, `deadLetter` and `skip`, outcome arms accept only their keywords, and
`max-attempts` must be a non-negative decimal that fits an `Int`.

Validation is `validateProcess` in `keiro-dsl/src/Keiro/Dsl/Validate.hs`. It calls only
`checkProcessReaction` in `keiro-dsl/src/Keiro/Dsl/ProcessReaction.hs` and maps that
module's `ProcessReactionDiagnosticCode` to the public `DiagnosticCode` through
`processReactionDiagnosticCode`. `checkProcessReaction` checks inputs against `on` blocks,
guard types, `otherwise` placement, timer names, schedule payload completeness and the
types of bindings whose name matches a command field. It returns at the first failure, and
`validateProcess` skips it entirely when the service's type graph failed to build. Its
`checkBindings`, `checkTimerFireBindings` and `checkPayloadBinding` each return `pure ()`
for a binding whose name is not a known field. The process `name` is already checked
elsewhere (`RuntimeIdentityInvalid`, from the `stableIdentityOrigins` rule).

The rules that used to cover references were in `validateLegacyProcess`, deleted with the
predecessor process form. Read them with
`git show keiro-dsl-0.27.0.0:keiro-dsl/src/Keiro/Dsl/Validate.hs` and search for
`validateLegacyProcess`. Several helpers it used are still present in `Validate.hs` and are
reused here: `sagaCategoryError` (why a stream category is illegal), `runtimeTimerStatuses`
(the five stored timer statuses), `windowRangeRule` (a duration fits the runtime range) and
`policyConsistency` (a node's `rejected` policy agrees with its dispatches' `on-failed`
arms; `validateRouter` uses it today). Fourteen `DiagnosticCode` constructors that named the
deleted rules are declared and never emitted: `SagaCategoryIllegal`, `ProcessUnresolvedRef`,
`ProcessFieldBindingUnresolved`, `ProcessKeyFieldUnknown`, `ProcessDispatchKeyUnresolved`,
`ProcessBindingUnscoped`, `ProcessDispatchIdSupplied`, `ProcessFireAtNotInjected`,
`ProcessTimerCeilingInvalid`, `ProcessBenignInversion`, `TimerNotMineUnsupported`,
`TimerDecodeStatusUnknown`, `TimerDeadLetterTextInvalid`, `TimerIdFieldNotCorrelation`.

The generator is the process section of `keiro-dsl/src/Keiro/Dsl/Scaffold.hs` (search for
`renderTimerFire`, `renderFollowUp`, `renderFireKey`, `renderDispatchKey`,
`renderReactionBinding`, `renderFireBinding`). Each rule below exists because of what that
code does with the clause; Surprises & Discoveries lists the cases.

Tests are in `keiro-dsl/test/Main.hs` (one hspec file). The case "rejects every
process-reaction validation fixture with its stable diagnostic code" reads
`keiro-dsl/test/fixtures/process-reactions-<suffix>.keiro` and compares `errorCodesOf`
with one expected code; this plan extends that list. Two neighbouring cases pin codes this
plan changes: `hospital-surge-clock.keiro` (`ProcessStateAccessUnsupported`) and
`hospital-surge-badref.keiro` (`ProcessBindingTypeMismatch`).

Relevant ADRs. `docs/adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md`
decides that predecessor code is deleted and that every old assertion about a function that
remains supported has a passing Language 6 replacement, with meaningful error paths
preserved; F1 is a departure from that sentence and this plan restores it.
`docs/adr/0041-process-manager-reactions-use-accepted-witnesses-and-target-keyed-recovery.md`
defines the runtime the generated process drives, including that a successful append is
always acknowledged, which is why `on-appended` has one legal value.
`docs/adr/0024-deterministic-ids-hash-utf-8-seed-bytes-and-are-frozen-replay-identity.md`
freezes how timer and fired-event ids are derived from a prefix and the correlation id;
this plan refuses spellings the derivation does not implement and changes no derivation.
`docs/adr/0064-declared-input-sources-are-checked-documentation-with-no-runtime-or-identity-effect.md`
is the precedent for a clause that is checked although it generates nothing. No
cross-repository ADR applies.

This plan is EP-1 of the MasterPlan
`docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md`.
It has no dependency. It owns the process and timer diagnostic codes;
`docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`
later deletes whichever constructors still have no emitter, so Outcomes must list them.
`docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md`
edits other functions of the same package and may add its own code; neither plan renames
the other's.


## Plan of Work

### The rule set

The table is the specification. "Input scope" means: an omitted value whose binding name
is a field of the reacting input, a bare value that is such a field, `input.<field>` for
such a field, or a quoted literal. "Timer scope" means: an omitted value whose binding name
is a field of the timer's payload, a bare value that is such a field, `timer.id`,
`timerId`, or `correlationId`; these are exactly the forms `renderFireBinding` renders
correctly. A row marked "existing" is enforced today and only gains a place in the
mutation test; "recode" means the source is refused today under a different code. Each
fixture is `keiro-dsl/test/fixtures/process-reactions-<suffix>.keiro`: the starter with
the one edit described, saved as a file.

| Clause | What must hold | Code | Fixture suffix |
|---|---|---|---|
| `name` | Legal stable identity | `RuntimeIdentityInvalid` (existing) | none; mutation only |
| `input` | Unique names; one `on` each | `ProcessInputDuplicateDeclaration`, `ProcessReactionInputUnhandled` (existing) | existing |
| `correlate input.F` | `F` is a field of every declared input | `ProcessKeyFieldUnknown` | `correlate-field-unknown` |
| `correlate … via V` | `V` is `idText` or `raw` | `ProcessUnresolvedRef` | `correlate-via-unknown` |
| `saga A` | `A` is a declared aggregate | `ProcessUnresolvedRef` | `saga-undeclared` |
| `saga … category C` | `sagaCategoryError C` is `Nothing` | `SagaCategoryIllegal` | `saga-category-illegal` |
| `target T` | `T` is a declared aggregate | `ProcessUnresolvedRef` | `target-undeclared` |
| `projections [ P ]` | Each `P` is the projection table of a declared aggregate | `ProcessUnresolvedRef` | `projection-undeclared` |
| `advance Cmd` | `Cmd` is a command of the saga | `ProcessUnresolvedRef` (recode) | `advance-command-undeclared` |
| `advance` bindings | Each name is a field of `Cmd` | `ProcessFieldBindingUnresolved` | `advance-binding-unresolved` |
| | Each value is in input scope | `ProcessBindingUnscoped` (recode) | `advance-binding-unscoped` |
| | No name is `commandId` or `id` | `ProcessDispatchIdSupplied` | `advance-id-supplied` |
| | No name appears twice | `ProcessBindingDuplicate` (new) | `binding-duplicate` |
| | Every field of `Cmd` is bound | `ProcessCommandBindingIncomplete` (new) | `advance-binding-incomplete` |
| `dispatch A@K Cmd` | `A` is the process `target` | `ProcessUnresolvedRef` | `dispatch-not-target` |
| | `K` is `input.<field of the reacting input>` | `ProcessDispatchKeyUnresolved` | `dispatch-key-unresolved` |
| | `Cmd` is a command of the target | `ProcessUnresolvedRef` (recode) | `dispatch-command-undeclared` |
| `dispatch` bindings | The five binding rules of `advance` | same five codes | `dispatch-binding-unresolved`, `dispatch-id-supplied`; the others by mutation |
| `on-appended` | Is `AckOk` | `DispatchOnAppendedUnsupported` | `dispatch-on-appended` |
| `on-duplicate AckOk` | Allowed; confirmed inversion | `ProcessBenignInversion` (warning) | none; asserted on the starter |
| `on-failed` with `rejected` | `policyConsistency` holds | `PolicyContradiction`; warnings `PolicyDeadLetterUnused`, `AmbiguousFollowsRejectedPolicy` | `policy-contradiction` |
| `schedule T` / `cancel T` | `T` is a declared timer | `ProcessScheduleUnknownTimer`, `ProcessCancelUnknownTimer` (existing) | existing |
| `fireAt input.F` | `F` is a `:Time` field of the reacting input | `ProcessFireAtNotInjected` (recode) | `fire-at-not-time` |
| `fireAt … + W` | `windowRangeRule` accepts `W` | `WindowOutOfRange` | `fire-at-window-overflow` |
| `schedule` bindings | Each name is a typed payload field of the timer | `ProcessFieldBindingUnresolved` | `schedule-binding-unresolved` |
| | Each value is in input scope; none twice; all typed fields bound | `ProcessBindingUnscoped`, `ProcessBindingDuplicate`, `ProcessSchedulePayloadIncomplete` (existing) | by mutation; existing |
| `dispatch-id`, `rejected`, `poison` | Fixed by the parser | parse error (existing) | none; mutation asserts a parse failure |
| `timers max-attempts N` | `N` is at least 1 | `ProcessTimerCeilingInvalid` | `timer-ceiling-zero` |
| `timers … dead-letter S` | `S` is not blank | `TimerDeadLetterTextInvalid` | `timer-dead-letter-blank` |
| `timer` `id` and `fired-event-id` | The field after `<>` is `correlationId` | `TimerIdFieldNotCorrelation` | `timer-id-field`, `timer-fired-id-field` |
| | The prefix is not empty; prefixes unique in the process | `RuntimeIdentityInvalid`; `ProcessTimerPrefixCollision` (existing) | `timer-id-prefix-empty` |
| `payload` | No field name twice; typed field types resolve | `ProcessTimerPayloadDuplicateField` (new); `ProcessBindingTypeMismatch` (existing) | `timer-payload-duplicate` |
| `fire dispatch A@K Cmd` | `A` is a declared aggregate; `Cmd` is one of its commands | `ProcessUnresolvedRef` (recode) | `fire-target-undeclared`, `fire-command-undeclared` |
| | `K` is `correlationId` | `ProcessDispatchKeyUnresolved` | `fire-key-unresolved` |
| `fire` bindings | Name is a field of `Cmd`; value in timer scope; no `commandId` or `id`; none twice; all bound | `ProcessFieldBindingUnresolved`, `ProcessBindingUnscoped`, `ProcessDispatchIdSupplied`, `ProcessBindingDuplicate`, `ProcessCommandBindingIncomplete` | `fire-binding-unresolved`, `fire-binding-unscoped`, `fire-id-supplied` |
| `on-reject Fired` | Allowed; confirmed inversion | `ProcessBenignInversion` (warning) | none; asserted on the starter |
| `on-ambiguous` | Is `Retry` | `AmbiguousMarkedBenign` (existing) | existing coverage; mutation |
| `not-mine` | Is `Retry` | `TimerNotMineUnsupported` | `timer-not-mine-fired` |
| `on-ok`, `on-error` | Either keyword; the generator honours both | none | none |
| `decode unknown-status => S` | `S` is in `runtimeTimerStatuses` | `TimerDecodeStatusUnknown` | `timer-decode-status-unknown` |

Two clauses have no rule on purpose: the text after `on-failed DeadLetter` (documentation
shared with routers, covered in meaning by `policyConsistency`) and the content of a
non-empty identity prefix. An upper bound on `max-attempts` is added only if the timer
table's attempt column is narrower than `Int`; read `keiro/src/Keiro/Timer/Schema.hs` and
record what you find.

### Milestone 1: file the bug report

Nothing in the code changes. At the end there is a report in `docs/bug-reports/` that a
reader can reproduce. Allocate the handle with
`okf id next docs/bug-reports BUG --profile mori/bug-reports-profile.dhall` (expected
`BUG-20`). Copy the front matter shape of
`docs/bug-reports/19-transducer-binds-the-command-payload-unused-for-a-register-only-transition.md`:
`type: Bug Report`, `title`, `description`, `generated`, `bugId`, `status: reported`,
`severity`, `origin: mori://shinzui/keiro`, `affects: mori://shinzui/keiro/packages/keiro-dsl`,
`affectedVersion: "0.27.0.0"` (the reaction form had the same checker there; confirm with
`git show keiro-dsl-0.27.0.0:keiro-dsl/src/Keiro/Dsl/ProcessReaction.hs`), `environment`, `observed`, `expected`, `reproduction`, `workaround`, `reviews`. Name
the file `docs/bug-reports/<n>-check-accepts-reaction-processes-with-unresolved-references.md`.
Save the transcript of the starter, the edits and the `check` and `scaffold` output as
`docs/bug-reports/evidence/BUG-<n>-master-reaction-process-unvalidated.txt`. Add the report
to `docs/bug-reports/index.md` and an "Addition" line under today's date in
`docs/bug-reports/log.md`. Acceptance: `nix develop -c just bug-reports-validate` exits 0.

### Milestone 2: references resolve

Add `reactionProcessSurfaceRules :: Spec -> ProcessNode -> ReactionBody -> [Diagnostic]` to
`keiro-dsl/src/Keiro/Dsl/Validate.hs` beside `validateProcess`, written as a `concat` of
named rule lists in the style of `validateRouter`. Change `validateProcess` so it computes
that list first, returns it alone when it contains any `Error`, and otherwise appends the
result of the existing `checkProcessReaction` call. Resolve aggregates against the same
`spec` value `checkProcessReaction` receives, so a process in a workspace member that
targets an aggregate of another member behaves as it does today.

Before adding rules, take the baseline: build the tool and run `check` over every `.keiro`
file that contains `reactions version` (about forty under `keiro-dsl/test/fixtures`, plus
any under `jitsurei` and `blueprints`), saving path, exit code and codes. After the
milestone, the only differences allowed are the new fixtures, the two recoded `hospital-surge`
fixtures, and added warnings. Any other newly refused file means a rule is too strict for
what the generator supports: narrow it and record the case in the Decision Log.

This milestone implements the rows for `correlate`, `saga`, `target`, `projections`, the
command and target rows of `advance`, `dispatch` and `fire dispatch`, and both key rows. It
adds their fixtures, extends the fixture list in the test "rejects every process-reaction
validation fixture with its stable diagnostic code", and changes the expectation for
`hospital-surge-badref.keiro` to `[ProcessUnresolvedRef]`. Add one multi-input case to the
test file inline: two inputs where only one declares the correlation field yields
`ProcessKeyFieldUnknown`. Acceptance: `nix develop -c cabal test keiro-dsl:tests
--test-show-details=direct` passes, and the baseline comparison shows no unexpected change.

### Milestone 3: bindings

Implement the binding rows for `advance`, `dispatch`, `schedule` and `fire`, and the
payload duplicate rule, as one helper applied four times with the command (or payload)
field names and the scope as arguments. Order within one binding list so one defect gives
one diagnostic: a runtime-owned name is reported as `ProcessDispatchIdSupplied` and not
also as an unresolved field. Add `ProcessBindingDuplicate`,
`ProcessCommandBindingIncomplete` and `ProcessTimerPayloadDuplicateField` to
`DiagnosticCode` at the end of the process group. The `pure ()` branches in
`keiro-dsl/src/Keiro/Dsl/ProcessReaction.hs` stay: they become unreachable for a source that
passed the surface rules, and a comment there should say so. Add the fixtures and list
entries. If the baseline shows a valid source that leaves a command field unbound and
still compiles (for example an optional field), restrict
`ProcessCommandBindingIncomplete` to fields the generated record requires and record it.
Acceptance: the test command above passes and the baseline holds.

### Milestone 4: bounds and outcomes

Implement the remaining rows: `fireAt` field and window, the timer policy, identity
expressions, `on-appended`, `not-mine`, `decode unknown-status`, and the `policyConsistency`
call with the process `rejected` policy and every dispatch found in any arm, including
those under `accepted`. Emit the two `ProcessBenignInversion` warnings. Remove the
now-misleading comment in `validateRouter` or make it true by pointing at the new rule.
Change the expectation for `hospital-surge-clock.keiro` to `[ProcessFireAtNotInjected]`.
Add a test that the starter produces exactly the warnings `ProcessBenignInversion` (twice)
and no error, and update any stored check report whose warning list changes, naming each
in the commit message. Acceptance: the test command passes; the baseline differs only by
warnings.

### Milestone 5: the mutation test, documentation and closure

Add to `keiro-dsl/test/Main.hs` a `describe "reaction process starter mutations"` block. It
takes the source from `skeletonFor "process"`, and holds a table of mutations: a label, a
search text, a replacement, and an expectation that is either one error code or "does not
parse". For every row it asserts that the search text occurs exactly once in the starter
(so a change to the starter cannot silently disable a row), applies the replacement,
parses and validates in memory with the helpers the file already has
(`parseInlineCurrentSpec`, `validateSpec`), and asserts the error codes equal the single
expected code. One row per rule in the table above, including the rows marked existing.
The block ends with the coverage guard: for every non-blank line of the starter's
`process` block after its header line, at least one mutation's search text lies on that
line; a line with no mutation fails the test with the line's text. Lines the parser fixes
(`reactions version`, `dispatch-id`, `rejected`, `poison`) are covered by rows that expect
a parse failure. That is what catches a future clause
without validation: adding the clause to the starter fails the guard until someone
writes a mutation, and the mutation fails until a rule exists. Confirm the guard works by
deleting one row locally and watching it fail.

Update `docs/user/keiro-dsl-processes-and-routers.md` with a section listing what `check`
resolves in a reaction process and the codes, correcting the sentence that says constant
payload fields are supplied by every schedule (only typed fields are) and stating the
legal dispatch and fire keys. Update the warning paragraph in
`docs/user/keiro-dsl-validation-and-evolution.md` only if the warning decision was
overturned. Add entries to `CHANGELOG.md` and `keiro-dsl/CHANGELOG.md` under Unreleased:
Breaking Changes (sources now refused, the three recodes, the warnings that affect
`--deny-warnings`), Bug Fixes (the bug handle and one sentence), New Features (the three
new codes). Set the bug report to `status: fixed`, `fixedVersion: "unreleased"`, with a
`resolution` naming this plan, and add an "Update" line to `docs/bug-reports/log.md`. In
Outcomes, list every one of the fourteen constructors with its emitter, or state that it
has none. Acceptance is the full gate in Validation and Acceptance.


## Concrete Steps

All commands run from the repository root,
`/Users/shinzui/Keikaku/bokuno/keiro` on the drafting machine, inside the Nix development
shell. Do not enter the shell from a package directory; it would create a stray database
directory there.

Reproduce the defect before changing anything (also the evidence for M1). Use a scratch
directory outside the repository:

```bash
nix develop -c cabal build keiro-dsl:exe:keiro-dsl
DSL="$(nix develop -c cabal list-bin keiro-dsl)"
WORK="$(mktemp -d)"
"$DSL" new process > "$WORK/starter.keiro"
sed 's/^  target Incident$/  target Nope/; s/category "incidentSaga"/category "incident-saga:x y"/' \
  "$WORK/starter.keiro" > "$WORK/both.keiro"
"$DSL" check "$WORK/both.keiro"; echo "exit $?"
"$DSL" scaffold "$WORK/both.keiro" --out "$WORK/out"; echo "exit $?"
grep -n 'Nope\|x y' "$WORK/out/Generated/MyService/IncidentProcess/Process.hs"
```

Today this prints:

```text
OK
exit 0
exit 0
36:import Generated.MyService.Nope.Domain qualified as Target
72:incidentProcessCategory = Stream.categoryUnsafe "incident-saga:x y"
```

After M2 the `check` line is replaced by two errors and exit 1, and `scaffold` exits
non-zero without creating `Process.hs`:

```text
both.keiro:6: error[SagaCategoryIllegal]: saga category "incident-saga:x y" contains '-' …
both.keiro:6: error[ProcessUnresolvedRef]: target 'Nope' does not resolve to a declared aggregate
exit 1
```

Take the baseline and compare after each milestone:

```bash
grep -rl 'reactions version' --include='*.keiro' keiro-dsl jitsurei blueprints | sort > "$WORK/files"
while read -r f; do printf '%s ' "$f"; "$DSL" check "$f" 2>&1 | grep -o '\(error\|warning\)\[[A-Za-z]*\]' | sort | tr '\n' ' '; echo; done < "$WORK/files" > "$WORK/baseline.txt"
```

Rerun into `after.txt` and `diff "$WORK/baseline.txt" "$WORK/after.txt"`. Files that belong
to a workspace are checked through their `.keiro-workspace` manifest if `check` on the
member alone fails at baseline.

Per milestone:

```bash
nix develop -c cabal test keiro-dsl:tests --test-show-details=direct
nix develop -c just bug-reports-validate
```

At the end:

```bash
nix develop -c z3 --version
nix develop -c just conformance-corpus-policy
nix develop -c just generated-name-policy
nix develop -c just process-reaction-proof
nix develop -c just verify
```

Commit at each milestone with a Conventional Commits subject, for example
`fix(dsl): resolve reaction process references in check`, and these trailers on every
commit of this plan:

```text
MasterPlan: docs/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0.md
ExecPlan: docs/plans/357-validate-every-reference-and-safety-rule-in-reaction-processes.md
Intention: intention_01m9enj4v5e5z8ek8vm51j02wy
```


## Validation and Acceptance

Behaviour that must be observed. For each fixture in the table, `keiro-dsl check` exits 1
and prints exactly one error with the listed code, and `keiro-dsl scaffold` on the same
file exits non-zero and writes no module. `keiro-dsl new process | keiro-dsl check
/dev/stdin` exits 0 and prints two `warning[ProcessBenignInversion]` lines and no error.
`nix develop -c cabal test keiro-dsl:tests --test-show-details=direct` passes, including
the extended fixture list and the "reaction process starter mutations" block; that block
fails before M2 to M4 for every row not marked existing, which is the proof the tests
measure the change. `nix develop -c just verify` passes.

Guarantees that must not be weakened, and the evidence for each.

Generated bytes for existing sources are unchanged. `nix develop -c just
conformance-corpus-policy` regenerates the conformance corpus and
`nix develop -c just generated-name-policy` checks generated names; both must pass with no
file under `keiro-dsl/test/conformance-*` modified (`git status --short keiro-dsl/test`
shows only new fixtures and `Main.hs`). `Scaffold.hs` is not edited by this plan at all,
which `git diff --stat` must confirm. Those gates measure only the sources in the corpus;
the baseline comparison in Concrete Steps is what shows that no other valid reaction
process in the repository became refused.

Reaction fingerprints and fold identity are unchanged. `processReactionFingerprintFrom`
and `Keiro.Dsl.CanonicalEncoding` are not edited; the retained fingerprint assertions in
`keiro-dsl:tests` and `nix develop -c just process-reaction-proof` (which mutates the
reaction and timer conformance suites and expects them to fail) must pass unchanged.

Replay, identity vectors, wire bytes and snapshots are not touched: no file under `keiro/`,
`keiro-ops/` or any runtime package changes, and timer and fired-event id derivation is
generated exactly as before for every accepted source. The rule
`TimerIdFieldNotCorrelation` refuses a spelling the generator already ignored; it changes
no id.

Capability gating is not extended: the new rules do not consult the language contract.
Solver exactness is not involved; the symbolic lane is exercised only as part of
`keiro-dsl:tests`, which needs `z3` from the dev shell.

Performance. The change is in `keiro-dsl check`, a build-time tool. No per-event, per-step
or per-request runtime path is touched, and no guard in `scripts/bench-regression.sh`
measures `keiro-dsl`; none is needed. The added work per process is linear in its clauses.

The diagnostic codes are a public contract. The acceptance for that is the changelog: every
recoded case and every new constructor is named under Breaking Changes or New Features in
`keiro-dsl/CHANGELOG.md`.


## Idempotence and Recovery

Every step is additive and can be repeated. The scratch directory is outside the
repository and can be deleted at any time. `okf id next` only prints a handle; if the
report file already exists, reuse its handle and do not allocate another. Fixtures are
plain files; regenerating one from the starter overwrites it with the same content. If
`just conformance-corpus-policy` reports a changed generated file, a rule did not cause it
(rules do not generate); look for an accidental edit to `Scaffold.hs` and restore it with
`git checkout -- keiro-dsl/src/Keiro/Dsl/Scaffold.hs`. If a rule turns out to refuse a
valid source after it is committed, narrow the rule in a follow-up commit and add the
source as a passing fixture; do not weaken the mutation test's coverage guard to make it
pass. Do not run two cabal builds at once in this checkout.


## Interfaces and Dependencies

No new library is used. No prerequisite plan or milestone exists; the parent declares no
hard or soft dependency for this plan.

In `keiro-dsl/src/Keiro/Dsl/Validate.hs` (module `Keiro.Dsl.Validate`), at the end of the
work:

```haskell
-- Name and bound checks for one reaction process; accumulates every failure.
reactionProcessSurfaceRules :: Spec -> ProcessNode -> ReactionBody -> [Diagnostic]

-- Unchanged signature. Runs the surface rules, then the typed checker only if
-- the surface rules reported no Error.
validateProcess :: EffectiveLanguageContract -> Either (NE.NonEmpty TypeGraphError) TypeGraph -> Spec -> ProcessNode -> [Diagnostic]
```

`DiagnosticCode` gains `ProcessBindingDuplicate`, `ProcessCommandBindingIncomplete` and
`ProcessTimerPayloadDuplicateField`, and loses none. `reactionProcessSurfaceRules` need not
be exported. `Keiro.Dsl.ProcessReaction.checkProcessReaction` keeps its signature and
behaviour; its other callers (`Keiro.Dsl.ScaffoldRecord`, `Keiro.Dsl.CheckReport`,
`Keiro.Dsl.Harness`, `Keiro.Dsl.CoordinationImpact`) run on a service that has already
passed validation and are not changed. If `scaffold` is found to reach any of them for a
source `check` refuses, that is a defect in this plan's acceptance and must be fixed here,
by making `scaffold` stop on validation errors as it does for every other node kind.

What other plans rely on:
`docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md`
reads this plan's Outcomes for the list of process and timer constructors that still have
no emitter, and
`docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md`
checks this plan's changelog entries against the code.
