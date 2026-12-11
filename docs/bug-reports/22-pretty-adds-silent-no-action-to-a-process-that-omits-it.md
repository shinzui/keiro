---
type: Bug Report
title: keiro-dsl pretty adds silent no-action to a reaction process that omits it
description: "pretty prints silent no-action after every accepted block whatever the source says, so a source that check refuses with ProcessSilentArmMissing becomes, after pretty, a source that check accepts."
generated:
  by: process:claude-code
  at: "2026-12-10T23:30:00Z"
bugId: BUG-22
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 358 makes docAdvanceReaction print silent no-action only when the parsed advance reaction has it, and the round-trip example checks that pretty output reports the same diagnostics as its input for every fixture."
severity: degraded
origin: mori://shinzui/keiro
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.27.0.0"
environment: "keiro master at f84460d6 (keiro-dsl 0.28.0.0 candidate), in the project Nix shell, GHC 9.12.4, aarch64-darwin. Found by review REV-21 (finding F3) and reproduced on 2026-12-10 (UTC) under plan 358."
observed: "keiro-dsl check of test/fixtures/process-reactions-silent-missing.keiro prints error[ProcessSilentArmMissing] and exits 1; keiro-dsl pretty of the same file prints a source with `silent no-action` added under the accepted block, and check of that output prints OK."
expected: "pretty prints silent no-action only where the source has it, so check gives the same diagnostics before and after pretty."
reproduction:
  - "Run `keiro-dsl check keiro-dsl/test/fixtures/process-reactions-silent-missing.keiro`; it exits 1 with ProcessSilentArmMissing."
  - "Run `keiro-dsl pretty` on the same file into pretty.keiro and run check on it; it prints OK."
workaround: "Do not run pretty over a reaction process that check refuses; compare pretty's output with the source before keeping it."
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
    context: "Owner reproduction of REV-21 finding F3 with the binary built from master after plan 357. docAdvanceReaction in PrettyPrint.hs at the tag keiro-dsl-0.27.0.0 prints the same unconditional line."
---

# keiro-dsl pretty adds silent no-action to a reaction process that omits it

Found by review REV-21 (`docs/reviews/keiro-0-22-to-0-28-candidate-review.md`, finding F3)
and reproduced on master. The transcript is in
[evidence/BUG-22-master-pretty-adds-silent-no-action.txt](evidence/BUG-22-master-pretty-adds-silent-no-action.txt).

## Observed behaviour

```text
$ keiro-dsl check process-reactions-silent-missing.keiro
process-reactions-silent-missing.keiro:13: error[ProcessSilentArmMissing]: accepted follow-ups require silent no-action
exit 1
$ keiro-dsl pretty process-reactions-silent-missing.keiro > pretty.keiro
$ keiro-dsl check pretty.keiro
OK
exit 0
```

`docAdvanceReaction` in `keiro-dsl/src/Keiro/Dsl/PrettyPrint.hs` prints `silent
no-action` for every `accepted` block. The semantic `AdvanceReaction` does not record
whether the source had the line, so the printer cannot reproduce its absence, and the
refusal that `check` makes is lost.

## Resolution

Planned under [ExecPlan 358](../plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md).
