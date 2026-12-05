---
type: Guide
title: Migrate to Keiro Language 6 before 1.0
description: Update Keiro source and runtime APIs during deprecation and prepare stored data for the later compatibility cutoff.
docId: DOC-33
tags: [keiro, dsl, language-6, migration]
generated:
  by: openai-codex/gpt-6.2-sol
  at: 2026-12-05T04:13:00Z
timestamp: 2026-12-05T04:13:00Z
---

# Migrate to Keiro Language 6 before 1.0

The planned deprecation release, 0.27.0.0 (D), makes Language 6 stable.
Languages 1–5 and source without a language declaration still run in D.
`keiro-dsl check` emits `DeprecatedLanguageVersion` for those inputs. The
later breaking release (R, targeted for 0.28.0.0) ends their execution and
support for the retired data formats below.

## Migrate source and generated code on D

Check each input or workspace with D. Update each member, including members
that supply only types or contracts. Compile the generated modules and the
application-owned Holes, and run the service tests after regeneration.

```bash
keiro-dsl check service.keiro-workspace
keiro-dsl diff --since <before-migration> service.keiro-workspace
keiro-dsl check service.keiro-workspace --min-language 6 --deny DeprecatedLanguageVersion
keiro-dsl scaffold service.keiro-workspace --out <existing-generated-root>
```

A Language 5 declaration edit can suffice for a source that already uses
current forms. Review check and diff output before treating the edit as a
source-only change. Languages 1–4 and unversioned sources require reviewing
the grammar, generated APIs and reported replay impact across the intervening
contracts. Language 6 requires `reactions` for each process and a `group =`
clause for each read model. Declare catalog targets, a rebuild group and
projection ownership, then derive your read-model query policy from that
catalog. Use D to reconcile old scaffold or workspace ledgers. Record Hole
hashes before and after regeneration, and verify the second scaffold is
idempotent.

## Move hand-written code to current APIs

- Construct read models through `ReadModelBlueprint` and its checked builders.
  Choose `QueryCursorAuthority` and `QueryFreshness`. Use
  `runQueryWithFreshness` and use a concrete position for `WaitForPosition`.
- Register projection catalogs and use `beginGroupRebuild` and
  `finishGroupRebuild` for rebuilds.
- Use `enqueueProducerEventTx` for replay-safe producer identity.
  Use `freshIntegrationEvent` for intentionally fresh envelopes.
  Record projection distance with `recordProjectionGlobalPositionDistance`.
- Construct workflow identities with `mkWorkflowName` and `mkWorkflowId`.
  Hand-written positional managers can continue using
  `runProcessManagerOnce` and `runProcessManagerWorker`. Generated DSL
  managers use reactions and target-keyed dispatch.

## Decide how each environment will adopt R

R supports a fresh environment on the current contract or an application-owned
migration or rebuild into that contract. Inventory events, snapshots,
projections, queue archives and pending jobs, timers, process fan-out, workflow
generations and operator replay sources separately. Finish, migrate, rebuild,
or isolate unsupported work under D before routing it to R. Include old
payloads that could reappear through retry, redrive or operator replay.

The planned cutoff covers pre-UTF-8 deterministic IDs, the router's former
positional identity probe, deterministic generation-0 awakeable adoption,
gen-less sleep payloads, raw child successes, unmanaged projection registration
and obsolete ledger defaults. The current generation-0 workflow stream and
sleep timer identities remain supported, as do the current UTF-8 positional
manager identity, target-keyed router/reaction identity, and current codec
admission forms such as `keiro-calendar-day-v1`, `keiro-text-set-v1`,
`keiro-base16-bytes-v1` and `keiro-typeid-v5-or-v7-v1`.

Keep the published D package set and its matching `keiro-dsl-0.27.0.0` Git tag
once released. From that tag, `nix develop -c cabal build all` builds the
matching source tree. Keep D isolated with old data until the application's
adoption rehearsal passes. Record source and API readiness separately from the
disposition of stored and in-flight work. Check the release notes for the
published cutoff before scheduling an R rollout.
