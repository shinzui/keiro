---
id: 49
slug: address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0
title: "Address the REV-21 review findings and stabilize Language 6 for Keiro 1.0"
kind: master-plan
created_at: 2026-12-10T00:27:36Z
intention: "intention_01m9enj4v5e5z8ek8vm51j02wy"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-10T00:27:36Z
  reviews:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      verdict: "changes-requested"
      note: "Pre-implementation round over all eight children: coordination sound; performance evidence and four cross-plan conflicts missing"
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T01:25:51Z
      mode: "update"
      note: "Recorded review round, performance evidence ownership, new integration points and open owner decisions"
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T03:15:36Z
      mode: "update"
      note: "Added EP-9 for the hyphen-boundary stream collision; recorded owner decisions on the fix and one-way parking"
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-10T21:45:46Z
      mode: "update"
      note: "Recorded the EP-9 review results and its integration with EP-5 and EP-7"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-11T00:04:20Z
      mode: "implement"
      note: "EP-1 Complete, EP-2 In Progress; cross-plan findings from EP-1 and EP-2 M0 recorded"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-12T03:06:36Z
      mode: "implement"
      note: "EP-6 marked Complete; 0034 checksum change noted for EP-8"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-12T04:14:40Z
      mode: "implement"
      note: "EP-7 complete; registry and progress updated"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-13T01:23:25Z
      mode: "implement"
      note: "EP-3 marked Complete with ADR-71 and paired timing evidence"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-13T06:45:48Z
      mode: "implement"
      note: "EP-4 Complete; Phase 2 gate closed; Outcomes written"
---

# Address the REV-21 review findings and stabilize Language 6 for Keiro 1.0

This MasterPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Vision & Scope

The review record `docs/reviews/keiro-0-22-to-0-28-candidate-review.md` (REV-21, recorded at
commit `43edc0f6` against REV-20's commit `a62850d3`) examined the 0.22.0.0 to 0.27.0.0
releases and the unreleased 0.28.0.0 removal candidate, with the owner's goal of stabilizing
the DSL for 1.0 as its frame. It found that data written in current formats keeps every
identity, replay and wire guarantee, and it found five groups of problems, numbered F1 to F36
in the record. Language 6, now the only language `keiro-dsl` executes, accepts reaction
processes with undeclared targets and illegal stream categories and refuses a `target` or
`rebuild-group` block written after an aggregate. The removal of Languages 1 to 5 left their
gating, parser branches, diagnostic codes and ledger migration code in the public library. A
workflow whose stored id contains `:` or `#`, which 0.27.0.0 accepted, is skipped by the
resume worker and never collected after the upgrade, with no check an operator can run first.
The HTTP operational surface trusts the request's own `Host` header when deciding whether a
mutation is same-origin. And the documentation, changelogs and upgrade edge still call
Language 6 a candidate and name a small fraction of what 0.28.0.0 removes.

When this initiative is complete, an author can rely on three statements about Language 6:
`keiro-dsl check` rejects every process that names something undeclared or unsafe; the order
of top-level declarations never changes whether a source parses; and `keiro-dsl pretty`
never changes whether a source is valid. A library consumer sees a `keiro-dsl` API that
contains only what Language 6 uses, with the retired-language machinery either deleted or
kept by a recorded decision. An operator upgrading from 0.27.0.0 can run one documented
preflight that lists every stored workflow, timer, child result and awakeable the new release
will refuse, and a row that slips through is counted and parked rather than retried for
ever. Stored identities in a retired format that the 0.27.0.0 separators cannot confuse
with another workflow's stream or timer ids keep running; the ambiguous ones (an id
containing `:` or ending in `#` and digits) are parked with a reason, because trusting them
could let one workflow's collection delete another's journal. Two identities that
0.28.0.0 itself accepts can also share one stream, because the name and the id may both
contain `-`; after EP-9 the second such workflow is refused at start with a named error,
pairs already stored are marked, stopped and reported, and collecting one never deletes a
stream another still uses. A browser page whose name was rebound to the loopback address cannot run a confirmed
mutation or read operational data. A reader of the README, the user reference, the authoring
skill, the changelogs and the 0.27.0.0 to 0.28.0.0 edge is told the same thing the code
does. And the release gate evidence for 0.28.0.0 is recorded at the commit that is tagged.
Nothing the initiative changes is slower afterwards without that being measured and
accepted: every changed path that runs per event, step, request, poll or command-line
invocation has named evidence, and a passing release gate alone is not counted as that
evidence (see "Performance evidence" under Integration Points).

Included: every finding in REV-21 that requests a change, and the evidence that the changes
cause no performance regression. Excluded: the publishing half of the release cut (tags,
Hackage uploads, the GitHub release), which follows `agents/skills/release/SKILL.md`. The
preparing half is not separable: steps 1 to 3 of that skill (versions, moving `[Unreleased]`
changelog entries under a version heading, `release-prepare`) change tracked source, so
EP-8's final gate runs as step 4, after them, or it is not at the commit that is tagged.
Also excluded: new language features; the open bug reports BUG-3, BUG-4, BUG-6 to
BUG-9 and BUG-13, which keep their own fix plans, except BUG-5, which EP-6 fixes because it
sits in the outbox statements this initiative already reviews; and performance
optimization, which REV-21 did not measure (proving no regression is in scope, making
anything faster is not). Declaring 1.0.0.0 is a separate decision the owner takes after this
initiative; EP-3 and EP-4 produce the frozen-surface statement that decision needs.


## Decomposition Strategy

The findings were grouped by the behaviour a person can verify afterwards and by the files
that change together, not by review item.

Four plans are about the DSL, because that is the surface about to be frozen. EP-1 restores
validation of reaction processes (F1). EP-2 fixes the remaining places where the Language 6
front end and generator give a wrong answer for a valid or invalid source (F2 to F9). They
are separate because EP-1 is one coherent rule set in `ProcessReaction.hs` and `Validate.hs`
verified by negative fixtures, while EP-2 is a set of independent parser, printer and
generator repairs verified by round-trip and ordering properties; either can ship without
the other. EP-3 removes the retired-language machinery from the front end (F10 to F12) and
EP-4 removes it from the back end and sets the library boundary (F13 to F15). They are
separate because the front-end removal changes exported grammar and diagnostic types that
every other DSL module pattern-matches, while the back-end removal changes on-disk ledger
handling and the cabal `exposed-modules` list; each needs its own recorded decisions about
what stays, and each is large enough that one plan would be hard to resume.

Two plans are about the runtime packages. EP-5 makes the 0.28.0.0 data-format removals
visible and recoverable (F16 to F21). EP-6 closes the HTTP and operator-surface findings and
the outbox items beside them (F22 to F27, F36). They are separate because EP-5 changes the
`keiro` library's workflow and timer paths and adds an operator preflight, while EP-6
changes `keiro-ops`, `keiro-ops-http` and outbox SQL; their tests and reviewers differ.

Two plans are about what a reader and a releaser rely on. EP-7 reconciles the prose: user
reference, guides, authoring skill, changelogs, upgrade edge and tracking records (F28 to
F31, F35). EP-8 restores the evidence behind the gates: the deleted Codd tests, the gates
that pass without checking, a mechanical check of changelogs against removed exports, and a
release gate run at the commit to be tagged (F32 to F34). They are separate because EP-7 is
prose that must wait for the code plans to settle, while EP-8 is scripts and tests that can
start immediately.

One plan was added after the pre-implementation review. EP-9 stops two accepted workflow
identities from sharing a journal stream. It is separate from EP-5 because EP-5 deals with
identities in retired formats and adds no migration, while EP-9 deals with identities valid
today and adds a migration, a unique index and a start refusal; it reuses EP-5's parked
representation and preflight instead of defining its own.

Phase 1 is what the 0.28.0.0 tag waits on: EP-1, EP-2, EP-5, EP-6, EP-7, EP-8 and EP-9. Phase 2 is
what the 1.0 freeze waits on and may land in 0.28.0.0 or in a following 0.x release: EP-3 and
EP-4. The split exists because Phase 1 fixes behaviour that is wrong today, while Phase 2
removes code that is unreachable today; shipping 0.28.0.0 with the residue is safe, freezing
1.0.0.0 with it is not. If Phase 2 lands before the tag, EP-7 describes the reduced surface;
if not, EP-7 describes the surface as it is and EP-3 and EP-4 each update the pages they
change.

Two alternatives were rejected. Folding EP-3 into EP-1 ("fix process validation and delete
the dead codes together") would have tied a correctness fix the tag needs to a library-wide
API removal it does not. Splitting EP-2 into a parser plan and a generator plan would have
produced two small plans with no dependency between their parts and nothing gained in
verifiability; EP-2 instead uses one milestone per defect.

Relevant local ADRs, read for this decomposition. ADR-49
(`docs/adr/0049-language-6-is-the-sole-pre-1-0-coverage-and-data-support-baseline.md`)
decides that 0.28.0.0 executes only Language 6, that predecessor readers and fixtures are
deleted rather than frozen, and that "every old assertion about a function that remains
supported must have a passing Language 6 replacement" and "meaningful error paths" are
preserved; F1 and F32 are departures from that sentence, and EP-1 and EP-8 restore it. It
also states that hand-written positional managers remain supported, which settles the
wording question in F16. ADR-53
(`docs/adr/0053-the-http-operational-surface-is-a-transport-over-the-ops-command-tree.md`)
defines the mutation protocol and admission budget EP-6 amends. ADR-56
(`docs/adr/0056-inspection-feeds-own-bounded-shared-drivers-and-an-active-only-wake-cursor.md`)
is why feed schema verification and snapshot re-encoding stay as they are. ADR-58
(`docs/adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md`)
governs the release gate EP-8 runs. ADR-62
(`docs/adr/0062-the-service-topology-is-a-versioned-keiro-owned-contract-emitted-under-the-lowest-sufficient-schema-id.md`)
fixes the topology contract EP-2 and EP-4 must not change in bytes. ADR-66
(`docs/adr/0066-workflow-fragments-declare-separately-owned-journal-labels.md`) frames the
fragment await question in EP-2. ADR-68
(`docs/adr/0068-outbox-publication-follows-enqueue-sequence.md`) frames the outbox items in
EP-6. No cross-repository ADR applies.

This initiative is expected to produce three new ADRs: one from EP-3 recording which
Language 6 syntax is frozen and which predecessor spellings were removed or kept; one from
EP-4 recording the `keiro-dsl` library boundary and the ledger format statement; and one
from EP-5 recording how the runtime treats stored data in a retired format (count, park,
report; never retry for ever and never drop).


## Exec-Plan Registry

| # | Title | Path | Hard Deps | Soft Deps | Status |
|---|-------|------|-----------|-----------|--------|
| 1 | Validate every reference and safety rule in reaction processes | docs/plans/357-validate-every-reference-and-safety-rule-in-reaction-processes.md | None | EP-2 M0 | Complete |
| 2 | Make the Language 6 parser order-independent and its pretty-printer and diagnostics exact | docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md | None | None | Complete |
| 3 | Remove unreachable predecessor-language machinery from the keiro-dsl front end | docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md | EP-1, EP-2 | None | Complete |
| 4 | Retire predecessor ledger and edition migration paths and set the keiro-dsl 1.0 library boundary | docs/plans/360-retire-predecessor-ledger-and-edition-migration-paths-and-set-the-keiro-dsl-1-0-library-boundary.md | None | EP-3 | Complete |
| 5 | Make retired workflow identities and data formats visible and recoverable across the 0.28 upgrade | docs/plans/361-make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade.md | None | None | Complete |
| 6 | Close the remaining HTTP and operator-surface hazards and document the outbox migration lock | docs/plans/362-close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock.md | None | None | Complete |
| 7 | Reconcile the documentation, changelogs and upgrade edge with Language 6 as the only language | docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md | Final milestone: EP-1, EP-2, EP-5, EP-6, EP-9 Complete | EP-3, EP-4, EP-8 | Complete |
| 8 | Restore the evidence behind the release gates before the 0.28.0.0 tag | docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md | Final milestone (gate run at the tag commit): EP-1, EP-2, EP-5, EP-6, EP-7, EP-9 Complete | M7 before EP-6 M4 | Complete |
| 9 | Prevent two workflow identities from sharing one journal stream | docs/plans/365-prevent-two-workflow-identities-from-sharing-one-journal-stream.md | M3: EP-5 M1; M4: EP-5 M3 | EP-5 M5 (ADR), EP-6 (schema regeneration) | Complete |

Status values: Not Started, In Progress, Complete, Cancelled.
Hard Deps and Soft Deps reference other rows by their # prefix (e.g., EP-1, EP-3).
A whole-child hard dependency requires that child to be Complete. If only a milestone's
accepted output is needed, name it explicitly (e.g., EP-1 M1) and explain it below.


## Dependency Graph

EP-1, EP-2, EP-5, EP-6 and the early milestones of EP-7 and EP-8 have no dependency on one
another and can proceed in parallel. EP-1 and EP-2 both edit `keiro-dsl` but different
functions; the Integration Points below say who owns the shared types.

EP-3 hard-depends on EP-1 and EP-2 being Complete. EP-1 decides which of the fourteen
orphaned process diagnostic codes get an emitter again; EP-3 deletes whatever still has
none, so running EP-3 first would delete codes EP-1 needs and force it to re-add them under
new names. EP-2 makes declaration keywords contextual in the aggregate and type-expression
parsers and repairs the expression-name walk that EP-3's removal of `EAtom` rewrites; doing
the repairs on the old shape first keeps EP-3 a pure removal with no behaviour change to
verify.

EP-9's first two milestones (reproduction, migration `0035` and the named start refusal)
depend on nothing. Its M3 needs EP-5 M1's accepted parked representation and classifier,
because marked rows are stopped in that representation; its M4 needs EP-5 M3's accepted
preflight command, to which it adds one category. It soft-depends on EP-5 M5 for the ADR it
amends (it writes its own if that ADR does not exist yet) and on EP-6, because both
regenerate `keiro-migrations/expected-schema/native/keiro-v18.txt` and whichever lands
second regenerates from the other's result.

EP-4 has no hard dependency. It soft-depends on EP-3 because both shrink the public surface
and the ADR that records the library boundary reads better written once; if EP-4 runs
first it records its own half and EP-3 appends.

EP-7's early milestones (the candidate wording, the rejected syntax examples, the stale
version statements, the tracking records) depend on nothing and should start at once. Its
final milestone, the changelog and edge reconciliation, hard-depends on EP-1, EP-2, EP-5,
EP-6 and EP-9 being Complete, because each of those adds entries the reconciliation must check
against the code, and EP-5 defines the preflight the edge must document. It soft-depends on
EP-8 for the mechanical changelog check, which it should use if it exists.

EP-8's early milestones (Codd tests, gate repairs, the changelog check) depend on nothing.
Its final milestone, the accepted release gate at the commit to be tagged, hard-depends on
every Phase 1 plan being Complete, because a gate run before the last behaviour change is
the defect F34 records.

Two soft orderings inside Phase 1 came from the pre-implementation review. EP-2's M0
(restore the parser benchmark and record its baseline) should land before any other
`keiro-dsl` behaviour change, EP-1's included, because a baseline recorded after a change
measures the change. EP-8's M7 (the guard for claims against retained rows) should land
before EP-6's M4 (the finalize fence), so the fence is measured by a guard that existed
before it.

Suggested order for one contributor: EP-2 M0, EP-1, the rest of EP-2, EP-5, EP-9, EP-8
early milestones, EP-6, EP-7, release-skill steps 1 to 3, EP-8 final milestone, the publishing
steps of the release cut, then EP-3 and EP-4.


## Integration Points

`DiagnosticCode` in `keiro-dsl/src/Keiro/Dsl/Validate.hs`. EP-1, EP-2 and EP-3 touch it.
EP-1 owns the process and timer codes: it gives each rule an emitter under the existing
constructor name where one exists and reports in its Outcomes which constructors remain
without an emitter. EP-2 may add a code for the duplicate-state case and must not rename
existing ones. EP-3 deletes constructors with no emitter after EP-1 and EP-2 and owns the
`--deny` behaviour for an unknown or retired code. The codes are part of the JSON check
report, so a rename is a breaking change each plan must list.

`reservedWords` in `keiro-dsl/src/Keiro/Dsl/Parser/Core.hs` and the declaration-header
lookahead. EP-2 owns both (F2). EP-2 adds no reserved word, because two fixtures exist to
keep `language`, `fragment` and `extension` usable as identifiers; it adds a lookahead that
stops an aggregate body or a result type at the next declaration header. EP-3 must not
remove a word from the list or bypass the lookahead while deleting dead parser branches.

`keiro-dsl/src/Keiro/Dsl/LanguageVersion.hs`. EP-3 owns the registry, feature and
capability types. EP-4 consumes `SourceLanguage` and the semantic-contract row when it
changes ledger parsing and must not change the runtime profile identifier
`keiro-dsl/runtime-semantics/5`, which is part of fold identity. The representative check,
owned by EP-3 and reused by EP-4, is that the fold fingerprints and scaffold ledgers of the
existing Language 6 corpus are byte-identical before and after
(`nix develop -c just conformance-corpus-policy` and `generated-name-policy`).

`keiro-dsl/keiro-dsl.cabal` `exposed-modules`. EP-4 owns the list and
`scripts/check-dsl-api-boundaries` (the `dsl-api-boundaries` recipe). EP-3 removes exports
inside modules but moves no module between exposed and other.

Generated output. EP-1 adds refusals only and must leave generated bytes for valid sources
unchanged. EP-2's F7 repair changes generated bytes only for aggregates with
`domain-outcomes` and no silent transition, which no fixture has today, and its F4 repair
changes the generated harness's clock row only for sources `check` refuses today. EP-3 and EP-4 must
change no generated byte. Each plan proves this with the corpus policy gates.

The stored-data preflight. EP-5 owns its definition (the SQL and the `keiro-ops` command).
EP-7 documents it in the edge and the migration guide and must quote EP-5's queries rather
than restate them. EP-6 does not add a second preflight; its outbox migration guidance goes
in the same edge section. EP-9 adds one category (identities sharing a stream) to EP-5's
command and module (`Keiro.StoredDataPreflight`, `RetiredStoredDataSpec.hs`) after EP-5 M3
is accepted, and changes none of EP-5's categories.

The workflow start, discovery and collection code (`keiro/src/Keiro/Workflow/Instance.hs`,
`Gc.hs`, the discovery statement in `Resume.hs`). EP-5 owns the parked representation and
the identity classifier. EP-9 edits the same files after EP-5 M1 and adds only the
`stream_share` handling and the `WorkflowStreamShared` refusal; it defines no second way to
stop a row. Both plans edit the `claimInstance` statement: EP-5's edit lands first and EP-9
adds one predicate to the result.

Migrations. `0034` is unreleased and EP-6 edits it in place. EP-9 adds `0035`. EP-5 adds
none. Whichever of EP-6 and EP-9 lands second regenerates the expected schema and lock
files from the other's result.

`CHANGELOG.md` files, `blueprints/keiro-upgrade/migrations/0.27.0.0-to-0.28.0.0.md` and
`docs/guides/migrating-keiro-pre-1.0-compatibility.md`. Every code plan adds its own
entries under the four required headings as it lands. EP-7 owns the final reconciliation
and is the only plan that rewrites existing entries. EP-8 owns the script that compares
removed exports with the changelog.

`keiro/src/Keiro/Outbox/Schema.hs`. EP-6 owns the listing statement (F23) and the finalize
fence (F27). No other plan edits outbox SQL. The earlier, unimplemented fix plan for BUG-5
(`docs/plans/299-*.md`) proposed a new `claim_generation` column; EP-6 fences on the
existing `attempt_count` instead and marks plan 299 superseded when it lands.

The scaffold and workspace ledgers. EP-4 owns their parsing and keeps both headers at `v1`
with bytes unchanged. EP-2 removes only the "baseline unavailable" report line (F9) and
leaves the `query-contract-baseline` row as it is. EP-3 keeps the serialized
`languageSupport` and `sourceForm` values byte-for-byte; removing a field from a ledger is
EP-4's decision alone.

`scripts/check-doc-keiro-examples.py`. EP-7 writes it; EP-8 wires it into a gate. The
script needs a built `keiro-dsl`, so the gate must be a recipe in `_verify` after
`haskell-verify`, never `user-documentation-validate` or anything else `release-static`
depends on, because `release-static` runs before compilation.
`scripts/check-changelog-exports.py`. EP-8 writes it and wires it into `release-static`
only in its final milestone, after EP-7's reconciliation, because it fails on today's tree.

Performance evidence. Each child plan owns the evidence for the paths it changes and
states it as a checkable acceptance in its Validation and Acceptance section; EP-8's final
milestone owns the initiative-wide comparison and the coverage table that quotes the
children. The facts every plan relies on, read from the tree at `7d410f36`:

- The seven guards of `scripts/bench-regression.sh` compare the candidate with sources
  pinned months ago (`REFERENCE_SOURCES` in `scripts/bench_guard.py`) at a 1.25 ceiling, so
  a slowdown under 25% against an old source passes. A passing `release-gate` is therefore
  necessary and is not sufficient evidence for any plan here.
- `outbox` reaches only the batch "sent" finalize statement, never the failed, rejected or
  skipped ones. `workflow` runs `runWorkflow` in process (fresh, replay, suspend, patch) and
  never the resume worker, the timer worker, collection or the identity classifier.
  `inbox`, `command`, `projection`, `read-model` and `producer-identity` exercise nothing
  this initiative changes. The `durable-tracing` group in `keiro-bench` times
  `drainDueTimersWith`, but no guard selects it and it has no baseline.
- Nothing measures the HTTP surface (`inspection-interference` in `keiro-ops-http` is
  manual, built only under a flag, and has no pass criterion), the `outbox list` and
  `inbox list` statements, or `keiro-dsl`: commit `ab495156` deleted the three `benchmark`
  stanzas from `keiro-dsl/keiro-dsl.cabal` and left their sources under `keiro-dsl/bench/`
  uncompiled, two of them generating Language 4 and 5 text the front end now refuses.

The substitute evidence, by owner. EP-2 M0 restores `benchmark keiro-dsl-parser-bench`
against Language 6 sources and records a baseline before any behaviour change; EP-2 is the
only plan that adds a `benchmark` stanza, and EP-4 keeps that stanza building when it moves
the back end into the internal library. EP-1, EP-3 and EP-4 each run a same-machine paired
timing of the `keiro-dsl` binary before and after their change. EP-9 runs six alternating pairs of the `fresh`, `suspend` and `patch` workflow cells before
and after its index, bounds the extra buffers per start and per status transition on a
seeded 1,000,000-row instance table, and shows by a heap-only-update probe that the
per-step upsert gains no index write.
EP-5 pairs the `timer-100`
cell before and after its timer change and records a statement inventory and query plans
for resume, collection and wakes. EP-6 records query plans on a seeded 200,000-row table
for the finalize and listing statements and a paired HTTP timing for the Host guard. EP-8
M7 adds a guard for claims against retained rows, and EP-8 M8 runs a paired comparison of
`7d410f36` against the tag candidate for the six CSV families and `durable-tracing` at a
1.10 ceiling, without changing any ADR-58 rule, baseline or threshold. EP-7 writes no
performance claim into a changelog, the edge or a guide without citing one of these, and
states the operational cost of EP-5's preflight and EP-6's migration lock in those plans'
words. The paired thresholds (1.05 to 1.25, per plan) were confirmed by the owner on
2026-12-10 as acceptance ceilings. A result above a ceiling stops the plan: the implementer
records it and asks, and never raises the ceiling or re-records a baseline to pass. A result between "pass" and "regression" is inconclusive and blocks acceptance,
as ADR-58 has it for the guards.

`scripts/release_consumer.py`, its unit test, `agents/skills/release/SKILL.md` and
`jitsurei/ops-http/test/Main.hs`. EP-6 owns their move from `/keiro/health` to
`/keiro/ready`, because its health split removes `schema_drift` from the body the release
proof compares exactly; the comparison stays exact. EP-8 edits none of them.

`keiro-ops/src/Keiro/Ops.hs` holds the `Command` sum (there is no `Keiro.Ops.Command`
module). EP-5 adds the preflight command and EP-6 changes the listing commands; each adds
constructors and neither reorders or renames the other's.

`keiro-dsl/test/conformance-baseline.json`. EP-8 M2 owns the file. EP-7 rewords its
sixteen "candidate Language 6" `reason` strings only in a change that follows EP-8 M2, or
hands the list to EP-8 if EP-8 M2 has not landed.

`docs/user/migrations.md` carries a fourth copy of the outbox cutover paragraph. EP-6
rewrites all four copies; EP-7 reconciles and does not restate them. The "Parser scaling"
section of `docs/user/keiro-dsl-reference.md` names a benchmark that does not exist until
EP-2 M0; EP-7 checks it against the tree at its final milestone.

Document handles. EP-1 and EP-2 file bug reports, and EP-2, EP-3, EP-4 and EP-5 each
write an ADR. A handle number written in a child plan (for example BUG-20 or ADR-69) is the
number expected when the plan was drafted; the plan that lands first takes the next free
handle from `okf id next`, and later plans take what follows. No plan may assume another's
number.

Decisions that should become ADRs are listed at the end of Decomposition Strategy.


## Progress

2026-12-11: EP-1 and EP-2 are Complete. EP-1: BUG-20 fixed; paired `check` timing 0.989
to 1.050 against the 1.25 ceiling. EP-2: BUG-21 to BUG-23 fixed, ADR-69 recorded, `just
verify` green; paired parser benchmark medians 0.995 to 1.038 against the 1.10 ceiling,
scaling 1.96 to 2.01 against 2.5. EP-3 may now start (its EP-2 prerequisite is met).
EP-5 is Complete: F17, F18 and F20 fixed, ADR-70 recorded, `keiro-ops preflight
stored-data` added, `just verify` green; paired `timer-100` drain ratios 0.994 to 1.094
against the 1.10 ceiling (equal medians over three pairs), and `GUARD(workflow)=0` at the
final code commit. EP-9 is Complete: BUG-25 fixed by migration `0035` and the
`WorkflowStreamShared` start refusal, ADR-70 extended, `just verify` green; paired workflow
medians 1.016 (fresh), 1.003 (suspend), 1.018 (patch) against the 1.05 ceiling, and
`GUARD(workflow)=0`. One measured cost was accepted by the owner (backlog collection loses
its parallel plan; see Surprises). EP-8's early milestones are done through M7, so the
`outbox` guard existed before EP-6 M4 and measured it.

2026-12-12: EP-6 is Complete.

- F23, F26 to F28, F33, F35 and F36 are fixed, and BUG-5 is fixed by fencing every
  finalization on the claim's attempt count.
- ADR-53, ADR-57 and ADR-68 are updated, and `just verify` is green.
- `GUARD(outbox)=0` before and after the fence, with ratios within 1.05 of each other.
- Paired `GET /wf/list` medians: ratio 1.008 against the 1.05 ceiling.
- On 200,000 rows, no finalize or listing plan reads more buffers than before.
- EP-6 landed after EP-9, so it regenerated the expected schema and lock manifest.

2026-12-12: EP-7 is Complete. F30 to F33 are closed.

- The documentation describes Language 6 as the only language, and the DSL reference
  has a checked subsection for each of the 22 declarations.
- Every `keiro` fence passes `scripts/check-doc-keiro-examples.py`: 107 blocks, 0
  failed.
- Tracking records are reconciled (BUG-14 to BUG-19, IR-5, IR-34, IR-40, plans 267,
  296, 299, 303, 345 and 348, MasterPlan 45).
- The nine changelogs name every public API change, and the checker passes.
- The edge and the migration guide carry the stored-data preflight and the
  operator-facing changes.
- `just verify` exits 0.

2026-12-12: EP-8 is Complete, and the Phase 1 gate passes.
- Release-skill steps 1 to 3 are done: the owner confirmed 0.28.0.0.
- The candidate is `a22e5ce6`. Manifest `20261212T163446Z-dd64a1f0` is accepted.
- The paired comparison against `7d410f36` found no regression. The owner accepted one
  inconclusive projection case.

2026-12-12: Keiro 0.28.0.0 is published.
- The eight tags are on `491adbf1`.
- All sixteen Hackage uploads succeeded.
- The published consumer passed on its third attempt; the first two hit index lag and a
  Hackage mirror's 403.
- GitHub release: https://github.com/shinzui/keiro/releases/tag/keiro-0.28.0.0.
- Evidence: `keiro/bench/results/release-gates/0.28.0.0-release-status.md`.

Next: EP-3 and EP-4 (Phase 2).

REV-21 is recorded and all eight child plans are drafted. A
pre-implementation review round on 2026-12-09 read every child plan against the tree at
`7d410f36` and corrected the plans in place; its verdicts are in each file's provenance and
its cross-plan results are below. Cross-plan gates not represented by a single child:

- [x] Review gate (2026-12-09): each child plan reviewed against the code, with a per-path
  performance audit, before any implementation. Verdicts on the plans as drafted: EP-2,
  EP-5, EP-6 and EP-8 changes-requested, the other four comments. All findings the
  reviewers could verify in the tree were applied. Nothing was built or run in the round.
- [x] Owner decisions the review left open (2026-12-10): the owner chose the recommended
  default for every one, with the instruction to be careful with performance regressions.
  They are in the Decision Log; the lists under Surprises & Discoveries are kept as the
  record of what was asked.
- [x] Phase 1 gate: `nix develop -c just verify` and `nix develop -c just release-gate`
  pass at the commit to be tagged, which contains EP-1, EP-2, EP-5, EP-6, EP-7, EP-8 and
  EP-9 and
  release-skill steps 1 to 3; the manifest is committed; and EP-8's paired comparison and
  coverage table show no regression and no changed runtime path without named evidence
  (owned by EP-8's final milestone). Done 2026-12-12 at candidate `a22e5ce6`:
  - Manifest `keiro/bench/results/release-gates/20261212T163446Z-dd64a1f0-manifest.json`
    is accepted. It supersedes `20261212T151748Z-3ce336a0`, whose read-model stage was
    attributed `environmental`.
  - The paired comparison is in
    `keiro/bench/results/release-gates/0.28.0.0-candidate/initiative-pair/README.md`:
    105 cases, 0 regressions, and one inconclusive case the owner accepted.
- [x] EP-3 complete (2026-12-13): front-end predecessor machinery removed in five commits.
  The capture is byte-identical apart from the two reworded refusals, and ADR-71 is
  accepted. The paired capture timing median is 1.016 and the parser-bench row median is
  0.999 (ceiling 1.10). EP-4 (plan 360) is next.
- [x] EP-4 complete (2026-12-13), in four commits, `0489f221` to `25ccc411`. The owner
  accepted the single-library fallback for the boundary. Paired corpus-check ratios are
  0.958 after M2 and 1.004 after M3 (ceiling 1.10).
- [x] Phase 2 gate: after EP-3 and EP-4, the Language 6 corpus scaffolds to byte-identical
  output and ledgers, and the frozen-surface ADRs are accepted. Done 2026-12-13:
  - After every EP-3 and EP-4 milestone, corpus regeneration left no diff and the corpus
    and static gates passed.
  - ADR-71 and ADR-72 are accepted, and `just verify` passes.


## Surprises & Discoveries

- EP-7 M6 (2026-12-12), for EP-8 and EP-3: a comment edit above a record in keiro-dsl
  shifts the line numbers in `keiro-dsl/record-field-migration-0.15.md`, and `just
  verify` then fails at `record-migration-policy`. Regenerate the manifest with
  `python3 scripts/generate-record-migration-manifests.py`. EP-3 edits keiro-dsl sources
  and will hit this.

- EP-7 M5 (2026-12-12), for the release steps: BUG-5, BUG-20 to BUG-23 and BUG-25 carry
  `fixedVersion: "unreleased"` and must become `"0.28.0.0"` in the commit that tags
  0.28.0.0. Their `docs/bug-reports/index.md` rows say the same. The release skill has no
  step for this.

- EP-7 M2 (2026-12-12), for EP-8's gate wiring: `scripts/check-doc-keiro-examples.py` needs a
  built `keiro-dsl` executable, so it belongs in a post-build recipe, not in
  `release-static`. Its unit test is `scripts/tests/test_doc_keiro_examples.py` (16
  tests), and no gate discovers it yet; `release-static` runs only `test_release*.py` and
  `test_bench_guard.py`. At the end of M2 the invocation, with `--max-clause 27`, ran 84
  blocks with 0 failed, in 1.4 s and 57 processes. EP-7 M4 adds reference examples, so
  take the final counts and the `--max-clause` value from plan 363 when M4 is done. Done: after M4 the invocation is
  `--max-clause 27 --require-top-level docs/user/keiro-dsl-reference.md`. It prints 107
  blocks with 0 failed, in 1.9 s and 81 processes.

- EP-6 (2026-12-12): changing the unreleased `0034` in place gives it a new checksum. Any
  database migrated from an earlier master commit, including Kenshou cells or
  release-gate fixtures built before `664ec6b7`, fails plan verification with
  `MigrationChecksumMismatch` and must be rebuilt. Before EP-8's gate run at the tag
  commit, check that no database or fixture it reuses predates that commit.

Document cross-plan insights, dependency changes, scope adjustments, or unexpected
interactions between child plans. Provide concise evidence.

- Drafting the child plans against the code corrected REV-21 in several places, and the
  review record was amended before it was committed. The corrections that change a plan's
  shape: stored workflow ids containing `:` or ending in `#<digits>` really are ambiguous
  (EP-5 parks them instead of trusting them); the three "legacy" spellings in F11 are
  current Language 6 used by dozens of fixtures (EP-3 keeps them); reserving `fragment` or
  `language` would break pinned fixtures (EP-2 uses a lookahead); `other-modules` cannot
  hide the back end because the executable, the tests and public modules import it (EP-4
  uses a private internal library with a public re-export list, behind a prototype); and
  tightening the retirement gate refuses 21 of its 52 mappings (EP-8 repairs them).

- Each child plan lists decisions it took on a recommended default and left open for the
  owner. The ones with visible consequences: `/health` becomes liveness and schema
  verification moves to `/ready` (EP-6); requests whose `Host` is not allow-listed answer
  421, including behind a wildcard bind (EP-6); `inbox list` orders by `dedupe_key` (EP-6);
  three process diagnostics change code in the JSON report and three warnings return for
  reaction processes (EP-1); a leading byte-order mark is accepted and `language keiro-dsl
  06` refused (EP-2); edition migration, both of its flags and the sidecar rename are
  deleted (EP-4); the Codd import stays and gets its tests back (EP-8); a rejected release
  gate stage needs a written attribution before a rerun counts (EP-8).

- The pre-implementation review round of 2026-12-09 (eight reviewers, one per child plan,
  reading the code and running nothing) found the following that crosses plans.

  No harness measured most of what the initiative changes; the details are under
  "Performance evidence" in Integration Points. Every child plan's Performance paragraph
  had rested on "no guard measures this" or "the guard passes", and each now carries a
  concrete measurement.

  The park rule in EP-5 does not remove every stream collision. `workflowStreamName` is
  `"wf:" <> name <> "-" <> id` (`keiro/src/Keiro/Workflow/Types.hs`), and both
  `mkWorkflowDefinitionName` and `mkWorkflowId` admit `-`, so name `order-fulfillment` with
  id `x` and name `order` with id `fulfillment-x` share one stream and collecting one
  hard-deletes the other's journal. Both identities are valid in 0.28.0.0; REV-21 does not
  record this. EP-5 documents it in its ADR as a known property and does not fix it.

  The health split in EP-6 would have broken the release proof, which compares the
  `/keiro/health` body exactly; EP-6 now moves the proof to `/keiro/ready`. EP-6's "exactly
  one `Host` header" rule would have refused HTTP/2 clients, whose authority Warp exposes
  only as `requestHeaderHost`; the plan now falls back to it. That was read in the local
  corpus copy of Warp, not the pinned version.

  EP-2's F4 repair was incomplete: `specIsClockFree` in `Harness.hs` keeps its own clock
  rule, so a source could pass `check` and generate a failing harness. EP-2 now shares one
  rule. This changes the generated harness only for sources refused today.

  EP-8's final gate was not at the commit that gets tagged, because the release skill's
  changelog step changes the source digest afterwards, and its changelog check would have
  gone red at the release cut and stayed red. Both are corrected in EP-8.

  One reviewer, trying to time `keiro-dsl check`, ran a wrapper under
  `dist-newstyle/benchmark-reference/` that started a cabal build in the cached reference
  checkout; it was stopped at its 120-second timeout and left no tracked change. The next
  guard run may rebuild that reference.

- Drafting EP-9 (2026-12-09) showed the collision is worse than the review stated. Journal
  appends use `AnyVersion` and `loadJournal` folds the whole stream into a map keyed by
  step name only, so two identities sharing a stream replay each other's step results while
  both run, not only at collection. More than two identities can share one stream. Timer
  ids, journal event ids, awakeable and child keys are not ambiguous. How a unique
  violation surfaces through the store was not established by reading; EP-9 M2 starts with
  a prototype. EP-9's own open decisions: one transactional migration with a five-second
  `lock_timeout` or a concurrent index build; that a rolling upgrade across `0035` is
  unsupported; whether `keiro-dsl check` should warn about hyphen-prefix names.

- EP-9 had its own review on 2026-12-10 (verdict on the draft: changes-requested; the
  index design held). As drafted it would have shipped a retry-for-ever path: the resume
  worker turns any `StoreError` into a transient failure that never consumes the crash
  budget (`keiro/src/Keiro/Workflow/Resume.hs`), so an unmapped unique violation loops. The
  named error is now mandatory, converted once around `runWorkflowWith` and
  `runChildWorkflow`, with a test that the transient counter stays at zero; for a child
  collision the error can name only the parent. The migration's lock blocks every step
  append, not only starts, so the edge must tell operators to stop workflow workers, which
  it does not today. Pairs whose step names are disjoint replay correctly today and are
  stopped anyway, so both that and the new start refusal are breaking changes EP-7 must
  list. The draft's performance acceptance could not fail (baseline spreads of 33 to 46% of
  the mean made "intervals overlap" always true, and `replay.steps-16` never runs the
  changed statement); it is now six alternating pairs with the guard's own options and a
  heap-only-update probe showing the per-step upsert gains no index write. Further open
  decisions for EP-9: whether a direct `runWorkflow` call on a marked row is refused (one
  lookup per run) or only documented, and whether active members with disjoint step names
  are stopped or only marked.

- Owner decisions the review round left open. Two were answered on 2026-12-09 and are in
  the Decision Log: the hyphen-boundary collision is fixed in this initiative (EP-9), and
  one-way parking of ids containing `:` is accepted (EP-5). Before implementation: whether
  EP-8's final milestone is release-skill step 4 or a rehearsal followed by a
  second gate at the cut; whether the other two `keiro-dsl/bench` programs
  (`process-scaling`, the codec bench) are restored or deleted. Before the plan concerned
  completes: the paired-comparison ceilings (EP-1 1.25; EP-2 10% per row and 2.5 for
  doubling; EP-3, EP-4, EP-5 and EP-8 1.10; EP-6 1.05); whether fire exceptions in the
  timer worker are swallowed or re-thrown after the batch (EP-5); whether the uncapped
  pre-admission confirmation reads are acceptable and whether the Host fallback is
  confirmed against the pinned Warp (EP-6); whether the conformance-baseline `reason`
  strings are reworded and whether the doc-example check gets a wall-time budget (EP-7).

- Implementing EP-1 and EP-2 M0 (2026-12-10). Four results matter beyond their plan.
  (1) All fourteen process diagnostic constructors that had no emitter now have one, so
  EP-3 deletes none of them; EP-1 added three codes (`ProcessBindingDuplicate`,
  `ProcessCommandBindingIncomplete`, `ProcessTimerPayloadDuplicateField`) that EP-7's
  changelog reconciliation should carry. (2) The CLI wrote diagnostics to unbuffered
  `stderr` one character at a time; restoring one warning per dispatch made `check` up to
  three times slower until the owner approved line buffering in `keiro-dsl/app/Main.hs`.
  Any plan that adds diagnostics should time the CLI, not only the validator. (3) The
  restored parser benchmark shows validation is already super-linear (`source-check`
  2.35 to 3.13 times per doubling) and workspace loading costs about 566 ms whatever the
  member count; both predate this initiative and are left for an owner follow-up. (4) The
  machine was loaded by other projects' containers throughout; EP-2 recorded its baseline
  under load and accepts at M8 on a paired back-to-back rerun, and `jitsurei-test` once
  timed out starting PostgreSQL at load 22. EP-8's gate run at the tag needs a quiet
  machine.

- Implementing EP-2 (2026-12-11). (1) BUG-24, found under M5: an enum constructor named
  `Nothing` or `Never` passes `check`, and the generated modules do not compile because
  they collide with Prelude and `Keiro.EventStream`. No child plan owns it; it needs an
  owner decision. (2) Under load, first-run benchmark pairs can read 10 to 23%
  slow and not reproduce: EP-2's first full pair had every `domain-outcomes` row above
  1.10, and four further pairs gave medians at most 1.038. Plans with paired ceilings
  (EP-5, EP-6, EP-8, EP-9) should run several alternating pairs and judge on rows over the
  ceiling in more than one pair. (3) `scripts/check-compatibility-retirement.py`
  inventories every non-6 language literal embedded in test sources, so any example that
  embeds a refused version (`7`, `x`, `06`) must update
  `docs/maintenance/pre-1.0-compatibility-retirement.json`, which EP-4 and EP-8 also
  change. (4)
  `corpus-regen` reads only tracked ledgers and `keiro-dsl-ledger.*.txt` is ignored, so a
  new corpus row is seeded by hand and its ledger added with `git add -f`; EP-8's corpus
  work should know this. (5) The scaffold report change (no `queryContractBaselineUnavailable`)
  and the `06` refusal are breaking; EP-7's changelog reconciliation should keep them under
  Breaking Changes.

- Implementing EP-5 (2026-12-11). (1) The ADR handle EP-5 named, ADR-69, was taken by
  EP-2; EP-5's decision is ADR-70. EP-9 names no ADR handle, so only EP-5 changed. (2)
  `keiro-ops-http` exposes every `keiro-ops` domain automatically, so the new `preflight`
  domain appeared as `GET /preflight/stored-data` with no HTTP change. EP-6, which edits
  the operator surface, should expect a new top-level command to change the HTTP route
  set and its domain test. (3) The unreleased `invalid_workflow_identity` lines in the
  `keiro-ops` and `keiro-ops-http` changelogs are now false. EP-5 added superseding
  entries; EP-7 rewrites the originals. (4) The pair 2 `timer-100` ratio of 1.094 sat
  under the 1.10 ceiling, and a third pair confirmed equal medians. This repeats EP-2's
  finding that single pairs under load are noisy. (5) Applying the parked classification
  in EP-9 M3: rows are parked as `suspended` with `last_error` `parked: <reason>`, and
  the classifier entry point is `storedIdentityProblem`. The preflight's category list is
  `runStoredDataPreflight`'s `findings`; adding one category means one statement, one
  count and one test row in `keiro/test/RetiredStoredDataSpec.hs`.

- Implementing EP-9 (2026-12-11). (1) `0035` and the stream-key rule extend ADR-70 rather
  than a new ADR, as EP-9 allowed. (2) `WorkflowInstanceRow`, `WorkflowGcCandidate` and
  `ResurrectOutcome` changed shape and the instance JSON gained `stream_share`; EP-7's
  reconciliation should keep these under Breaking Changes. (3) The stored-data preflight
  has two new categories, `shared-workflow-journal-stream-active` (blocking) and
  `-terminal`, following EP-5's active/terminal split. (4) EP-9's collection condition is
  planned as a parallel-restricted hashed SubPlan, so a backlog in which most rows are
  eligible runs serially: 292 against 102 ms per batch on one million rows, equal buffers
  and about 1.1× the CPU of the serial baseline. The retention-window case is unchanged.
  The owner judged it an edge case and accepted the cost with no code change (2026-12-11).
  EP-8's coverage table should list it as an accepted cost, not a pass. (5) Comparing
  buffer counts across two databases is unreliable: the free-space map placed the probe
  rows on different pages. EP-9 compared a template clone with the new column dropped, and
  wrote from one session after filler rows. Later plans that count buffers should do the
  same.


## Decision Log

- Decision: Split the work into a Phase 1 that the 0.28.0.0 tag waits on (EP-1, EP-2, EP-5,
  EP-6, EP-7, EP-8) and a Phase 2 that the 1.0 freeze waits on (EP-3, EP-4).
  Rationale: Phase 1 fixes behaviour that is wrong today; Phase 2 removes code that is
  unreachable today. Tagging with the residue is safe and freezing with it is not, so the
  removal should not delay the tag or be rushed to meet it.
  Date: 2026-12-10

- Decision: Leave REV-21's findings in the review record and have each child plan file a
  bug report only where it produces reproduction evidence, instead of filing 36 reports now.
  Rationale: the `reviews-validate` recipe's stated rule is that findings stay in the review
  until each can be filed with bug-report reproduction evidence. F1, F2 and F7 were
  reproduced during the review and EP-1 and EP-2 file them as their first step.
  Date: 2026-12-10

- Decision: Fix BUG-5 in EP-6 and leave the other open bug reports to their own plans.
  Rationale: BUG-5 is in the outbox finalize statements beside the listing statement EP-6
  already changes and the claim SQL this review read; the others are in code this
  initiative does not otherwise touch.
  Date: 2026-12-10


- Decision: Hold implementation for one review round in which each child plan is read
  against the code by a separate reviewer, and apply verified corrections before starting.
  Rationale: the owner asked for it. The plans were drafted and checked by the same
  session; an independent read found four plans that would have failed as written (EP-2,
  EP-5, EP-6, EP-8).
  Date: 2026-12-09

- Decision: "No performance regression" is an acceptance criterion of the initiative, owned
  per path by the child plan that changes the path and summed up by EP-8's final milestone;
  a passing `release-gate` is required and is not accepted as that evidence on its own.
  Rationale: the owner asked for it, and the guards compare against old pinned sources at
  1.25 and do not reach most changed paths. No ADR-58 rule, baseline or threshold changes;
  the paired comparisons are additional evidence beside the gate.
  Date: 2026-12-09

- Decision: EP-2 M0 owns restoring the `keiro-dsl` parser benchmark; no other plan adds a
  `benchmark` stanza, and the remaining two orphaned programs wait for the owner.
  Rationale: EP-2 is the plan that changes parser lookahead, it lands in Phase 1, and its
  baseline must precede every other `keiro-dsl` change. EP-1, EP-3 and EP-4 time the built
  binary instead, which needs no stanza.
  Date: 2026-12-09

- Decision: EP-8's final gate runs after release-skill steps 1 to 3, as that skill's step 4.
  Rationale: those steps edit tracked changelogs and versions, which the gate's source
  digest covers, so a gate run before them is not evidence for the tagged commit (the
  defect F34 records). The owner may instead choose a rehearsal plus a second gate.
  Date: 2026-12-09

- Decision: Fix the hyphen-boundary stream collision in this initiative, as a ninth child
  plan (EP-9) in Phase 1.
  Rationale: the owner decided it on 2026-12-09. Two identities that 0.28.0.0 accepts can
  share one journal stream and collection of one deletes the other's journal; freezing
  Language 6 and tagging with a known data-loss path is not acceptable.
  Date: 2026-12-09

- Decision: A stored workflow whose id contains `:` is parked with no un-park command. Its
  exits are `wf cancel` or finishing on 0.27.0.0 before the upgrade.
  Rationale: the owner accepted this on 2026-12-09. The preflight reports such workflows
  before the upgrade, and an un-park path would need an operator to vouch that an id is
  unambiguous, which nothing can check. EP-7 states the consequence in the edge.
  Date: 2026-12-09

- Decision: Every decision the review rounds left open takes its recommended default.
  EP-8's final gate is release-skill step 4. The paired-comparison ceilings stand as
  written in each child plan (EP-1 1.25; EP-2 10% per row and 2.5 for doubling; EP-3, EP-4,
  EP-5 and EP-8 1.10; EP-6 and EP-9 1.05). The `process-scaling` and codec benchmark
  sources stay as they are, neither restored nor deleted: `process-scaling` times
  scaffolding, which EP-3's and EP-4's paired corpus timings already cover, EP-1 reuses its
  fixture generator, and no plan changes the codec. For EP-5: fire exceptions in the timer
  worker follow the plan's default. For EP-6: the pre-admission confirmation read is
  accepted, and the `Host` fallback is confirmed against the pinned Warp before M1 lands.
  For EP-7: the conformance-baseline `reason` strings are reworded after EP-8 M2, and the
  doc-example check gets a wall-time budget once M2 has measured it. For EP-9: a direct
  `runWorkflow` on a marked row is documented and not refused, active members of a shared
  group are stopped, the migration is transactional with a five-second `lock_timeout`, a
  rolling upgrade across `0035` is unsupported, and `keiro-dsl check` gains no warning.
  Rationale: the owner said "go with your defaults" on 2026-12-10 and asked for care with
  performance regressions. Where a default had a faster and a safer-but-costlier form (the
  direct-run refusal in EP-9), the form that adds no statement to a per-step or per-run
  path was taken, and its residual risk is documented, not hidden. A child plan's entry
  that still says "owner may overturn" describes a decision that remains reversible, not
  one that is still open.
  Date: 2026-12-10


## Outcomes & Retrospective

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original vision. Before marking the MasterPlan complete,
distill durable project context from this MasterPlan and its child ExecPlans into
docs/adr/. Keep task-local execution and coordination details here.

Completed 2026-12-13. All nine child plans are complete, and both gates are closed.

**Phase 1** fixed what REV-21 found wrong in behaviour:
- process validation (EP-1);
- the parser, pretty-printer and diagnostics (EP-2);
- retired stored data, which is counted, parked and reported (EP-5);
- the outbox and HTTP findings (EP-6);
- the documentation (EP-7);
- the release gate (EP-8);
- retained-sent collection (EP-9).

This shipped as Keiro 0.28.0.0 on 2026-12-12. The release gate manifest was accepted,
the paired comparison against the previous release had 105 cases and 0 regressions,
and the GitHub release and 16 Hackage uploads were published.

**Phase 2** stabilised Language 6 for 1.0, in commits after the tag that ship in
0.29.0.0:
- EP-3 deleted the front end's predecessor machinery and made the Language 6
  capabilities a registration floor (ADR-71).
- EP-4 retired in-place ledger and edition migration and set the 20-module library
  boundary as a checked contract (ADR-72).

**Guarantees.** Every child plan stated its per-guarantee evidence: generated and ledger
bytes, fold and wire identity, refusal before write, gating, and paired performance
under the owner's ceilings. No ceiling was raised, and no baseline was re-recorded to
pass. The owner's decisions are in the Decision Logs:
- the EP-1 to EP-9 review defaults;
- one inconclusive comparison case accepted as noise;
- the EP-4 fallback.

**ADRs produced:**
- ADR-69: order-independent Language 6 meaning;
- ADR-70: retired stored data;
- ADR-71: frozen surface and capability floor;
- ADR-72: library boundary and frozen ledger contract.

The distillation pass found no further project-level decision outside these and the
amendments already made to ADR-15, ADR-16, ADR-18, ADR-19 and ADR-22.

**Follow-ups for the owner:**
- A Language 6 `guard false` is reported as unknown coverage, not provably partial
  (plan 359, Surprises).
- Six types used in supported signatures are exported only by internal modules (plan 360).
  A 1.0 boundary should re-export them or narrow those signatures.
- The release after 0.29.0.0 must turn the `--deny` retired-code notice into the
  unknown-code error.

**Lessons:**
- Paired measurement against a built baseline, rather than a recorded number, separated
  drift from regression more than once (EP-5, EP-8, EP-4).
- A saved baseline binary with a full capture made every deletion in Phase 2 cheap to
  prove byte for byte.
