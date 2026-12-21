---
type: Reference
title: Keiro DSL Validation and Evolution
description: Understand Keiro DSL validation layers and language gates, evolve deployed specifications safely, and review the authoring checklist.
docId: DOC-34
tags: [keiro, dsl, validation, evolution, reference]
generated:
  by: anthropic-claude-code/claude-opus-5-5
  at: 2026-11-18T21:30:13Z
timestamp: 2026-12-12T05:00:00Z
---

# Keiro DSL Validation and Evolution

This page describes what the checker validates, how language versions gate
syntax, the workflow for evolving a deployed specification, and the authoring
checklist. The [Keiro DSL Reference](keiro-dsl-reference.md) lists the clauses
of every top-level declaration; this page covers the rules `check` and `diff`
apply to them.

## Validation model

The tool separates three failure classes:

1. A parse failure means the source does not match its selected language grammar.
2. An `error[Code]` means the graph parses but cannot safely or faithfully
   lower. `check` exits non-zero, and scaffold writes nothing.
3. A `warning[Code]` calls out a risky but explicit policy, incomplete
   operational proof, or adoption state. Warnings do not make `check` fail by
   default. `--deny-warnings` and `--deny CODE` escalate only this invocation's
   exit result; the diagnostic still renders and reports as `warning`.

A green `check` also means the default scaffold plan has no refusal that is
decidable from the checked graph. Empty aggregates and contracts are
`AggregateEmpty` and `ContractEmpty` errors under every language version. Module
path collisions, generated/consumer import cycles, unsound behavior derivation,
duplicate conformance fact keys, and unexpected internal planning failures use
`GeneratedPathCollision`, `GeneratedImportCycle`, `BehaviorDerivationInvalid`,
`ConformanceFactKeyCollision`, and `GeneratedPlanningInvariantViolation`.
Diagnostics retain source locations where planner evidence exposes them.

A repeated aggregate or other node name is the error `DuplicateNodeName`, and a
state listed twice in one aggregate is `AggregateDuplicateState`; both name the
repeated declaration's line. `ClockSampled` fires when a guard or register
write reads `now`, `currentTime`, `wallClock`, `today` or `utcNow` without a
root and the name is not a register or a field of that transition's command. A
register or command field with one of those names is just that field, and
`cmd.now` or `reg.now` never samples a clock. The spec-derived harness uses the
same rule to decide which transitions are clock-free.

Scaffold still owns evidence that exists only after an output tree and invocation
options are known: exact generated-banner protection, golden-root divergence,
explicit name-migration authorization, and stale generated evidence. It also
re-runs the shared gates after applying `--module-root`, `--collocate`,
`--runtime-package`, and golden inputs, so an override-induced refusal is detected
before a write set exists. These checks are defense in depth, not a second
semantic vocabulary.

Declare `language keiro-dsl 6` in every source and workspace member. The
check report names `RetiredLanguageVersion` for a declared version 1–5 and
`MissingLanguageDeclaration` for a missing declaration. The only
`--min-language` value is 6. A valid Language 6 source reports
`"languageSupport": "stable"` and runtime semantics `keiro-dsl/runtime-semantics/5`.
The `/5` suffix numbers the profile generation, not the language. Language 6
was published on the fifth profile because its additions needed no new
replay-fold identity, and the identifier is written to ledgers and topology
documents, so it does not change. Every registered profile contains all the
Language 6 runtime capabilities
([ADR-71](../adr/0071-the-language-6-surface-is-frozen-and-its-capabilities-are-the-profile-floor.md)).

Language 6 gained one addition after 0.28.0.0:
[arithmetic on `Natural` wrappers](keiro-dsl-aggregates.md#natural-wrapper-arithmetic),
reached only through a `natural-arithmetic` clause. The language number did not
change, so `language keiro-dsl 6` alone does not say which release a source
needs. keiro-dsl 0.28.0.0 refuses a source that uses the addition with a parse
error; it never accepts the source with another meaning. Upgrade every tool
that reads the specification before you use the clause. A source without it
gets the same results from both releases.

Diagnostic codes that the checker can no longer emit are retired, not kept.
`--deny` of a retired name, such as `DeprecatedLanguageVersion`, prints a notice
on stderr and is ignored for one release; the exit status and report are those of
the same command without it. After that release the name is rejected as unknown.

Use Keiro 0.27.0.0 to check and diff affected inputs against retired
revisions before upgrading. Review the resulting generation and replay
surfaces and prepare retained data.
[Pre-1.0 migration guide](../guides/migrating-keiro-pre-1.0-compatibility.md)

The warning policy follows the evidence boundary. Three warnings depend on
operational history and therefore remain warnings: `DeprecatedEventReplayHazard`,
`EventRetirementInProgress`, and `ReplayOnlyCommandStillLive`. Deny them in CI
until the database-backed audit establishes the relevant fleet fact. Five
warnings describe deliberate or currently accepted policy:
`WqUnloggedDurability`, `ProcessBenignInversion`, `RouterBenignInversion`,
`AmbiguousFollowsRejectedPolicy`, and `PolicyDeadLetterUnused`. One more makes
an accepted but currently inert declaration explicit:
`IntakeBindFlagUnenforced`. Teams may deny
any of these warnings without changing the shared language contract. Two internally decidable
warnings, `WireSchemaVersionMismatch` and `RmProjectionWithoutNode`, are
candidates for an error in a future language version rather than retroactive
tightening of a published one. They can be selected with `--deny` today.

The checker validates local syntax and whole-service coupling. Important closed
surfaces include:

- unique declarations, fields, states, registers, map cases, topic aliases,
  columns, and durable identities;
- valid TypeID prefixes and declared ID admission domains;
- typed aggregate expressions, initial values, transition ownership,
  event-sourced state changes, reachability, terminal states, upcaster chains,
  wire policy, projection maps, and snapshot fixtures;
- process/router aggregate, command, key, binding, field, projection, resolver,
  verified resolve-row, timer, and worker-policy references;
- contract topic syntax and topology; intake binding, schema, dedupe, decode,
  persistence, and complete disposition policy; emit topic affinity; publisher
  ordering/backoff/attempt policy; list payloads cannot supply outbox or dedupe
  identity (`ContractListFieldUsedAsKey`), nor can `Optional` payload fields
  (`ContractOptionalFieldUsedAsKey`), while canonical envelope identities
  retain precedence over colliding payload names. Across revisions, `diff`
  reports an added `Optional` contract field as `ContractOptionalFieldAdded`,
  a wire-compatible warning with a `consumer-build` advisory that passes the
  default gate;
- queue payload vocabulary, bounded durations, identity fixtures,
  FIFO/group/provisioning rules, complete disposition, and dispatch
  read-model/queue references;
- PostgreSQL read-model names, types, shape fixtures, freshness, catalog
  targets and rebuild groups, and projection ownership; and
- workflow label, input, patch, rotation, signal, operation, and stable identity
  rules.

Diagnostics include a source line. Fix the specification first. If a generated
harness later fails, fix the create-once behavior or evidence named by that
harness; do not weaken the generated runtime boundary.

Projection catalog query-supply diagnostics are:

- `CatalogReadModelBindingMissing` when no observed target is declared;
- `CatalogTargetUnknown` or `CatalogReadModelTargetOutsideGroup` for an invalid
  target prerequisite;
- `CatalogReadModelSupplierMissing` when the complete valid target set has no
  supplier;
- `CatalogReadModelMultipleSuppliers` when valid observed targets span owners,
  with every owner claim site attached; and
- `CatalogReadModelLegacyProjectionConflict` when a catalog-bound query is also
  named by an aggregate-local legacy projection clause.

Existing missing/multiple target-owner diagnostics remain authoritative at target
claims rather than producing duplicate query noise.

## Evolution workflow

For any persisted or public change:

1. Edit the source.
2. Run `check` and resolve every error.
3. Run `diff --since <deployed-ref> --explain`.
4. For private event changes, bump event versions, preserve contiguous
   upcasters, and capture goldens as directed.
5. For read-model shape changes, bump the model version and update the reported
   shape fixture together.
6. For snapshot or hand-owned fold changes, bump the corresponding codec,
   shape, or `FoldVersion` identity.
7. Scaffold into a clean tree, reconcile the generated manifest and stale
   report, then compile all hand-owned modules.
8. Run generated codec, binding, behavior, snapshot, forward/replay, and
   service integration conformance tests.
9. Follow the rollout constraints from `diff`; run the real-log replay gate
   when replay impact is reported.

Removing a command together with its emitted event and destination state is a
valid source edit that `diff` classifies as breaking. Each revision resolves
against its own declarations. Use `--report-out diff.json --replay-impact-out
replay.json` to retain both reports: a breaking compatibility gate normally exits
1 after writing them. The compatibility report names the removed event, command,
and state; replay impact selects affected event types and snapshot-bearing streams.
An aggregate-wide state-layout change can select every old event; a same-state
removal selects the removed event without adding unrelated event types. A replay-only
remedy is unavailable when its required declarations have been deleted. These reports
identify migration and audit work; they do not establish that stored history is safe.

Do not treat a green parse as semantic validation, a green check as proof of
hand-owned behavior, or finite fixtures as proof of every possible consumer
value. The toolchain makes each remaining obligation explicit so CI and rollout
policy can own it at the correct boundary.

Changing an event field from a scalar to a one-field record changes its JSON
even when the stored number is the same. Treat it as an event change (step 4),
not as part of adopting wrapper arithmetic.

## Workflow fragment diagnostics

`WorkflowExtensionDuplicate` identifies a repeated point and
`WorkflowExtensionNotTopLevel` identifies a point inside a patch.
`FragmentItemNotAllowed` identifies extension and rotation items in a fragment.
`FragmentDuplicateName` identifies a repeated stable fragment name for one host.
Ordinary workflow label and patch ID checks apply within each fragment.

When the host is available, the checker can also report
`FragmentExtensionPointUnresolved`, `FragmentLabelCollision`,
`FragmentPatchCollision`, `FragmentLabelPrefixRequired` and
`WorkflowSleepDelayUnresolved`. A composition reports `FragmentHostUnresolved`
when a selected fragment names a workflow outside the host unit.

Adding an extension point is additive (`WorkflowExtensionPointAdded`).
Removing it is breaking (`WorkflowExtensionPointRemoved`). Moving it is a
breaking `WorkflowBodyChanged`, and changing its prefix rule is advisory
(`WorkflowExtensionRuleChanged`). Body changes in a fragment follow exactly
the host's body classification. Adding a fragment is additive, removing it
is breaking, and moving it to a different workflow or point is breaking.
`FragmentStableNameChanged` is advisory, with independent findings for
label changes. Adding or removing a fragment unit in a composition, or
changing the host path, gives an advisory `CompositionMembershipChanged`.

## Authoring checklist

Before committing a new or changed service specification:

- The first non-comment line is exactly `language keiro-dsl 6` for each source and workspace member.
- `check` exits zero for the whole source or workspace.
- Every public/persisted field has an intentional type and wire spelling.
- Aggregate time comes from command/input data, never a sampled clock.
- Every state change emits an event; guarded siblings are mutually exclusive.
- Event changes have a version, contiguous upcaster chain, and payload goldens.
- Mapped structural and refined bindings are total; opaque boundaries are
  intentional and visible in coverage.
- A changed ID admission domain, date, set, or base16 policy is treated as a
  semantic change with a retained reader, never as a refactor.
- Intake and queue disposition tables contain every required outcome and keep
  transient failures separate from poison or terminal failures.
- Stable process, router, workflow, queue, read-model, topic, patch, and outbox
  identities will not change accidentally.
- `diff` is green under the service's chosen compatibility gates and its
  rollout constraints are recorded.
- Scaffold output, the Cabal manifest, create-once holes, behavior evidence,
  and generated conformance harnesses are all reconciled and green.

For deciding whether a service should use the DSL at all, see
[Choosing `keiro-dsl`](../guides/choosing-keiro-dsl.md). For runtime concepts
behind the declarations, see [Core Concepts](core-concepts.md),
[Codecs And Event Evolution](codecs-and-event-evolution.md),
[Process Managers And Timers](process-managers-and-timers.md),
[Durable Workflows](durable-workflows.md), and [Work Queues](work-queues.md).
