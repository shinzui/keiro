---
type: Improvement Request
title: Declare an intake whose topics and event types are bound at run time
description: >-
  A keiro-dsl intake names one contract, one literal topic and a fixed list of accepted
  events, so a consumer that learns its topics and event types from data at run time cannot
  declare its inbox policy in the checked workspace and must keep that policy by hand.
timestamp: 2026-12-16T06:26:29Z
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-16T06:26:29Z
requestId: IR-72
status: proposed
origin: mori://shinzui/kawa
relatedPlans:
  - mori://shinzui/kawa/plans/38-bind-kafka-topics-to-sources-as-data-and-remove-the-compiled-in-first-party-producers
  - mori://shinzui/kawa/plans/33-drive-kawa-intake-and-publication-from-checked-integration-contracts
acceptanceCriteria:
  - id: AC-1
    statement: >-
      An intake can be declared without a literal topic or a closed accepted-event list, while
      still declaring its header bindings, dedupe key and policy, idempotence table, success
      persistence and per-outcome dispositions.
    verification: >-
      A workspace fixture with such an intake passes `keiro-dsl check --min-language <n>
      --deny-warnings`, and scaffolding generates the same dedupe, persistence and disposition
      values a literal-topic intake with identical clauses generates.
  - id: AC-2
    statement: >-
      The exported topology records that the intake's subscriptions are supplied at run time
      and names no placeholder topic.
    verification: >-
      The fixture's `keiro-dsl topology` output contains the intake with a run-time topic marker
      and no topic node invented for it; `topology --check` passes.
  - id: AC-3
    statement: >-
      `keiro-dsl diff` classifies a change between a literal-topic intake and a run-time intake
      with the same dedupe identity as replay-neutral for retained inbox rows, and still
      reports a change to the dedupe key or policy.
    verification: >-
      Diff fixtures from a literal intake to a run-time intake with unchanged dedupe clauses
      report no `DedupeIdentityChanged`; a control that changes the dedupe policy reports it.
reviews:
  - kind: model
    reviewer: claude-code
    reviewed_at: 2026-12-16T06:26:29Z
    document_timestamp: 2026-12-16T06:26:29Z
    scope: technical-accuracy
    outcome: approved
    provider: anthropic
    model: claude-opus-5-5
    effort: unspecified
    context: >-
      Author review against Kawa's removed contract and intake, its keiro-dsl 0.26.0.0 diff
      report and the hand-written inbox policy, and a search of Keiro master for an existing
      run-time intake declaration.
---

# Declare an intake whose topics and event types are bound at run time

**Authored by:** Kawa (`mori://shinzui/kawa`) while implementing
`mori://shinzui/kawa/plans/38-bind-kafka-topics-to-sources-as-data-and-remove-the-compiled-in-first-party-producers`.
**Addressed to:** keiro-dsl's agents, owners of the intake declaration, the inbox scaffolding and
the topology and diff gates.
**Checked against:** Keiro `master` at `a107776c` (tag `keiro-0.28.0.0`); Kawa `master` at
`fe25474`, built against keiro-dsl 0.26.0.0.

## Context

Kawa records activities from Kafka. It used to know its producers' topics at compile time, and
its checked workspace declared one of them as a contract and an intake:

```text
contract reiActivity {
  schemaVersion 1
  discriminator from envelope
  topic reiActivities "rei.v1"
  event IntentionDeclared on reiActivities { ... }
  ... four more events ...
}
intake activityInbox {
  contract reiActivity
  topic reiActivities
  accept IntentionDeclared ActionRecorded OutcomeRecorded BlockerDeclared BlockerResolved
  bind source from header "keiro-source"
  bind messageId from header "keiro-message-id"
  ...
  dedupe key messageId policy PreferIntegrationMessageId
  idempotence table
  persist = full-envelope
}
```

Kawa now binds each Kafka topic to a source as a database row (`public.source_topic`), written
by an operator command, and reads any event type a producer sends. One running consumer serves
every bound topic. Which topics exist, and which event types arrive on them, is data that changes
without a release.

The intake grammar cannot say that. An intake names one contract, one literal topic and a closed
`accept` list, and a contract lists named events on literal topic strings. Declaring a
placeholder topic would put a subscription that does not exist into the exported topology. So
Kawa removed the contract and the intake from its workspace. `keiro-dsl diff --since` reported
the expected five `ContractEventRemoved` findings and one `DedupeIdentityChanged`, with replay
of stored data unchanged.

What Kawa lost is the part of the intake that does not depend on topics at all: the dedupe key
and policy, success persistence and the disposition table its inbox transaction uses. Kawa now
keeps those values by hand in `Kawa.Consume.InboxPolicy` and pins them with unit tests. A
regression test shows that a delivery recorded under the generated policy and redelivered under
the hand-written one stays one fact. Nothing in the checked workspace or the diff gate watches
that module any more, so a later edit to it, such as a different dedupe policy, would silently
change how retained inbox rows are matched.

## Request

Let an intake declare that its topics and accepted event types are supplied at run time, keeping
every clause that describes how a delivery is admitted and recorded: header bindings, the dedupe
key and policy, the idempotence table, success persistence, the decode policy for the transport
envelope and the per-outcome dispositions. Body decoding is left to the consumer, as it is for a
contract with no checked payload.

The topology should show that the intake subscribes to topics chosen at run time, without
inventing a topic. The diff gate should treat the intake's dedupe identity as it does today, so
moving between a literal and a run-time intake with the same dedupe clauses is replay-neutral,
and changing those clauses is still reported.

## Why it matters

Any Keiro service that learns its producers from configuration, such as an ingest service, a
router or an audit sink, faces the same choice Kawa made: give up the checked inbox policy or
compile the producer list in. With this declaration Kawa would return `Kawa.Consume.InboxPolicy`
to its workspace, regenerate it and delete the hand-written copy.
