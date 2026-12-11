---
type: Bug Report
title: An all-accepted domain-outcomes aggregate generates a silent classifier that does not compile
description: "When an aggregate declares domain-outcomes and every transition is outcome accepted, scaffold writes a SilentDecision classifier whose head binds registers and command and whose body never uses them, which fails to compile under -Wunused-matches -Werror."
generated:
  by: process:claude-code
  at: "2026-12-10T23:30:00Z"
bugId: BUG-23
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 358 makes outcomeHandlerLines emit a classifier that binds only the edge reference when the aggregate has no silent outcomes, and adds the all-accepted aggregate to keiro-dsl-conformance-initial-guarded-pair, which compiles under -Wall -Werror."
severity: degraded
origin: mori://shinzui/keiro
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.27.0.0"
environment: "keiro master at f84460d6 (keiro-dsl 0.28.0.0 candidate), in the project Nix shell, GHC 9.12.4, aarch64-darwin. Found by review REV-21 (finding F7) and reproduced on 2026-12-10 (UTC) under plan 358."
observed: "check prints OK and scaffold exits 0 for a domain-outcomes aggregate with one transition marked outcome accepted. The generated thingSilentDecision matches `SilentCommandContext _ registers command (EdgeRef edgeSource edgeIndex)` and its body is only `case edgeSource of _ -> outcomeInvariant edgeSource edgeIndex`, so registers and command are unused bindings."
expected: "The generated classifier compiles without warnings for an aggregate whose transitions are all accepted."
reproduction:
  - "Scaffold the source in evidence/BUG-23-master-all-accepted-classifier.txt and read thingSilentDecision in Generated/AllAccepted/Thing/EventStream.hs."
workaround: "Declare at least one rejected or no-op transition, or drop domain-outcomes from an aggregate whose transitions are all accepted."
reviews:
  - kind: model
    reviewer: process:claude-code
    reviewed_at: "2026-12-10T23:30:00Z"
    document_timestamp: "2026-12-10T23:30:00Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: claude-opus-5-5
    effort: unspecified
    context: "Owner reproduction of REV-21 finding F7 with the binary built from master after plan 357; the generated text is quoted, the compile failure follows from -Wunused-matches under the repository's -Werror for generated output. outcomeHandlerLines in Scaffold.hs at the tag keiro-dsl-0.27.0.0 writes the same head."
---

# An all-accepted domain-outcomes aggregate generates a silent classifier that does not compile

Found by review REV-21 (`docs/reviews/keiro-0-22-to-0-28-candidate-review.md`, finding F7)
and reproduced on master. The transcript is in
[evidence/BUG-23-master-all-accepted-classifier.txt](evidence/BUG-23-master-all-accepted-classifier.txt).

## Observed behaviour

```haskell
thingSilentDecision (SilentCommandContext _ registers command (EdgeRef edgeSource edgeIndex)) =
  case edgeSource of
    _ -> outcomeInvariant edgeSource edgeIndex
```

`outcomeHandlerLines` in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs` always binds `registers`
and `command` in the classifier head; they are used only by the arms of silent
transitions, and an aggregate with none has no such arm. The classifier is called only for
a selected silent edge (`classifySilent` in `keiro/src/Keiro/Command.hs`), so the repair
has no cost on the command path.

## Resolution

Planned under [ExecPlan 358](../plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md).
