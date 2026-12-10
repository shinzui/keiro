---
type: Bug Report
title: keiro-dsl check accepts reaction processes with unresolved references and unsafe values
description: "check validates a reaction process only through the typed reaction checker, so an undeclared target, an illegal saga category, an unknown correlation field, a zero timer ceiling, an overflowing fireAt offset and other single-clause errors pass check and scaffold generates code that fails in GHC, fails at run time, or does something else than the source says."
generated:
  by: process:claude-code
  at: "2026-12-10T22:36:00Z"
bugId: BUG-20
status: fixed
fixedVersion: "unreleased"
resolution: "Plan 357 adds reactionProcessSurfaceRules to Validate.hs: every reference, binding list, bound and outcome arm of a reaction process is checked before the typed checker, with one diagnostic per wrong clause and scaffold writing nothing."
severity: degraded
origin: mori://shinzui/keiro
affects: mori://shinzui/keiro/packages/keiro-dsl
affectedVersion: "0.27.0.0"
environment: "keiro master at 959ec787 (keiro-dsl 0.28.0.0 candidate), in the project Nix shell, GHC 9.12.4, aarch64-darwin. Found by review REV-21 (finding F1) and reproduced on 2026-12-10 (UTC) under plan 357."
observed: "keiro-dsl check prints OK and exits 0 for the starter printed by `keiro-dsl new process` with its target changed to an undeclared aggregate and its saga category changed to \"incident-saga:x y\". scaffold then writes Process.hs importing Generated.MyService.Nope.Domain and calling Stream.categoryUnsafe \"incident-saga:x y\". Nine further single-clause edits are also accepted; an undeclared saga is refused, but as ProcessBindingTypeMismatch."
expected: "check exits 1 with one diagnostic per wrong clause, under the stable codes that name the defect (ProcessUnresolvedRef, SagaCategoryIllegal, ProcessKeyFieldUnknown, ProcessTimerCeilingInvalid, WindowOutOfRange and the other process and timer codes), and scaffold writes nothing."
reproduction:
  - "Print the starter with `keiro-dsl new process`, change `target Incident` to `target Nope`, and run `keiro-dsl check`; it prints OK."
  - "Apply each single edit in evidence/BUG-20-master-reaction-process-unvalidated.txt (correlation field, via derivation, timer ceiling 0, blank dead-letter text, fireAt + 9000000000000000h, not-mine Fired, an unknown decode status, on-appended Retry, an unknown binding name) and run check; each prints OK."
workaround: "None in the tool. Review reaction processes by hand against the generated Process module and compile it before deployment."
reviews:
  - kind: model
    reviewer: process:claude-code
    reviewed_at: "2026-12-10T22:36:00Z"
    document_timestamp: "2026-12-10T22:36:00Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: claude-opus-5-5
    effort: unspecified
    context: "Owner reproduction of REV-21 finding F1, run with the keiro-dsl binary built from master before plan 357 changed anything. The 0.27.0.0 source has the same validateProcess path for the reaction form (ProcessReaction.checkProcessReaction only); its reference rules lived in validateLegacyProcess for the deleted form."
---

# keiro-dsl check accepts reaction processes with unresolved references and unsafe values

Found by review REV-21 (`docs/reviews/keiro-0-22-to-0-28-candidate-review.md`, finding F1)
and reproduced on master. The transcript is in
[evidence/BUG-20-master-reaction-process-unvalidated.txt](evidence/BUG-20-master-reaction-process-unvalidated.txt).

## Observed behaviour

```text
$ keiro-dsl check both.keiro
OK
exit 0
$ keiro-dsl scaffold both.keiro --out out-both
exit 0
$ grep -n 'Nope\|x y' out-both/Generated/MyService/IncidentProcess/Process.hs
36:import Generated.MyService.Nope.Domain qualified as Target
37:import Generated.MyService.Nope.EventStream (nopeCommandCategory, nopeEventStream)
72:incidentProcessCategory = Stream.categoryUnsafe "incident-saga:x y"
```

`validateProcess` in `keiro-dsl/src/Keiro/Dsl/Validate.hs` calls only
`checkProcessReaction` in `keiro-dsl/src/Keiro/Dsl/ProcessReaction.hs`, which checks
inputs, guards, `otherwise` placement, timer names, payload completeness and the types of
bindings whose name matches a command field, and returns `pure ()` for anything it does
not recognise. The reference and bound rules of the deleted process form
(`validateLegacyProcess` in 0.27.0.0) were never carried over to the reaction form, so
fourteen process and timer diagnostic codes are declared and have no emitter.

## Resolution

Fixed on master on 2026-12-10 (UTC) under
[ExecPlan 357](../plans/357-validate-every-reference-and-safety-rule-in-reaction-processes.md).
`validateProcess` first runs `reactionProcessSurfaceRules`, which resolves every
name and bound of the process and accumulates one error per wrong clause; the
typed reaction checker runs only when that pass finds no error. Thirty-six one-edit
fixtures of the process starter each report exactly one code, and a mutation test
over the starter, with a guard that every line of its process block carries a
mutation, keeps a later clause from being added without a rule. Generated code for
every source that was valid and compiled is unchanged.
