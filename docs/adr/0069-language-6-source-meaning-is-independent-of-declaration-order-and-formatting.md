---
type: Architecture Decision Record
title: Language 6 source meaning is independent of declaration order and formatting
description: Top-level declaration words are contextual and order never affects parsing, pretty never changes validity, repeated names are validator diagnostics, and a ledger without the query-contract baseline row records no query contracts.
timestamp: 2026-12-11T01:19:15Z
docId: ADR-69
status: Accepted
date: 2026-12-11
originatingPlan: docs/plans/358-make-the-language-6-parser-order-independent-and-its-pretty-printer-and-diagnostics-exact.md
---

# Language 6 source meaning is independent of declaration order and formatting

## Context

The reference says that top-level declarations "follow in any order". The
parser did not keep that promise (BUG-21). Some top-level words were not
reserved, such as `target`, `fragment`, `rebuild-group`, `external-read` and
`language`. An aggregate's `states` list or a workflow type expression could
then absorb the next declaration's opening word. Twenty-three ordered pairs of
otherwise valid declarations failed to parse. `pretty` printed
`silent no-action` on every advance reaction (BUG-22), so its output could
check differently from its input. A repeated aggregate name was refused during
lowering, with no code that `check --deny` or a report could name, and a
repeated state was never reported. When a previous scaffold ledger lacked the
`query-contract-baseline v1` row, the report said "baseline unavailable" and
reported no drift.

Language 6 is the only language Keiro 1.0 supports, so these properties have
to hold for every later change to the parser, printer and validator.

## Decision

Declaration order never affects how a source parses. A top-level declaration
word is contextual: it opens a declaration only where a declaration header can
begin, and it stays usable as a state, field, register or type name elsewhere.
A list that ends at the next declaration stops at any contextual declaration
header. Making these words reserved was rejected, because existing sources use
them as names.

`pretty` never changes validity. For every source, `pretty` output reports the
same diagnostics as its input. It prints a clause only where the parsed source
has it.

A repeated name is a validator diagnostic, not a lowering failure. Lowering
keeps the first declaration of each name, and `check` reports
`DuplicateNodeName` or `AggregateDuplicateState` with a code and a location.
The command line, the check report and `--deny` all see it.

A parseable ledger without the query-contract baseline row means "no query
contracts", never "too old to know". `parseRecord` accepts only a ledger whose
semantic contract is the current Language 6 contract. Every such ledger was
written by a generator that knew the row, so query-contract drift is computed
whenever a previous record exists, and the first contract is reported as an
addition.

## Consequences

New top-level declaration words must join the contextual-header recogniser in
`Keiro.Dsl.Parser.Core`. A pairwise order test covers every declaration kind.
The round-trip example compares `pretty` output with its input across every
fixture, so a printer that adds or drops a clause fails the suite. Lowering
must not refuse a repeated name that the validator can report.
`ScaffoldReport` and the workspace report no longer carry
`queryContractBaselineUnavailable`, which breaks the library API. The ledger
row is still written under the same rule, so committed ledgers keep their
bytes.
