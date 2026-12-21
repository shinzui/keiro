---
type: Term
title: conformance record
description: "Conformance record is a deprecated name for conformance ledger."
generated:
  by: openai/gpt-6.1-sol
  at: "2026-10-02T16:43:06Z"
termId: TERM-25
status: deprecated
tags:
  - keiro-dsl
replacedBy: TERM-24
scope: keiro-dsl
related:
  - TERM-24
anchors:
  - kind: module
    resource: Keiro.Dsl.RetiredSidecars
  - kind: doc
    resource: docs/adr/0022-generated-sidecars-use-role-bearing-names-and-forward-compatible-ledgers.md
---

# conformance record

Conformance record is a deprecated name for conformance ledger.

Use [conformance ledger](conformance-ledger.md) in new documentation. Existing records can use an older format.

`keiro-dsl scaffold` refuses an output tree that still has a file with the deprecated name. Use Keiro 0.27.0.0 to migrate the tree. See [ADR-72](../adr/0072-the-keiro-dsl-library-is-a-named-module-list-and-scaffold-ledgers-are-a-frozen-row-contract.md) for the refusal and [ADR-22](../adr/0022-generated-sidecars-use-role-bearing-names-and-forward-compatible-ledgers.md) for the names.
