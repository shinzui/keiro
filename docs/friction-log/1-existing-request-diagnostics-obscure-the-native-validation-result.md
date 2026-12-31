---
type: Friction Entry
title: "Existing request diagnostics obscure the native validation result"
description: "Native request validation exits nonzero on two unrelated records, requiring a before-and-after diagnostic comparison for IR-79."
generated:
  by: "codex-cli/gpt-6.3-astra"
  at: "2026-12-31T06:05:15Z"
frictionId: FRIC-1
status: logged
impact: nuisance
kind: process
origin: "mori://shinzui/keiro"
affects: "mori://shinzui/keiro"
plan: "docs/plans/383-review-and-accept-conformance-fact-changes-without-hand-editing-the-baseline.md"
workaround: "Compare the two error lists and check for new diagnostics. Both lists were identical."
---
# Existing request diagnostics obscure the native validation result

## Attempted

Run mori improvement-requests validate --path . before and after resolving IR-79.

## Encountered

Both runs failed on the same two older records even though strict OKF validation passed for all 79 requests.

```text
IR-5 missing required frontmatter field supersededBy. IR-41 origin does not resolve in the registry.
```

## Workaround

Compare the two error lists and check for new diagnostics. Both lists were identical.
