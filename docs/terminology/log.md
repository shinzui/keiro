# Keiro Terminology Log

## 2026-12-21
* **Update**: [conformance record](conformance-record.md) names the module that refuses the retired file and says 0.27.0.0 migrates it, replacing an anchor to a module removed after 0.28.0.0 (plan 367).

## 2026-12-13
* **Update**: [scaffold record](scaffold-record.md) says scaffold refuses a tree with the deprecated name and that 0.27.0.0 migrates it, replacing the removed `--apply-name-migrations` route (plan 360).

## 2026-10-02
* **Update**: Rewrite all 64 definitions and explanations with short technical sentences. Preserve term identifiers, aliases, relationships, source anchors, and deprecated replacements. Adopt an ASD-STE100 Issue 9 writing policy; official dictionary and grammar review remain pending.

## 2026-09-19
* **Addition**: Add TERM-28 through TERM-64 for the terminology audit gaps, with plain-language definitions, guide links, and term relationships. Categorize all 64 entries using profile-supported tags and group the index by topic.
* **Update**: Rewrite all 27 term definitions for developers familiar with event sourcing, explain Keiro-specific distinctions with examples, link to implementation guides, and clarify replay, deduplication, and outbox guarantees.
* **Addition**: Seed the catalog with 27 terms covering the event-sourcing core, the read side, coordination, durable workflows, integration delivery, and keiro-dsl sidecars; retire `scaffold record` and `conformance record` in favour of their ledger names, and mark `decider` and `scaffold manifest` as discouraged wording (IR-41).
