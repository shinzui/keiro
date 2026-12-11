---
type: Bug Report
title: A declaration after an aggregate fails to parse when its first word is not reserved
description: "An aggregate that ends in a transition or at its states line reads the following target, fragment, rebuild-group, external-read or language line as more states or a transition, so a valid source fails to parse depending only on the order of its declarations."
generated:
  by: process:claude-code
  at: "2026-12-10T23:30:00Z"
bugId: BUG-21
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 358 adds atContextualDeclaration to Keiro.Dsl.Parser.Core; an aggregate's states and transitions and a workflow type expression stop at any contextual declaration header, so every ordered pair of declarations parses and DeclarationOrderSpec pins it."
severity: degraded
origin: mori://shinzui/keiro
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.27.0.0"
environment: "keiro master at f84460d6 (keiro-dsl 0.28.0.0 candidate), in the project Nix shell, GHC 9.12.4, aarch64-darwin. Found by review REV-21 (finding F2) and reproduced on 2026-12-10 (UTC) under plan 358."
observed: "keiro-dsl check of the aggregate starter followed by `rebuild-group things { }` fails with a raw parse error at the hyphen (unexpected \"-g\" expecting \"--\" or '_'). The same block placed before the aggregate parses. A target or fragment block after such an aggregate, and a second language preamble after an aggregate or a query operation, fail the same way."
expected: "Declarations parse in any order: the source parses whichever block comes first, and a later language preamble is reported as DuplicateLanguagePreamble."
reproduction:
  - "Print the starter with `keiro-dsl new aggregate`, append the line `rebuild-group things { }`, and run `keiro-dsl check`; it fails to parse at line 19."
  - "Move the rebuild-group line above the aggregate; check prints OK."
workaround: "Place target, fragment, rebuild-group and external-read blocks before every aggregate and query operation in the source."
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
    context: "Owner reproduction of REV-21 finding F2 with the binary built from master after plan 357. The aggregate parser at the tag keiro-dsl-0.27.0.0 has the same pStateDecl and transition fallback."
---

# A declaration after an aggregate fails to parse when its first word is not reserved

Found by review REV-21 (`docs/reviews/keiro-0-22-to-0-28-candidate-review.md`, finding F2)
and reproduced on master. The transcript is in
[evidence/BUG-21-master-declaration-order.txt](evidence/BUG-21-master-declaration-order.txt).

## Observed behaviour

```text
$ keiro-dsl check f2.keiro
f2.keiro:19:8:
   |
19 | rebuild-group things { }
   |        ^^
unexpected "-g"
expecting "--" or '_'
exit 1
```

Three parsers read identifiers until they cannot: `pStateDecl` and the transition
alternative of `pBodyItem` in `keiro-dsl/src/Keiro/Dsl/Parser/Aggregate.hs`, and
`pTypeExpr` in `keiro-dsl/src/Keiro/Dsl/Parser/Workflow.hs`. `ident` accepts `target`,
`fragment` and `language`, and reads `rebuild-group` and `external-read` as `rebuild` and
`external`, so a declaration starting with one of those words is taken as part of the
aggregate (or the query result type) before it.

## Resolution

Planned under [ExecPlan 358](../plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md).
