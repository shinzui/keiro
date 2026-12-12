---
okf_version: "0.2"
---

# Subdirectories

- [schemas/](schemas/index.md)

# Explanation

- [Codecs And Event Evolution](codecs-and-event-evolution.md) - Explain event tags, schema versions, upcasters, codec authority, and decode failures.
- [Command Cycle](command-cycle.md) - Explain command hydration, decisions, optimistic concurrency, retries, idempotency, and inline SQL.
- [Core Concepts](core-concepts.md) - Introduce streams, codecs, commands, projections, process managers, and timers.
- [Integration Events](integration-events.md) - Explain domain and integration events and the public cross-context envelope.
- [Migration Ownership](migration-ownership.md) - Explain framework and application migration ownership, ledgers, roles, and operator checks.
- [Process Managers And Timers](process-managers-and-timers.md) - Explain event-sourced coordination, deterministic command IDs, and durable timer workers.
- [Replayability Safety](replay-safety.md) - Explain the replay-safety guarantee, its limits, and the ValidatedEventStream boundary.

# Guide

- [Adopting Mapped Consumer Surfaces](mapped-consumer-adoption.md) - Adopt mapped declaration surfaces through the stable rollout gate.

# Navigation

- [Keiro User Guide](README.md) - Route readers through Keiro concepts, adoption guidance, operational documentation, and API reference.

# Reference

- [API Reference](api-reference.md) - Map Keiro's public modules and their user-facing interfaces.
- [Durable Workflows](durable-workflows.md) - Reference named steps, durable waits, awakeables, child workflows, resume workers, and journal snapshots.
- [Idempotent Inbox](inbox.md) - Reference inbox deduplication policies and transactional handler semantics.
- [Keiro DSL Aggregates](keiro-dsl-aggregates.md) - Write Keiro DSL aggregate expressions, registers, commands, events, transitions, outcomes, projections, and snapshots.
- [Keiro DSL Command Reference](keiro-dsl-cli.md) - Run the keiro-dsl new, parse, pretty, check, inspect, topology, behavior-obligations, scaffold, and diff commands.
- [Keiro DSL Integration Contracts](keiro-dsl-integration.md) - Declare Keiro DSL public contracts, Kafka intakes, emits, and outbox publishers.
- [Keiro DSL Processes and Routers](keiro-dsl-processes-and-routers.md) - Declare Keiro DSL process managers, reactions, timers, and custom or declarative routers.
- [Keiro DSL Queues and Read Models](keiro-dsl-queues-and-read-models.md) - Declare Keiro DSL work queues, read-model-driven dispatch, read models, projection catalogs, and external reads.
- [Keiro DSL Reference](keiro-dsl-reference.md) - Introduce the Keiro DSL and its file kinds, define the Language 6 source structure, and list every top-level declaration with its clauses, defaults, and a checked example.
- [Keiro DSL Service Topology](keiro-dsl-service-topology.md) - Read and keep fresh the versioned keiro-dsl service topology document, its node kinds, relations, encoding and compatibility policy.
- [Keiro DSL Types and Mappings](keiro-dsl-types-and-mappings.md) - Declare Keiro DSL IDs, enums, rules, direct types, and consumer-owned nominal, structural, refined, and opaque mappings.
- [Keiro DSL Validation and Evolution](keiro-dsl-validation-and-evolution.md) - Understand Keiro DSL validation layers and language gates, evolve deployed specifications safely, and review the authoring checklist.
- [Keiro DSL Workflows and Operations](keiro-dsl-workflows-and-operations.md) - Declare Keiro DSL durable workflows and command, query, signal, and workflow-run operations.
- [Keiro DSL Workspaces and Generated Code](keiro-dsl-workspaces-and-generated-code.md) - Compose Keiro DSL services from workspaces and understand generated, create-once, and sidecar file ownership.
- [Durable Outbox](outbox.md) - Reference durable outgoing integration handoff, ordering, dead letters, and publishing.
- [Production Status](production-status.md) - State Keiro's production maturity, supported adoption posture, and intentionally deferred work.
- [Read Models And Projections](read-models-and-projections.md) - Reference projection catalogs, delivery modes, query freshness, and rebuild lifecycles.
- [Keiro Roadmap](roadmap.md) - Track the current capability baseline, remaining runtime work, adoption boundaries, and pre-1.0 language stability.
- [Snapshots](snapshots.md) - Reference advisory snapshots, fold versions, hydration behavior, and operations.
- [Work Queues](work-queues.md) - Reference typed PGMQ jobs, workers, retries, FIFO groups, and dead-letter operations.

# Runbook

- [Dead Letters And Replay](dead-letters.md) - Inspect and replay dispatch and subscription dead letters safely and idempotently.
- [Deploy Ordering](deploy-ordering.md) - Choose safe rollout order for codecs, jobs, timers, integration messages, and workflows.
- [Database Migrations](migrations.md) - Install, upgrade, and verify Keiro framework database migrations.
- [Operations](operations.md) - Deploy and operate Keiro applications, workers, rebuilds, retries, and production checks.
- [Upgrading To The Keiro Schema](upgrading-to-the-keiro-schema.md) - Upgrade an existing database to the Keiro schema while preserving migration history.

# Tutorial

- [Getting Started](getting-started.md) - Build a first Keiro integration from database setup through a command path.
