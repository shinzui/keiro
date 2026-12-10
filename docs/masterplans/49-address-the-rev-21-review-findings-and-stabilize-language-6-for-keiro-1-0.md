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
ever. Stored identities whose text cannot collide with another workflow's stream or timer
ids keep running; the ambiguous ones (an id containing `:` or ending in `#` and digits) are
parked with a reason, because trusting them could let one workflow's collection delete
another's journal. A browser page whose name was rebound to the loopback address cannot run a confirmed
mutation or read operational data. A reader of the README, the user reference, the authoring
skill, the changelogs and the 0.27.0.0 to 0.28.0.0 edge is told the same thing the code
does. And the release gate evidence for 0.28.0.0 is recorded at the commit that is tagged.

Included: every finding in REV-21 that requests a change. Excluded: the release cut itself
(tags, Hackage uploads, the GitHub release), which follows `agents/skills/release/SKILL.md`
after Phase 1 below; new language features; the open bug reports BUG-3, BUG-4, BUG-6 to
BUG-9 and BUG-13, which keep their own fix plans, except BUG-5, which EP-6 fixes because it
sits in the outbox statements this initiative already reviews; and performance work, which
REV-21 did not measure. Declaring 1.0.0.0 is a separate decision the owner takes after this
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

Phase 1 is what the 0.28.0.0 tag waits on: EP-1, EP-2, EP-5, EP-6, EP-7 and EP-8. Phase 2 is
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
| 1 | Validate every reference and safety rule in reaction processes | docs/plans/357-validate-every-reference-and-safety-rule-in-reaction-processes.md | None | None | Not Started |
| 2 | Make the Language 6 parser order-independent and its pretty-printer and diagnostics exact | docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md | None | None | Not Started |
| 3 | Remove unreachable predecessor-language machinery from the keiro-dsl front end | docs/plans/359-remove-unreachable-predecessor-language-machinery-from-the-keiro-dsl-front-end.md | EP-1, EP-2 | None | Not Started |
| 4 | Retire predecessor ledger and edition migration paths and set the keiro-dsl 1.0 library boundary | docs/plans/360-retire-predecessor-ledger-and-edition-migration-paths-and-set-the-keiro-dsl-1-0-library-boundary.md | None | EP-3 | Not Started |
| 5 | Make retired workflow identities and data formats visible and recoverable across the 0.28 upgrade | docs/plans/361-make-retired-workflow-identities-and-data-formats-visible-and-recoverable-across-the-0-28-upgrade.md | None | None | Not Started |
| 6 | Close the remaining HTTP and operator-surface hazards and document the outbox migration lock | docs/plans/362-close-the-remaining-http-and-operator-surface-hazards-and-document-the-outbox-migration-lock.md | None | None | Not Started |
| 7 | Reconcile the documentation, changelogs and upgrade edge with Language 6 as the only language | docs/plans/363-reconcile-the-documentation-changelogs-and-upgrade-edge-with-language-6-as-the-only-language.md | Final milestone: EP-1, EP-2, EP-5, EP-6 Complete | EP-3, EP-4, EP-8 | Not Started |
| 8 | Restore the evidence behind the release gates before the 0.28.0.0 tag | docs/plans/364-restore-the-evidence-behind-the-release-gates-before-the-0-28-0-0-tag.md | Final milestone (gate run at the tag commit): EP-1, EP-2, EP-5, EP-6, EP-7 Complete | None | Not Started |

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

EP-4 has no hard dependency. It soft-depends on EP-3 because both shrink the public surface
and the ADR that records the library boundary reads better written once; if EP-4 runs
first it records its own half and EP-3 appends.

EP-7's early milestones (the candidate wording, the rejected syntax examples, the stale
version statements, the tracking records) depend on nothing and should start at once. Its
final milestone, the changelog and edge reconciliation, hard-depends on EP-1, EP-2, EP-5
and EP-6 being Complete, because each of those adds entries the reconciliation must check
against the code, and EP-5 defines the preflight the edge must document. It soft-depends on
EP-8 for the mechanical changelog check, which it should use if it exists.

EP-8's early milestones (Codd tests, gate repairs, the changelog check) depend on nothing.
Its final milestone, the accepted release gate at the commit to be tagged, hard-depends on
every Phase 1 plan being Complete, because a gate run before the last behaviour change is
the defect F34 records.

Suggested order for one contributor: EP-1, EP-2, EP-5, EP-6, EP-8 early milestones, EP-7,
EP-8 final milestone, then the release cut, then EP-3 and EP-4.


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
`domain-outcomes` and no silent transition, which no fixture has today. EP-3 and EP-4 must
change no generated byte. Each plan proves this with the corpus policy gates.

The stored-data preflight. EP-5 owns its definition (the SQL and the `keiro-ops` command).
EP-7 documents it in the edge and the migration guide and must quote EP-5's queries rather
than restate them. EP-6 does not add a second preflight; its outbox migration guidance goes
in the same edge section.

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

`scripts/check-doc-keiro-examples.py`. EP-7 writes it; EP-8 wires it into a gate.
`scripts/check-changelog-exports.py`. EP-8 writes it and wires it into `release-static`
only in its final milestone, after EP-7's reconciliation, because it fails on today's tree.

Document handles. EP-1 and EP-2 file bug reports, and EP-2, EP-3, EP-4 and EP-5 each
write an ADR. A handle number written in a child plan (for example BUG-20 or ADR-69) is the
number expected when the plan was drafted; the plan that lands first takes the next free
handle from `okf id next`, and later plans take what follows. No plan may assume another's
number.

Decisions that should become ADRs are listed at the end of Decomposition Strategy.


## Progress

REV-21 is recorded and all eight child plans are drafted. No child plan has started. Two
cross-plan gates are not represented by a single child:

- [ ] Phase 1 gate: `nix develop -c just verify` and `nix develop -c just release-gate`
  pass at one commit that contains EP-1, EP-2, EP-5, EP-6, EP-7 and EP-8, and the manifest
  is committed (owned by EP-8's final milestone).
- [ ] Phase 2 gate: after EP-3 and EP-4, the Language 6 corpus scaffolds to byte-identical
  output and ledgers, and the frozen-surface ADRs are accepted.


## Surprises & Discoveries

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


## Outcomes & Retrospective

Summarize outcomes, gaps, and lessons learned at major milestones or at completion.
Compare the result against the original vision. Before marking the MasterPlan complete,
distill durable project context from this MasterPlan and its child ExecPlans into
docs/adr/. Keep task-local execution and coordination details here.

(To be filled during and after implementation.)
