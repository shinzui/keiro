---
id: 51
slug: expand-the-optional-buck2-workflow-for-keiro-development
title: "Expand the optional Buck2 workflow for Keiro development"
kind: master-plan
created_at: 2026-12-28T01:08:28Z
intention: "intention_01max31czdeg7a4pehxqf0939j"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-28T01:08:28Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:46:19Z
      verdict: "changes-requested"
      note: "Specify shared input identity, proof execution evidence and per-path adoption criteria."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T04:51:08Z
      mode: "update"
      note: "Prioritize costly proofs and define shared checks for current inputs, parity and total time."
---

# Expand the optional Buck2 workflow for Keiro development

This MasterPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Vision & Scope

Make it possible to build the work in the editor incrementally with Buck2, run selected
generated tests and mutation proofs, and see why a change affects a target. Evaluate optimized
benchmark builds separately from the cost of executing workloads. Developers without Buck2
retain every Cabal command, including the workflows in
[MasterPlan 50](50-accelerate-performance-feedback-while-preserving-release-evidence.md).

In the [five-suite pilot](../conformance/build-reuse-and-buck2-results.md), a warm run took
14.7 seconds in Cabal and 1.5 seconds in Buck2. Editing a runtime comment took 21.0 versus 5.7
seconds. The version restamp took 48.1 versus 46.0 seconds. Repeat with real edits, include
synchronization and regeneration, and report bootstrap separately. Seek at least 25% faster
median end-to-end incremental runs with no more than 10% local-cold regression for each
recommended path. Apply both tests per scenario against the fastest correct Cabal path on the
same inputs and CPU budget. Report cold setup, repeat cost and the number of edits needed to
recover the extra setup time. Publish exceptions and retain Cabal when equivalence or benefit
fails.


## Decomposition Strategy

[ADR-67](../adr/0067-conformance-build-state-lives-in-locked-configuration-keyed-workspaces-and-buck2-stays-an-optional-pilot.md)
gives Cabal ownership of package definitions, dependency resolution and release builds. Buck2
can reuse compiled work, but every assertion must execute.
[ADR-58](../adr/0058-benchmark-release-gates-require-isolated-fixed-workloads-and-attributed-baselines.md)
protects benchmark measurement identity and isolation. Generating targets in the authored tree
would introduce local paths and conflicting ownership. A detached snapshot of HEAD alone would
miss uncommitted changes.

[ADR-19](../adr/0019-generated-haskell-has-an-explicit-edition-and-local-extension-contract.md)
requires explicit generated language and extension settings. First isolate and verify a mirror
of current inputs. Benchmark linking and DSL mutation execution are separate experiments with
different consumers and failure modes. The final graph consumer explains which components are
affected. It cannot distinguish workloads inside one executable. All tooling is opt-in.
Exclude changing `just verify`, publishing packages, uploading remote cache entries or filing
upstream issues as part of this work.


## Exec-Plan Registry

| # | Title | Path | Hard Deps | Soft Deps | Status |
|---|---|---|---|---|---|
| EP-1 | Build current edits in a verified Buck2 workspace | [Plan 379](../plans/379-build-current-edits-in-a-verified-buck2-workspace.md) | None | None | Not Started |
| EP-2 | Compare optimized Keiro benchmark builds with Buck2 and Cabal | [Plan 380](../plans/380-compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal.md) | EP-1 | None | Not Started |
| EP-3 | Reuse Buck2 builds for DSL conformance and mutation proofs | [Plan 381](../plans/381-reuse-buck2-builds-for-dsl-conformance-and-mutation-proofs.md) | EP-1 | None | Not Started |
| EP-4 | Explain affected development targets with the Buck2 graph | [Plan 382](../plans/382-explain-affected-development-targets-with-the-buck2-graph.md) | EP-1 | EP-2, EP-3 | Not Started |


## Dependency Graph

EP-1 supplies the complete locked workspace, source manifest, generation and contract checks.
EP-2, EP-3 and EP-4 can then run independently in their own namespaces. When working
serially, try EP-3's initial-hole proof first, then EP-2's workflow build and EP-4's
explanation. Use these checks to decide which variants merit further work. EP-4 can begin with the
existing five components, consuming EP-2 and EP-3 labels when available. Before closing, test
all three consumers with the same runtime edit and the same change to an embedded file.
Measure timings sequentially on a quiet machine. Count a speedup only when fresh
assertion counts and outcomes match Cabal and the proof restores its inputs. If an
adapter cannot preserve behavior, report that path as unsupported, test its Cabal
fallback and stop expanding it. A failed proof must remain visible.


## Integration Points

EP-1 owns `tools/buck2-conformance/dependencies.json`, bootstrap, shared helpers in
`scripts/run-buck2-conformance.py`, the workspace interface, target registry, build reports
and top-level Justfile recipe. EP-1 defines the common comparison protocol, source manifest
and lock order. EP-3 owns proof scenarios in `scripts/measure-conformance.py`. EP-2 registers
the benchmark target and verifies the optimized executable. EP-3 registers proof targets and
owns mutation adapters. EP-4 consumes the registry and owns graph queries and explanations.
Each adds its own examples to `tools/buck2-conformance/README.md`. Keep generated files,
absolute paths and raw logs under ignored `dist-conformance/`. EP-1 checks one changed fixture
through a real build and test before opening additional targets. All consumers register by
package, component kind, name and configuration. EP-4 must distinguish buildable labels from
executable checks.

EP-2, [Plan 374](../plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md)
and [Plan 375](../plans/375-compare-development-workloads-with-calibrated-local-references.md)
share a development-only descriptor for a verified executable and its inputs. Plan 374 owns
the format and validation in the development runner. EP-2 owns the Buck2 producer and must
prove the pinned reference separately. Acquire the release workspace lock once before any
benchmark mirror locks, then take mirror locks in stable path order. EP-4 and
[Plan 376](../plans/376-select-performance-families-from-changed-files.md) share optional
affected-family suggestions. Plan 376 owns the format. The first side to land supplies
`scripts/dev_changes.py`, a Git reader with no Buck2 dependency. EP-4 reuses it and checks
EP-1's build manifest independently. If the other initiative is absent, use a contract test
and a standalone invocation. The later implementer must exercise the actual connection and its
fallback. The two initiatives can finish their independent work in either order.

When implementing, distill supported configurations, parity rules, cache limits and the
evidence for keeping or expanding the pilot into ADR-67. Keep the registry and
`mori/agent-plans.dhall` aligned. The developer tools must remain removable without changing
package contents or release identity rules.


## Progress

Reviewed. EP-1 is ready independently of MasterPlan 50. All three consumers await
the verified workspace. Final acceptance requires
matched Cabal comparisons, an edit visible end to end, restored mutation proofs, conservative
selection and a working Cabal path with the pilot absent.


## Surprises & Discoveries

[ADR-67](../adr/0067-conformance-build-state-lives-in-locked-configuration-keyed-workspaces-and-buck2-stays-an-optional-pilot.md)
puts the original five suites below 1% of verification time and records about 900 seconds of
initial dependency work. The
[previous measurements](../conformance/build-reuse-and-buck2-results.md) put initial-hole at
125.2 seconds and mapped-register at 128.2 seconds. Recheck their compilation share before
generalizing the pilot's gains.


## Decision Log

2026-12-27 — Judge adoption per developer operation. Include synchronization,
regeneration and test execution in every comparison. Treat a faster build with stale,
missing or different assertions as a failed experiment.

2026-12-27 — Require a shared verified workspace before expanding the pilot. A fast run
against stale HEAD or an unoptimized executable would mislead feature developers. Measure
shared build caching only where the toolchain can be reproduced.


## Outcomes & Retrospective


Revision 2026-12-27 — Prioritize costly proofs and define shared checks for current inputs,
parity and total time.
