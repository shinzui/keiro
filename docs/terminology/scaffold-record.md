---
type: Term
title: scaffold record
description: "Scaffold record is a deprecated name for scaffold ledger."
generated:
  by: openai/gpt-6.1-sol
  at: "2026-10-02T16:43:06Z"
termId: TERM-23
status: deprecated
tags:
  - keiro-dsl
replacedBy: TERM-22
scope: keiro-dsl
related:
  - TERM-22
anchors:
  - kind: doc
    resource: docs/adr/0022-generated-sidecars-use-role-bearing-names-and-forward-compatible-ledgers.md
---

# scaffold record

Scaffold record is a deprecated name for scaffold ledger.

Use [scaffold ledger](scaffold-ledger.md) in new documentation. The deprecated term identifies the same generation-history role.

`keiro-dsl scaffold` refuses an output tree that still has a file with the deprecated name. Use Keiro 0.27.0.0 to migrate the tree. See [ADR-72](../adr/0072-the-keiro-dsl-library-is-a-named-module-list-and-scaffold-ledgers-are-a-frozen-row-contract.md) for the refusal and [ADR-22](../adr/0022-generated-sidecars-use-role-bearing-names-and-forward-compatible-ledgers.md) for the names.
