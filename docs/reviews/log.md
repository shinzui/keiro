# Bundle Update Log

## 2026-12-10
* **Addition**: REV-21 requests changes before the 0.28.0.0 tag and before Language 6 is frozen, after reviewing 0.22.0.0 through 0.27.0.0 and the unreleased removal candidate: data written in current formats keeps every identity, replay and wire guarantee, but reaction processes pass `check` and `scaffold` with undeclared targets and illegal stream categories, a `target` or `rebuild-group` declaration after an aggregate does not parse, `pretty` turns one invalid source into a valid one, stored workflow identities that 0.27.0.0 accepted are skipped by resume and never collected, the HTTP mutation gate trusts the request's own `Host`, predecessor-language gating, diagnostics and ledger migration code remain in the public library, and the documentation, changelogs and upgrade edge still call Language 6 a candidate and omit most removed exports. MasterPlan 49 owns the fixes.

## 2026-10-21
* **Addition**: REV-20 requests changes before the next tag after reviewing 0.20.0.0, 0.21.0.0 and the unreleased inspection cohort: no per-event Keiro code on a hot path changed and every repository gate passes at HEAD, but the committed command benchmark guard is red at HEAD and was already red at 0.19.0.1, with append-heavy scenarios 25% to 239% slower than their August baseline, the default workflow listing scans the whole ledger per page under a withdrawn index design, the HTTP surface admits cross-site confirmed mutations and lets slow readers exhaust every permit, process-manager inspection ships only for the legacy API the 1.0 plan retires, 0.21.0.0 regenerated published-language output beyond what its edge states, and the version bump, edge and reconciled changelogs for the next release are not in the tree.

## 2026-09-20
* **Addition**: REV-19 approves replacing exactly Rei's obsolete ActionId mapped-opaque declaration with the checked v5-or-v7 nominal path after immutable old-history replay and effect-isolated process continuation pass; generic opaque support and historical readers remain.
* **Addition**: REV-18 requests changes for checked-mapping implementation retirement: clean public adoption and the required-reader negative gate pass, but every examined legacy path remains a supported authoring bridge or retained-history implementation.

## 2026-09-16
* **Addition**: REV-17 requests changes for the 0.17.0.0 release: the increment's runtime, PGMQ, and DSL changes review as correct and within approved performance guards, but `just verify` fails three ways at HEAD (store-ambiguous keiki in two tests, stale record-migration manifests, hand-edited frozen corpora), the 0.16 to 0.17 upgrade edge is missing, changelogs omit shipped and breaking surfaces, the DLQ user reference is stale, and `fifo-heads` widens the published languages.

## 2026-08-29
* **Addition**: REV-16 approves the generated Haskell edition migration after every recorded pre-current edition became fail-closed, legacy name and edition adoption composed under both flags, and recovery gained commit-pinned coverage.

## 2026-08-26
* **Addition**: REV-13 approves the keiro-dsl 0.15 package record API modernization at the pre-release commit, recording the overclaiming drift test and its repository-only dependency as follow-ups.
* **Addition**: REV-14 requests changes to the generated Haskell edition migration: ledgers without an edition row bypass the idiomatic-v2 gate and the user reference omits the new flag and refusal.
* **Addition**: REV-15 requests changes to the 0.15.0.0 release surface: misplaced keiro-test-support note, hard-coded bounds, Hackage-unresolvable changelog links, and the missing 0.14 to 0.15 upgrade edge.

## 2026-08-14
* **Addition**: REV-12 approves the commit-pinned Language 5 stability gate: Language 5 is sole stable authoring, Language 4 remains published compatibility, and all exclusive and inherited conformance surfaces pass.
* **Addition**: REV-11 approves the commit-pinned Keiro umbrella version API after the public value and package-selecting probe began deriving from Cabal-generated metadata.
* **Addition**: REV-10 approves the commit-pinned durable-workflow user contract after both current guides aligned with live constraints, opaque id hand-off, and at-least-once step semantics.
* **Addition**: REV-9 approves the commit-pinned Jitsurei durable workflow after it began publishing the allocated id, asserting signal and completion, and proving journal survival across restart.
* **Addition**: REV-8 approves the commit-pinned DSL workflow awakeable integration after generated code began returning the live allocation id and the PostgreSQL lane proved signal-to-resume behavior.
* **Addition**: REV-7 approves the commit-pinned awakeable allocation API after opaque returned ids replaced coordinate-derived authoring and legacy probes moved behind the explicit compatibility surface.
* **Addition**: REV-1 records the release-blocking ambiguity between the current opaque awakeable allocation contract and the legacy coordinate-derived helper.
* **Addition**: REV-2 records the DSL workflow generator and conformance test certifying a signal id that fresh runtime allocations reject.
* **Addition**: REV-3 records the Jitsurei workflow remaining suspended while its driver reports successful completion and durability.
* **Addition**: REV-4 records unsafe at-most-once and deterministic-id promises in the public durable-workflow contract.
* **Addition**: REV-5 records the stale public `Keiro.version` value and the test that freezes it.
* **Addition**: REV-6 records the final Language 5 stability verdict: no new blocker in its exclusive surfaces, but registry promotion remains blocked by the unresolved workflow awakeable generator defect in REV-2.
