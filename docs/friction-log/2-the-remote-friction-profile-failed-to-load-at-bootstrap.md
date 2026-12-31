---
type: Friction Entry
title: "The remote friction profile failed to load at bootstrap"
description: "Initializing the first friction entry required a local copy of the tagged profile registry."
generated:
  by: "codex-cli/gpt-6.3-astra"
  at: "2026-12-31T06:05:38Z"
frictionId: FRIC-2
status: "resolved"
impact: detour
kind: tooling
origin: "mori://shinzui/keiro"
affects: "mori://shinzui/keiro"
plan: "docs/plans/383-review-and-accept-conformance-fact-changes-without-hand-editing-the-baseline.md"
workaround: "Use the verified v0.23.0 tag of mori://shinzui/okf-profiles locally and pin the portable descriptor with the matching semantic hash."
resolution: "The bundle now imports the published v0.23.0 profile by verified semantic hash and passes strict validation."
amended:
  - by: "codex-cli/gpt-6.3-astra"
    at: "2026-12-31T06:05:47Z"
    change: "Keiro now has a portable descriptor, so new entries no longer require registry bootstrap."
---
# The remote friction profile failed to load at bootstrap

## Attempted

Use record-friction.ts log to initialize the Keiro bundle.

## Encountered

The default remote registry evaluation failed before writing the bundle.

```text
registry evaluation failed unexpectedly
```

## Workaround

Use the verified v0.23.0 tag of mori://shinzui/okf-profiles locally and pin the portable descriptor with the matching semantic hash.
