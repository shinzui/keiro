---
type: Architecture Decision Record
title: Service conformance packages import one runtime-owned facade
description: A configured Keiro service generates at most one local conformance package whose runner imports one generated facade from an explicitly named runtime package while create-once expectations remain application-owned.
timestamp: 2026-12-31T05:56:52Z
docId: ADR-20
status: Accepted
date: 2026-08-03
---

# 20. Service conformance packages import one runtime-owned facade

Date: 2026-08-03

Status: Accepted


## Context

`keiro-dsl scaffold` emits node-level conformance harnesses and a text build
manifest, but a consumer still has to assemble those harnesses into a Cabal test
component and maintain that component as the checked service graph changes. A
workspace may contain several member files and many aggregates, read models,
processes, routers, and workflows, so using a member or node as the package
boundary would multiply runners that all describe parts of one service.

The runtime modules cannot simply move into a generated test package. Hand-owned
Hole modules and application types are compiled by the consumer's runtime
library and are imported by generated runtime modules. Moving their harnesses
across that boundary while importing application code can create a package cycle
or force every generated internal module into the consumer's public API.

The workspace service name also cannot identify the runtime Cabal package. A
service such as `mori` may be implemented by a package such as `mori-core`.
Searching nearby Cabal files or deriving a package name from the service would
make generated output depend on incidental filesystem layout and can select a
package that does not exist.


## Decision

An explicitly configured Keiro service produces at most one local conformance
package. A workspace uses its manifest `service` value as the package identity;
a standalone `.keiro` file uses its existing checked context as the one-file
service identity. Workspace members and semantic nodes never create additional
packages.

The consumer's service runtime and the generated conformance package remain
distinct Cabal packages. Per-node harness implementations stay compiled in the
runtime package beside the generated and hand-owned modules they exercise.
Keiro generates one service-level conformance facade in that runtime package.
The generated conformance runner imports only this facade, so a consumer exposes
one stable generated module without making every per-node implementation module
part of its public API.

The runtime package name is explicit build metadata. A workspace may persist it
with an optional `runtime-package <cabal-name>` clause, and `scaffold` may supply
or override it with `--runtime-package`. Keiro validates the value as a Cabal
package name and never infers it from the service, directory, or nearby Cabal
files. The CLI value has precedence over the workspace value.

Package generation is additive and opt-in for the current language-4 release.
When no effective runtime package is configured, single-file and workspace
scaffold modules, manifests, records, and reports remain unchanged. Configuring
a runtime package adds the facade and the service package under deterministic
service-keyed paths.

The generated package contains its runner and a create-once service expectations
module. Aggregate assertions and read-model derivation checks are self-checking
and need no copied baseline. Process, router, workflow and mapped-surface
facts are compared with the application-owned expectations module. Scaffold
creates that module once. Neither scaffold nor either runner mode can update it.

**Amendment (2026-12-31).** [Plan 383](../plans/383-review-and-accept-conformance-fact-changes-without-hand-editing-the-baseline.md)
preserves exact per-path keys and ordered values across upgrades. Only the
failure report groups shared consequences by declaration. It retains consumer,
path and operation changes, with exact evidence for unexplained differences.

After review, `keiro-dsl accept-conformance` is the sole explicit exception to
create-once ownership. It accepts all current facts of one checked service
using the same inventory as first adoption. It checks the service ledger,
runtime package, facade and generated fact sources, then edits only the
existing literal list. Ambiguous or unsafe edits require manual review.
Equal facts cause no write. Executable assertions, witnesses, generated
sources and ledgers remain outside the edit.

Mapped declaration laws are another self-checking source, but their owner is the
service rather than any aggregate. Whenever the checked mapped inventory is
non-empty, scaffolding emits one context `StructuralConformance` module whether
or not a runnable package is enabled. The facade reserves one deterministic
alias for that module, imports it exactly once, and prefixes its results with
`structural/`. Aggregate harness imports and checks remain limited to their
checked mapped closure. Declaration-law results are executable checks, never
entries in the create-once facts baseline.

That aggregate closure is defined only by mapped command fields, private-event
fields, and registers in the current checked graph. Queue payloads, public
contracts, read-model query schemas, and aggregate-owned projections are not
inferred as consumers. Adding a future mapped root is a language change that
must extend the checked semantic-impact fold, harness selection, reporting, and
service conformance before the release can claim locality. A release adopting
this ownership split must regenerate its committed corpus, reconcile generated
module inventories, compile the runtime facade, and execute the generated
service conformance package; a smaller diff is not evidence if those gates are
absent.

The existing `keiro-dsl-manifest.*.txt` remains the authoritative runtime build
inventory and compatibility artifact. A runnable conformance package removes
the need to translate that manifest into a hand-written runner; it does not
remove the runtime library's obligation to compile generated modules and their
dependencies.

> **Amendment (2026-08-05).** The generated build inventory was renamed by
> [ADR 0022](0022-generated-sidecars-use-role-bearing-names-and-forward-compatible-ledgers.md).
> Read every `keiro-dsl-manifest.*` reference above as the role-bearing
> `keiro-dsl-cabal-fragment.context.<context>.<ext>` or
> `keiro-dsl-cabal-fragment.workspace.<service>.<ext>` file, which now holds the
> authority this record assigns to the manifest. The decision itself is
> unchanged: exactly one generated artifact is the authoritative build
> inventory, and the conformance package consumes rather than restates it.

> **Amendment (2026-11-18).** The facade has a second, opt-in action,
> `runServiceBehaviorChecks :: IO [(String, Bool)]`. It evaluates the full
> `behaviorCoverageReport` of every aggregate that has a generated
> `BehaviorContract`, using the aggregate's create-once `BehaviorHoles` witnesses,
> and returns one row per offending key, one per failed witness, and one summary
> row per aggregate from the contract's `behaviorConformanceRows`. The generated
> runner calls it only under `--behavior-complete`. The default run neither calls
> it nor changes any line it prints, so a green default still means what it meant
> before: the generated checks, the hole-owned initial-edge witnesses, and the
> accepted facts. The action stays on this one facade. Per-aggregate contract and
> witness modules remain under `other-modules`, and the runner still imports only
> the facade. A full report therefore never requires a consumer to widen its
> public API. The full mode uses the established `behaviorConformancePassed`
> policy, so correct but unverified evidence passes; a stricter policy remains a
> hand-written runner choice. See
> [ExecPlan 337](../plans/337-gate-all-behavior-witnesses-through-generated-service-conformance.md).

All package planning participates in the existing detection-before-write
scaffold boundary. Runtime and package preflights must both succeed before
either writer changes bytes. Generated package files require recognized Keiro
provenance to overwrite, the expectations module is create-once, stale files are
reported without deletion, and workspace-versus-standalone service keys retain
distinct history slots.


## Consequences

- Adding, removing, or moving workspace members and nodes changes one facade and
  one runner's evidence without changing the number of conformance packages.
- A consumer must deliberately expose one generated facade from its runtime
  library and add a stable project glob for generated package Cabal files.
- Existing unconfigured consumers retain byte-for-byte scaffold compatibility.
- Runtime package renames require an explicit workspace or CLI update and are
  visible in generated package provenance rather than silently rediscovered.
- Process, router, workflow and mapped-surface expectation changes require
  explicit application review and acceptance.
- A mapped declaration change updates one context conformance module and only
  the aggregate harnesses whose checked use closure reaches that declaration.
- Locality claims are limited to mapped roots represented by the checked graph;
  adding a root without extending generation, reporting, and executable
  conformance is a release-blocking omission.
- The text build manifest remains necessary when generated runtime modules or
  their dependencies change.
- An application that requires every declared behavior witness opts in with
  one runner flag instead of exposing private aggregate modules to a
  hand-written runner. The default gate is deliberately not that policy.


## Alternatives considered

**One package per member or node.** Rejected because members and nodes are
ownership units inside one checked service graph, not independent service
identities. The package count would churn as authors reorganized a service.

**Compile every runtime module in the conformance package.** Rejected because
generated modules depend on hand-owned application code and moving that closure
can create package cycles or duplicate the consumer's runtime build.

**Import every harness directly from the generated runner.** Rejected because
the runtime package would have to expose a growing set of internal modules and
the runner would become another hand-maintained inventory.

**Infer the runtime package.** Rejected because service and Cabal package names
need not match, and filesystem discovery would make output nondeterministic and
can choose incorrectly.

**Regenerate expected facts on every scaffold.** Rejected because comparing a
generated actual value with a generated expected value proves nothing and hides
behavior changes that require application review.

**Replace the text build manifest.** Rejected because the generated package
does not compile the runtime module closure; the runtime library still needs an
inventory of generated modules, dependencies, and Haskell compilation defaults.


## Related decisions

- [ADR 0014](0014-service-workspaces-compose-single-owner-members-under-one-manifest-identity.md)
  defines the workspace service as the durable whole-service identity and a
  standalone input as a one-member workspace.
- [ADR 0015](0015-workspace-scaffold-history-is-workspace-keyed-with-attributable-adoption.md)
  defines service-keyed history, detection-before-write atomicity, generated
  provenance, create-once ownership, and non-destructive stale handling.
- [ADR 0017](0017-aggregate-transitions-have-explicit-generated-or-hole-behavior-ownership.md)
  establishes the generated-versus-Hole ownership boundary that expectations
  preserve.
- [ADR 0019](0019-generated-haskell-has-an-explicit-edition-and-local-extension-contract.md)
  defines the GHC2024 plus `OverloadedStrings` baseline used by the facade and
  generated package.
- [ExecPlan 188](../plans/188-generate-one-runnable-conformance-package-per-keiro-dsl-service.md)
  implements this decision.
- [ExecPlan 337](../plans/337-gate-all-behavior-witnesses-through-generated-service-conformance.md)
  adds the opt-in full behavior-witness action and runner flag.
