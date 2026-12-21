---
type: Reference
title: Keiro DSL Reference
description: Introduce the Keiro DSL and its file kinds, define the Language 6 source structure, and list every top-level declaration with its clauses, defaults, and a checked example.
docId: DOC-23
tags: [keiro, dsl, language-6, reference]
generated:
  by: anthropic-claude-code/claude-opus-5-5
  at: 2026-11-18T18:28:55Z
timestamp: 2026-12-12T05:00:00Z
---

# Keiro DSL Reference

For commands run from this repository, enter `nix develop` first. It supplies
the project compiler, PostgreSQL, and Z3 used by the tests.

`keiro-dsl` is Keiro's build-time language for describing an event-sourced
service. A checked `.keiro` source can generate Haskell domain types, codecs,
transducers, runtime wiring, conformance harnesses, and create-once modules for
the behavior that remains application-owned. The generated application uses
ordinary Keiro APIs; the DSL is not interpreted in production.

This reference describes **Language 6**, the source contract accepted by the
current frontend. It defines the file kinds, the structure of a source, and the
clauses of every top-level declaration. The language separates declarative
facts from hand-owned behavior: an aggregate transition can declare a guard and
register writes that Keiro generates, while a router resolver, read-model SQL
body, workflow body, or explicitly opaque transition stays in a create-once
Haskell module.

The topic pages explain what each declaration means:

| Page | Covers |
| --- | --- |
| [Types and Mappings](keiro-dsl-types-and-mappings.md) | IDs, enums, rules, nominal declarations, direct types, and consumer-owned structural, refined, and opaque mappings |
| [Aggregates](keiro-dsl-aggregates.md) | Expressions, registers, commands, events, transitions, typed outcomes, event evolution, projections, and snapshots |
| [Processes and Routers](keiro-dsl-processes-and-routers.md) | Process managers, reactions, timers, and custom or declarative routers |
| [Integration Contracts](keiro-dsl-integration.md) | Public contracts, Kafka intakes, emits, and outbox publishers |
| [Queues and Read Models](keiro-dsl-queues-and-read-models.md) | Work queues, dispatch, read models, projection catalogs, and external reads |
| [Workflows and Operations](keiro-dsl-workflows-and-operations.md) | Durable workflows, workflow fragments, and operation entry points |
| [Workspaces and Generated Code](keiro-dsl-workspaces-and-generated-code.md) | Multi-file workspaces, conformance packages, and generated versus hand-owned files |
| [Command Reference](keiro-dsl-cli.md) | Every `keiro-dsl` command and its options |
| [Validation and Evolution](keiro-dsl-validation-and-evolution.md) | Validation layers, the evolution workflow, and the authoring checklist |

[Checked Mapping Adoption](../guides/checked-mapping-adoption.md) walks through
the checked value mappings end to end. The shortest path is
[Quick start](#quick-start), followed by the [declaration](#declarations) you
need. The [command reference](keiro-dsl-cli.md) and
[authoring checklist](keiro-dsl-validation-and-evolution.md#authoring-checklist)
cover the normal development and CI loop.

## Quick start

Generate a valid starter, check it, and scaffold it:

```bash
cabal run -v0 keiro-dsl -- new aggregate > service.keiro
cabal run -v0 keiro-dsl -- check service.keiro
cabal run -v0 keiro-dsl -- scaffold service.keiro --out src
```

The aggregate starter has this shape:

```keiro
language keiro-dsl 6
context my-service

id ThingId prefix=thing

aggregate Thing
  regs
    thingId ThingId = placeholder
  states Pending Done!

  command DoThing { thingId attempt:Int }
  event ThingCompleted { thingId attempt:Int }

  Pending -- DoThing -->
    emit ThingCompleted
    goto Done

  wire kind=ctorName fields=camelCase schemaVersion=1
```

`check` prints `OK` and exits zero only after semantic validation and the pure
scaffold-planning gates succeed under the source-declared context. `scaffold`
re-runs the same ordered gates under its CLI-effective context before writing,
so module-root, placement, or runtime-package overrides receive the same defense
in depth. It emits replaceable files bearing an exact `@generated` banner,
create-once hand-owned modules, a conformance harness, a Cabal fragment, and a
machine-owned scaffold ledger. Copy the fragment's `default-language`,
`default-extensions`, `other-modules`, and `build-depends` blocks into the
consuming Cabal component, fill the create-once modules, and run the generated
harness in CI.

When the service declares mapped types, scaffold also emits one context
`StructuralConformance` module. It owns declaration-wide binding, canonical
identity, fixture-label, branch-coverage, opaque-boundary, and projection-witness
checks. Aggregate harnesses retain only evidence tied to their checked command,
event, and register closure, so an unrelated aggregate does not acquire consumer
imports or generated-byte churn from another aggregate's declaration change.

The current generated Haskell contract is GHC2024 with
`DuplicateRecordFields`, `NoFieldSelectors`, `OverloadedRecordDot`, and
`OverloadedStrings` as its four shared default extensions. Generated modules
declare other specialized extensions locally, and only when their emitted syntax
needs them. Create-once hand-owned modules are outside that cleanup boundary and
retain the pragmas they owned when they were created.

Generated Haskell naming is a separate, versioned presentation contract. Logical
`snake_case` or camel-case declarations pass through one ASCII word segmentation:
module segments, types, and constructors become UpperCamelCase; values and record
selectors become lowerCamelCase.

| Logical name | UpperCamelCase | lowerCamelCase |
| --- | --- | --- |
| `foo_bar` | `FooBar` | `fooBar` |
| `ThingID` | `ThingID` | `thingID` |
| `HTTP_server2` | `HTTPServer2` | `httpServer2` |
| `version2_event` | `Version2Event` | `version2Event` |
| `validate_custom_type` | `ValidateCustomType` | `validateCustomType` |

Leading, trailing, or repeated underscores are rejected as unsafe. Names such as
`foo_bar` and `fooBar` are rejected when they converge in the same generated
namespace, and normalization to a Haskell keyword is rejected before scaffolding.
The keyword check applies to the whole generated occurrence, never to one
underscore segment: `type` alone is rejected, while `validate_custom_type` is
accepted and its declarations, imports, and harness use `validateCustomType…`.
This never changes external spellings: wire keys and tags, queue names, SQL names,
registry/subscription identities, and explicit consumer-owned Haskell references
remain exactly declared.

When re-scaffolding an existing read model whose name contains a keyword segment,
update its create-once `ReadModelHoles.hs` by hand. Rename the query binding, local
type aliases, exports, and `QueryContract` imports to match the newly generated
names while preserving the application body. Re-scaffolding does not overwrite
hand-owned holes. Consumers of affected workqueue codecs, outcome types, or
structural projection witness/getter names likewise need to rename their Haskell
references and recompile.

After changing a deployed specification, run a compatibility diff before
scaffolding:

```bash
cabal run -v0 keiro-dsl -- diff service.keiro --since HEAD^ --explain
```

## File kinds

Every command that takes a file accepts any of these three kinds.

| Extension | Contents | Grammar |
| --- | --- | --- |
| `.keiro` | One complete source: the preamble, `context`, and top-level declarations. | This page. |
| `.keiro-workspace` | A manifest listing the `.keiro` members of one service. | [Service workspaces](keiro-dsl-workspaces-and-generated-code.md#service-workspaces) |
| `.keiro-composition` | A manifest listing one host unit and the fragment units one executable selects. | [Composition files](keiro-dsl-cli.md#composition-files) |

A workspace manifest has this grammar. `#` begins a comment.

```text
service <wire-word>              # required, must be the first clause
runtime-package <package-name>   # optional, at most once
module <Module.Prefix>           # optional, at most once
layout prefixed | collocated     # optional, at most once
spec <relative/path.keiro>       # one or more
```

Every member is a complete `.keiro` source with its own `language` line and the
same `context`. Member `module` and `layout` clauses must be absent or equal to
the manifest's. Member paths are relative to the manifest, stay beneath its
directory, and are sorted, so the order of `spec` lines has no effect.

A composition manifest has this grammar. `#` begins a comment.

```text
composition <name>                 # required, must be the first clause
host <relative/path>               # exactly one
fragments <relative/path>          # zero or more, each path once
```

A unit path names a `.keiro` source or a `.keiro-workspace` manifest, is relative
to the composition file, and may contain `..`. The host path may not also be a
fragment path. [Workflow fragments](keiro-dsl-workflows-and-operations.md#workflow-fragments)
explains what a composition checks.

## Source file structure

### Preamble and context

A complete source has this outer form:

```keiro
language keiro-dsl 6
context hospital-capacity
module Acme.Services
layout collocated

# Top-level declarations follow.
```

The language declaration must be the first non-comment content and must appear
immediately before `context`. One leading UTF-8 byte-order mark is ignored. The
version is a decimal number with no leading zero: `language keiro-dsl 06` is
refused with `InvalidLanguageVersion`. Versions other than 6 are covered in
[Retired language versions](#retired-language-versions).

`context` takes a wire word: an ASCII letter or digit followed by ASCII letters,
digits, underscores, or hyphens. It is the service namespace used in generated
module and durable identity derivation.

`module` and `layout` are optional. When present, they follow `context` and
precede every declaration. `module` is a Haskell module prefix made from one or
more PascalCase segments. `layout` controls generated-module placement:

| Layout | Generated modules | Hand-owned modules |
| --- | --- | --- |
| `prefixed` (default) | `<Module>.Generated.<Context>.<Node>...` | `<Module>.<Context>.<Node>...` |
| `collocated` | `<Module>.<Context>.<Node>.Generated...` | `<Module>.<Context>.<Node>...` |

`scaffold --module-root PREFIX` overrides `module`, and `--collocate` overrides
the layout for that run. Prefer declaring stable project-wide placement in the
source or workspace manifest rather than relying on repeated CLI flags.

### Lexical rules

- `#` begins a line comment.
- Spaces, blank lines, and indentation are generally insignificant; keywords
  give the document its structure. Indentation is still strongly recommended.
- Identifiers contain ASCII letters, digits, and underscores and cannot contain
  hyphens. Generated Haskell type and constructor names must begin with an
  uppercase ASCII letter; fields and registers must begin with a lowercase
  ASCII letter or underscore. Generated field selectors reject exactly the
  term-level GHC keywords `case`, `class`, `data`, `default`, `deriving`, `do`,
  `else`, `foreign`, `forall`, `if`, `import`, `in`, `infix`, `infixl`,
  `infixr`, `instance`, `let`, `module`, `newtype`, `of`, `then`, `type`, and
  `where`. Contextual words such as `family`, `via`, and `qualified` are valid.
  Use a field's `haskell` alias when its DSL name must remain a hard keyword.
  A reserved word inside a longer underscore-separated declaration name is
  accepted when the complete generated occurrence is valid.
- A *wire word* may also contain hyphens. Context names, ID prefixes, enum wire
  values, state-map values, and workflow labels use this form.
- Double-quoted strings support `\"`, `\\`, `\n`, `\t`, and `\r`. Raw newlines
  and unknown escapes are errors.
- A duration is decimal digits followed by exactly `s`, `m`, or `h`, such as
  `30s`, `5m`, or `2h`.
- Keywords are case-sensitive. In particular, aggregate register initials use
  `True` and `False`, while expressions use `true` and `false`.
- `target`, `fragment`, `extension`, `language`, `rebuild-group` and
  `external-read` are contextual words, not reserved ones: each has its meaning
  only where its declaration or clause begins, and remains usable as a state,
  field, register or type name elsewhere.
- `parse` and `pretty` produce canonical syntax but do not preserve comments or
  original whitespace.

Top-level declarations in the same category must have unique names. Node names
must be unique within their node family. Generated Haskell names must also avoid
case-folded path collisions and constructor collisions.

### Declaration order

Top-level declarations may appear in any order, and the order never changes how
a source parses or what it means. A declaration may refer to one that appears
later in the same source or in another workspace member.

## Declarations

Each subsection below covers one top-level keyword. Clauses are listed in the
order the parser reads them; a clause marked *required* must be present, and a
clause marked *optional* states its default. Within a `{ … }` block of a `mapped`
declaration, or of an `id` or `enum` `using` binding, clauses may appear in any
order and each at most once. Each example passes `keiro-dsl check`; an example
marked as a fragment passes `keiro-dsl parse` and needs the declarations it
names.

### `id`

An `id` declares a generated nominal TypeID identifier.

1. `id <Name>`, required.
2. `prefix=<prefix>`, required. Lowercase ASCII letters and underscores, at most
   63 characters, unique in the service.
3. `domain=typeid-v7 | typeid-v5-or-v7`, optional. Default `typeid-v7`.
4. `using { … }`, optional. Binds the ID to an application-owned Haskell type
   with the clauses listed under [`mapped`](#mapped) for `mapped nominal`.
   Default: Keiro generates the type.

```keiro
language keiro-dsl 6
context identity

id TransferReservationId prefix=rsv
id LegacyId prefix=legacy domain=typeid-v5-or-v7
```

Semantics: [IDs](keiro-dsl-types-and-mappings.md#ids),
[admission domains](keiro-dsl-types-and-mappings.md#admission-domains), and
[consumer-owned nominal declarations](keiro-dsl-types-and-mappings.md#consumer-owned-nominal-declarations).

### `enum`

An `enum` declares a closed set of constructors, each with a stable wire spelling.

1. `enum <Name>`, required.
2. `{ <Constructor>=<wire-word> … }`, required. May be empty to the parser;
   constructor names and wire spellings must each be unique.
3. `using { … }`, optional. Binds the enum to an application-owned Haskell type,
   as for `id`. Default: Keiro generates the type.

```keiro
language keiro-dsl 6
context triage

enum PatientAcuity { RedTag=red YellowTag=yellow GreenTag=green }
```

Semantics: [Enums](keiro-dsl-types-and-mappings.md#enums) and
[exact equality for structural enums](keiro-dsl-types-and-mappings.md#exact-equality-for-structural-enums).

### `rule`

A `rule` is a total, deterministic lookup over one declared enum, usable as a
Boolean atom in aggregate guards.

1. `rule <Name> : <Domain> -> <Codomain>`, required.
2. `ex <Constructor> => <expression>`, required, followed by `; <Constructor> => <expression>`
   for each further case. Every constructor of the domain enum appears exactly once.

```keiro
language keiro-dsl 6
context triage

rule lifeCriticalOverride : PatientAcuity -> Bool
  ex RedTag => true ; YellowTag => false ; GreenTag => false

enum PatientAcuity { RedTag=red YellowTag=yellow GreenTag=green }
```

Semantics: [Rules](keiro-dsl-types-and-mappings.md#rules).

### `mapped`

A `mapped` declaration keeps an application-owned Haskell type at the
boundary and states how Keiro encodes it. It has five forms:

| Form | Body clauses |
| --- | --- |
| `mapped nominal <Name> : <Text \| Int \| Natural \| Bool \| Time> { … }` | `haskell`, `binding`, `binding-version`, `canonical-type`, `fixtures`, `initial` |
| `mapped structural record \| enum \| union \| value <Name> { … }` | the nominal clauses, `write-lift`, `natural-arithmetic` (records only), and `wire` |
| `mapped refined <Name> { … }` | the nominal clauses and `wire base16-bytes` |
| `mapped opaque <Name> { … }` | `haskell`, `codec`, `version`, `fixtures`, `initial`, `write-lift` |

The clauses inside the braces may appear in any order, each at most once:

- `haskell package=<package> module=<Module> type=<Type>`. Required by the
  checker for every form.
- `binding = "<Module.function>"`, `binding-version = "<n>"`,
  `canonical-type = "<id>"`. Required by the checker for nominal, structural,
  and refined forms.
- `fixtures = "<Module.value>"`. Required by the checker for every form.
- `initial = "<Module.value>"`. Optional; required when a register uses the type.
- `wire …`. Required for structural and refined forms. A record uses
  `wire object constructor=<C> unknown-fields=reject|ignore { <field> as "<key>" : <type> required|optional [on-missing=<value>] … }`;
  an enum uses `wire string { <C> as "<tag>" … }`; a union uses
  `wire tagged-object tag="<key>" contents="<key>" unknown-fields=reject|ignore { <C> as "<tag>" [: <type>] … }`;
  a value uses `wire <type expression>`; a refined type uses `wire base16-bytes`.
- `write-lift from <type expression> { function = "…" version = "…" fixtures = "…" }`.
  Optional, structural and opaque forms only.
- `natural-arithmetic = "<Module.value>"`. Optional; a structural record with
  one required `Natural` field only. Needs a keiro-dsl after 0.28.0.0.
- `codec = "<id>"` and `version = "<n>"`. Opaque form only; required by the
  checker.

Type expressions are `Text`, `Int`, `Integer`, `Natural`, `Bool`, `Time`, `Day`,
`Set Text`, `Json`, a declared name, `Optional T`, `List T`, `Map T`, and
`Map[DeclaredId] T`.

```keiro
language keiro-dsl 6
context artifacts

mapped structural enum ArtifactKind {
  haskell package=artifact-domain module=Example.Artifact.Domain type=ArtifactKind
  binding = "Example.Artifact.KeiroBindings.artifactKindBinding"
  binding-version = "1"
  canonical-type = "example.artifact.ArtifactKind.v1"
  fixtures = "Example.Artifact.KeiroBindings.artifactKindCases"
  wire string {
    Guide as "guide"
    Reference as "reference"
  }
}

mapped nominal AccountNumber : Text {
  haskell package=orders-domain module=Orders.Account type=AccountNumber
  binding = "Orders.KeiroBindings.accountNumberBinding"
  binding-version = "1"
  canonical-type = "orders.AccountNumber.v1"
  fixtures = "Orders.KeiroBindings.accountNumberFixtures"
}
```

Semantics: [consumer-owned mapped types](keiro-dsl-types-and-mappings.md#consumer-owned-mapped-types),
[consumer-owned nominal declarations](keiro-dsl-types-and-mappings.md#consumer-owned-nominal-declarations),
[mapped type expressions](keiro-dsl-types-and-mappings.md#mapped-type-expressions),
[structural bare values](keiro-dsl-types-and-mappings.md#structural-bare-values),
[refined values](keiro-dsl-types-and-mappings.md#refined-values),
[checked value wire policies](keiro-dsl-types-and-mappings.md#checked-value-wire-policies),
[opaque mappings](keiro-dsl-types-and-mappings.md#opaque-mappings),
[mapped write lifts](keiro-dsl-types-and-mappings.md#mapped-write-lifts), and
[natural arithmetic](keiro-dsl-types-and-mappings.md#natural-arithmetic).

### `aggregate`

An `aggregate` declares an event-sourced state machine with its registers,
commands, events, and transitions.

1. `aggregate <Name>`, required.
2. `domain-outcomes rejection=<Type> no-op=<Type>`, optional, at most once.
   Default: no typed domain outcomes.
3. `regs`, required, followed by zero or more `<register> <type> = <initial>`
   rows. An initial is a string, a signed integer, or a bare word such as a
   constructor, `True`, `False`, `placeholder`, or `initial`.
4. `states <State>[!] …`, required. `!` marks a terminal state.
5. Body items, in any order:
   - `command <Name> { <field>[ haskell <selector>][ as "<key>"][:<type>] … }`,
     zero or more. A field without a type is
     [inferred](keiro-dsl-types-and-mappings.md#field-inference).
   - `[retiring | deprecated] event <Name> [v<n>]` followed by `{ fields }` or
     `= fields(<Command>)`, then optional `upcast from v<m> = HOLE`; zero or more.
     Default version `v1`.
   - Transitions, zero or more: `[replay-only] <State> -- <Command> -->` then
     clauses, optionally separated by `;`: `guard <expression>`,
     `write <register> := <expression>`, where a write may also be `initial`,
     `mapped(<expression>)` or `as <Type>(<field> - <field>)`, `emit <Event>`,
     `outcome accepted | rejected <expression> | no-op <expression>`,
     `implementation hole`, and exactly one `goto <State>`, which is required.
   - `wire kind=<word> fields=<word> schemaVersion=<n>`, at most once.
   - `projection <readmodel> key=<register> [status-map [partial] { <State> => <wire-word> … }]`,
     at most once.
   - `snapshot every <n> | on-terminal state-codec version=<n> shape-hash="<hash>"`,
     at most once. Default: no snapshots.

```keiro
language keiro-dsl 6
context my-service

aggregate Thing
  regs
    thingId ThingId = placeholder
    attempts Int = 0
  states Pending Done!

  command DoThing { thingId attempt:Int }
  event ThingCompleted { thingId attempt:Int }

  Pending -- DoThing -->
    guard cmd.attempt > 0
    write attempts := cmd.attempt
    emit ThingCompleted
    goto Done

  wire kind=ctorName fields=camelCase schemaVersion=1

id ThingId prefix=thing
```

Semantics: [Aggregates](keiro-dsl-aggregates.md#aggregates),
[aggregate expressions](keiro-dsl-aggregates.md#aggregate-expressions),
[typed domain outcomes](keiro-dsl-aggregates.md#typed-domain-outcomes),
[mapped register construction](keiro-dsl-aggregates.md#mapped-register-construction),
[natural wrapper arithmetic](keiro-dsl-aggregates.md#natural-wrapper-arithmetic),
[structural enum equality](keiro-dsl-types-and-mappings.md#exact-equality-for-structural-enums),
and [snapshots](keiro-dsl-aggregates.md#snapshots).

### `process`

A `process` is a stateful process manager that reacts to typed inputs, advances
its own saga aggregate, and dispatches commands and timers.

1. `process <Id>`, required.
2. `name "<stable name>"`, required.
3. `reactions version <n>`, required. A process without it is refused with
   `ProcessReactionsRequired`.
4. `input <Name> [from intake <Intake> event <Event> …] { <field>[:<Type>] … }`,
   one or more.
5. `correlate input.<field> via <function>`, required.
6. `saga <Aggregate> category "<category>"`, required.
7. `target <Aggregate>`, required.
8. `projections [ <readmodel> … ]`, required; may be empty.
9. `on <Input>`, one or more. Either one unconditional arm, or one or more arms
   that each start with `when <expression>` or `otherwise`. An arm is `no-action`,
   or an optional `advance <Command> { bindings } [accepted <follow-up> … [silent no-action]]`
   followed by zero or more follow-ups: `dispatch <Aggregate>@<key> <Command> { bindings } on-appended <d> ; on-duplicate <d> ; on-failed <d>`,
   `schedule <timer> [once] fireAt input.<field> + <duration> { bindings }`, or
   `cancel <timer>`.
10. `dispatch-id strategy=uuidv5 from=(name, correlationId, sourceEventId, targetStreamName, occurrence)`,
    required, in exactly this spelling.
11. `rejected => halt | deadLetter | skip`, required.
12. `poison => halt | deadLetter | skip`, required.
13. `timers max-attempts <n> dead-letter "<reason>"`, optional. Default: no timer policy.
14. `timer <name>`, zero or more, each with `id uuidv5 "<prefix>" <> <field>`,
    `payload { … }`, `fire dispatch …` with `fired-event-id` and the five
    `on-ok`, `on-reject`, `on-ambiguous`, `on-error`, `not-mine` outcomes, and
    `decode unknown-status => <Constructor>`.

<!-- keiro-example: fragment -->
```keiro
process IncidentProcess
  name "incident-process"
  reactions version 1
  input IncidentInput { incidentId:IncidentId observedAt:Time }
  correlate input.incidentId via idText
  saga IncidentSaga category "incidentSaga"
  target Incident
  projections [ ]

  on IncidentInput
    advance NoteIncident { incidentId }
    dispatch Incident@input.incidentId AcknowledgeIncident { incidentId }
      on-appended AckOk ; on-duplicate AckOk ; on-failed Retry
    schedule followUp fireAt input.observedAt + 5m { incidentId }

  dispatch-id strategy=uuidv5 from=(name, correlationId, sourceEventId, targetStreamName, occurrence)
  rejected => halt
  poison => halt

  timers max-attempts 5 dead-letter "incident follow-up exceeded ceiling"

  timer followUp
    id uuidv5 "incident-follow-up-timer:" <> correlationId
    payload { kind="incident-follow-up" incidentId:IncidentId }
    fire dispatch IncidentSaga@correlationId MarkTimerFired { incidentId timerId=timer.id }
      fired-event-id uuidv5 "incident-follow-up-fired:" <> correlationId
      on-ok Fired ; on-reject Fired ; on-ambiguous Retry ; on-error Retry ; not-mine Retry
    decode unknown-status => Cancelled
```

`keiro-dsl new process` prints this process with the aggregates it names.
Semantics: [Processes and timers](keiro-dsl-processes-and-routers.md#processes-and-timers)
and [declared input sources](keiro-dsl-processes-and-routers.md#declared-input-sources).

### `router`

A `router` is a stateless, effectful router that resolves zero or more target
rows for an input and dispatches one command per row.

1. `router <Id>`, required.
2. `name "<stable name>"`, required.
3. `input <Name> [from intake <Intake> event <Event> …]` followed by
   `{ <field>[:<Type>] … }` or, for declarative selection, `: <type expression>`;
   required.
4. `key input.<field> via <function>`, required. A declarative router omits
   `via <function>`.
5. `resolve`, required, in one of two forms:
   - `resolve stable via read-model <readmodel> | hole row { <field> … }`;
   - `resolve declarative { identity = "<id>" version = <n> query = read-model <readmodel> with <Input> where = <expression> recipient = <expression> order = <policy> dedupe = <policy> [max-recipients = <n>] empty => <d> failure => <d> redelivery = <policy> partial = <policy> }`.
     The clauses are read in this order; `max-recipients` is optional.
6. `target <Aggregate>`, required.
7. `projections [ <readmodel> … ]`, required; may be empty.
8. `dispatch-each <Command> { bindings } on-appended <d> ; on-duplicate <d> ; on-failed <d>`,
   required.
9. `dispatch-id strategy=uuidv5 from=(name, key, sourceEventId, targetStreamName, occurrence)`,
   required, in exactly this spelling.
10. `rejected => halt | deadLetter | skip`, required.
11. `poison => halt | deadLetter | skip`, required.

```keiro
language keiro-dsl 6
context my-service

router PagingRouter
  name "paging-router"
  input IncidentRaised { incidentId service }
  key input.incidentId via idText
  resolve stable via hole row { responderId }
  target Page
  projections [ ]
  dispatch-each SendPage { incidentId=input.incidentId responderId=resolved.responderId }
    on-appended AckOk ; on-duplicate AckOk ; on-failed Retry
  dispatch-id strategy=uuidv5 from=(name, key, sourceEventId, targetStreamName, occurrence)
  rejected => halt
  poison => halt

aggregate Page
  regs
  states Pending Delivered!

  command SendPage { incidentId responderId }
  event PageSent = fields(SendPage)

  Pending -- SendPage --> emit PageSent ; goto Delivered
```

Semantics: [Routers](keiro-dsl-processes-and-routers.md#routers) and
[declared input sources](keiro-dsl-processes-and-routers.md#declared-input-sources).

### `contract`

A `contract` declares the schema and Kafka topics of public integration events.

1. `contract <Name> {`, required.
2. `schemaVersion <n>`, required.
3. `discriminator <key>` or `discriminator from envelope`, required.
4. `topic <alias> "<topic name>"`, zero or more.
5. `event <Name> on <alias> { <field>[ haskell <selector>][ as "<key>"]: <type> … }`,
   zero or more. A field type is `typeid "<prefix>"`, `text`, `int`, a declared
   ID, or `List` or `Optional` of one of those. Fields may be separated by `;`.
6. `}`, required.

```keiro
language keiro-dsl 6
context orders

contract orderEvents {
  schemaVersion 1
  discriminator from envelope
  topic events "orders.events"
  event OrderPlaced on events {
    orderId: OrderId
    reference haskell orderReference as "ref": text
    lineCount: int
    tags: List text
    note: Optional text
  }
}

id OrderId prefix=ord
```

Semantics: [Integration contracts](keiro-dsl-integration.md#integration-contracts),
[optional fields](keiro-dsl-integration.md#optional-fields), and
[payloads without a body discriminator](keiro-dsl-integration.md#payloads-without-a-body-discriminator).

### `intake`

An `intake` decodes one contract's Kafka events into the inbox and sets their
deduplication and disposition policy.

1. `intake <Name> {`, required.
2. `contract <Contract>`, required.
3. `topic <alias>`, required.
4. `accept <Event> …`, required, at least one event.
5. `bind <field> from header "<name>" | kafka-key | kafka-cursor | body [required] [cross-check body]`,
   zero or more.
6. `dedupe key <field> policy <Policy>`, required.
7. `idempotence table | delegated`, optional. Default `table`.
8. `persist = full-envelope | dedupe-only`, optional. Default `full-envelope`.
9. `decode { envelope <word> <word> body strict | lenient schemaVersion == <n> }`,
   required.
10. `disposition { <outcome> => ackOk | retry <duration> | deadLetter ["<reason>"] … }`,
    required.
11. `}`, required.

```keiro
language keiro-dsl 6
context my-service

intake thingInbox {
  contract myContract
  topic events
  accept ThingHappened
  bind messageId from header "keiro-message-id"
  dedupe key messageId policy PreferIntegrationMessageId
  decode {
    envelope strict-required lenient-optional
    body strict schemaVersion == 1
  }
  disposition {
    processed => ackOk
    duplicate => ackOk
    inProgress => retry 5s
    previouslyFailed => deadLetter "previous inbox failure"
    decodeFailed => deadLetter
    dedupeFailed => deadLetter
    storeFailed => retry 5s
  }
}

contract myContract {
  schemaVersion 1
  discriminator messageType
  topic events "my-service.events"
  event ThingHappened on events {
    thingId: typeid "thing"
  }
}
```

Semantics: [Intakes](keiro-dsl-integration.md#intakes).

### `emit`

An `emit` maps private state to contract events written to the outbox.

1. `emit <Name> {`, required.
2. `contract <Contract>`, required.
3. `topic <alias>`, required.
4. `source "<source>"`, required.
5. `key <field>`, required.
6. `map <discriminant> { "<value>" => <Event> … [_ => skip] }`, required;
   the final `_ => skip` row is optional.
7. `messageId derive ["<prefix>"] hole`, required.
8. `idempotencyKey derive ["<prefix>"] hole`, required.
9. `}`, required.

```keiro
language keiro-dsl 6
context my-service

emit thingResponse {
  contract myContract
  topic events
  source "my-service"
  key thingId
  map status {
    "accepted" => ThingAccepted
    _ => skip
  }
  messageId derive "msg" hole
  idempotencyKey derive hole
}

contract myContract {
  schemaVersion 1
  discriminator messageType
  topic events "my-service.events"
  event ThingAccepted on events {
    thingId: typeid "thing"
  }
}
```

Semantics: [Emits and publishers](keiro-dsl-integration.md#emits-and-publishers).

### `publisher`

A `publisher` sets the outbox ordering, retry, and stable identity of one emit.

1. `publisher <Name> {`, required.
2. `emit <Emit>`, required.
3. `ordering <Ordering>`, required: `PerKeyHeadOfLine`, `PerSourceStream`,
   `StopTheLine`, or `BestEffort`.
4. `maxAttempts <n>`, required.
5. `backoff constant | exponential <duration>`, required, then
   `max=<duration>` and `multiplier=<decimal>`, both optional and both required
   by the checker for `exponential`.
6. `outboxId stable from <field>`, required.
7. `}`, required.

<!-- keiro-example: fragment -->
```keiro
publisher thingPublisher {
  emit thingResponse
  ordering PerKeyHeadOfLine
  maxAttempts 10
  backoff exponential 2s max=60s multiplier=2.0
  outboxId stable from messageId
}
```

Semantics: [Emits and publishers](keiro-dsl-integration.md#emits-and-publishers).

### `workqueue`

A `workqueue` declares a PGMQ queue with its payload, ordering, provisioning,
retry, and dead-letter policy.

1. `workqueue <Name> {`, required.
2. `queue logical = "<name>"`, required.
3. `derive physical = "<name>" dlq = "<name>" table = "<name>"`, required.
4. `ordering unordered | fifo-throughput | fifo-roundrobin | fifo-heads`,
   optional. Default `unordered`.
5. `group key from <field> via <function> [fixture "<text>"]`, optional; FIFO
   ordering requires it and `unordered` rejects it.
6. `provision standard | unlogged | partitioned(interval="<i>", retention="<r>")`,
   optional. Default `standard`.
7. `payload <Name> { <field> -> "<key>" text | int | bool [required] … }`,
   required. A row may instead use `: <type expression>`.
8. `retry maxRetries = <n> delay = <duration> dlq = on | off`, required.
9. `disposition { <outcome> -> ackOk | retry <duration> | deadLetter ["<reason>"] … }`,
   required.
10. `}`, required.

<!-- keiro-example: fragment -->
```keiro
workqueue reservationWork {
  queue logical = "my_service.reservation_work"
  derive physical = "my_service_reservation_work"
         dlq = "my_service_reservation_work_dlq"
         table = "pgmq.q_my_service_reservation_work"
  ordering fifo-heads
  group key from hospitalId via idText
  provision unlogged

  payload ReservationWorkItem {
    reservationId -> "reservation_id" : ReservationId
    hospitalId -> "hospital_id" : HospitalId
  }

  retry maxRetries = 3 delay = 5s dlq = on

  disposition {
    storeFailure -> retry 5s
    commandRejected -> deadLetter
    decodeFailure -> deadLetter
    onCodecReject -> deadLetter
  }
}
```

`keiro-dsl new workqueue` prints a complete queue with the read models a
dispatch needs. Semantics: [Work queues](keiro-dsl-queues-and-read-models.md#work-queues).

### `dispatch`

A top-level `dispatch` fans a read model's rows out into deduplicated work-queue
jobs.

1. `dispatch <Name> {`, required.
2. `source readModel = <readmodel> key = <field>`, required.
3. `fanout body = <function>`, required.
4. `dedup key = <field>`, required, then
   `seenIn readModel = <readmodel> field = <column>` and
   `seenIn queue = <workqueue> field = <key>`, both required.
5. `enqueue to = <workqueue>`, required.
6. `}`, required.

<!-- keiro-example: fragment -->
```keiro
dispatch reservationWorkDispatch {
  source readModel = acceptedTransferNeeds key = reservationId
  fanout body = resolveTransferCandidates
  dedup key = reservationId
        seenIn readModel = transferDecisions field = reservation_id
        seenIn queue = reservationWork field = reservation_id
  enqueue to = reservationWork
}
```

Semantics: [Read-model-driven dispatch](keiro-dsl-queues-and-read-models.md#read-model-driven-dispatch).

### `readmodel`

A `readmodel` declares a registered SQL query's identity, shape, freshness, and
the projection-catalog targets it observes.

1. `readmodel <Name> {`, required.
2. `columns { <column> <sql-type> [required] … }`, required.
3. `query input = <type expression>` and `query result = <type expression>`,
   optional, both or neither. Default: no typed query contract.
4. `version = <n>`, required.
5. `shape = "<hash>"`, required.
6. `freshness = immediate | wait-for-head entire-log | wait-for-head category "<category>"`,
   required.
7. `group = <rebuild-group>`, required. A read model without it is refused with
   `ReadModelGroupRequired`.
8. `targets = [ <target> … ]`, required.
9. `backing = <target>`, optional. Default: no backing target.
10. `}`, required.

`schema`, `table`, `consistency`, `scope`, `feed`, and `subscription` are not
read-model clauses and are rejected.

```keiro
language keiro-dsl 6
context my-service

readmodel reservations {
  columns {
    reservation_id text required
    hospital_id text required
  }
  version = 1
  shape = "fnv1a:5c91c3c0a3a2c01b"
  freshness = immediate
  group = reservation_rebuild
  targets = [ reservation_rows ]
}

target reservation_rows {
  schema = "my_service"
  table = "reservations"
  reset = clear
}

rebuild-group reservation_rebuild {
  targets = [ reservation_rows ]
  order = [ reservation_rows ]
}

projection-owner reservations_writer {
  source = category "reservations"
  delivery = subscription
  group = reservation_rebuild
  targets = [ reservation_rows ]
  order = 10
  subscription = "reservations"
  dedup = "reservations-v1"
  checkpoint-on-missing = from-beginning
  replay = explicit
}
```

Semantics: [Read models](keiro-dsl-queues-and-read-models.md#read-models) and
[projection catalogs](keiro-dsl-queues-and-read-models.md#projection-catalogs).

### `target`

A `target` is the physical schema and table that projection owners write and
read models observe.

1. `target <Name> {`, required.
2. `schema = "<schema>"`, required.
3. `table = "<table>"`, required.
4. `reset = clear | preserve`, required.
5. `depends-on = [ <target> … ]`, optional. Default: no dependencies.
6. `}`, required.

<!-- keiro-example: fragment -->
```keiro
target order_totals {
  schema = "sales"
  table = "order_totals"
  reset = clear
  depends-on = [ order_summary ]
}
```

The [`readmodel`](#readmodel) example shows a target in a complete catalog.
Semantics: [Projection catalogs](keiro-dsl-queues-and-read-models.md#projection-catalogs).

### `rebuild-group`

A `rebuild-group` lists the targets that are rebuilt together and their
preparation order.

1. `rebuild-group <Name> {`, required.
2. `targets = [ <target> … ]`, required.
3. `order = [ <target> … ]`, required.
4. `}`, required.

<!-- keiro-example: fragment -->
```keiro
rebuild-group reporting {
  targets = [ order_summary order_totals ]
  order = [ order_summary order_totals ]
}
```

Semantics: [Projection catalogs](keiro-dsl-queues-and-read-models.md#projection-catalogs).

### `projection-revision`

A `projection-revision` is the executable and schema contract for every target
of one rebuild group.

1. `projection-revision <Name> {`, required.
2. `group = <rebuild-group>`, required.
3. `target <target> { … }`, zero or more to the parser; the checker requires
   one per target of the group. Inside, in this order and all required:
   `schema-version = "<v>"`, `provisioner = "<name>"`,
   `provisioner-version = <n>`, `expected-shape = "<shape>"`,
   `validator = "<name>"`, `validator-version = <n>`; then zero or more
   `promotion index | constraint | owned-sequence "<generation name>" -> "<canonical name>"`.
4. `}`, required.

<!-- keiro-example: fragment -->
```keiro
projection-revision reporting_v2 {
  group = reporting
  target order_summary {
    schema-version = "v2"
    provisioner = "reporting-v2-order-summary"
    provisioner-version = 1
    expected-shape = "order-summary-v2"
    validator = "reporting-v2-order-summary-validator"
    validator-version = 1
    promotion index "order_summary_status_idx__v2" -> "order_summary_status_idx"
  }
}
```

Semantics: [Projection catalogs](keiro-dsl-queues-and-read-models.md#projection-catalogs).

### `projection-owner`

A `projection-owner` selects one event source and owns the targets it writes.

1. `projection-owner <Name> {`, required.
2. `source = aggregate <Aggregate> | category "<category>" | all`, required;
   the checker allows exactly one.
3. `delivery = inline | subscription`, required.
4. `group = <rebuild-group>`, required.
5. `targets = [ <target> … ]`, required.
6. `order = <n>`, required.
7. `subscription = "<name>"`, optional; required for subscription delivery and
   rejected for inline delivery.
8. `dedup = "<name>"`, optional; required for subscription delivery and
   rejected for inline delivery.
9. `checkpoint-on-missing = from-beginning | from-current-head | fail`,
   optional; required for subscription delivery and rejected for inline delivery.
10. `replay = explicit | live-only "<reason>"`, required.
11. `}`, required.

<!-- keiro-example: fragment -->
```keiro
projection-owner order_summary_writer {
  source = aggregate Orders
  delivery = subscription
  group = reporting
  targets = [ order_summary order_totals ]
  order = 10
  subscription = "catalog-demo-orders"
  dedup = "catalog-demo-orders-v1"
  checkpoint-on-missing = from-beginning
  replay = explicit
}
```

Semantics: [Projection catalogs](keiro-dsl-queues-and-read-models.md#projection-catalogs).

### `external-read`

An `external-read` publishes a bounded all-row read of one read model as a
versioned contract for external roles.

1. `external-read <Name> {`, required.
2. `version = <n>`, required.
3. `query = <readmodel>`, required.
4. `result-schema = "<schema>"`, required.
5. `result-type = "<type>"`, required.
6. `compatible-revisions = [ <projection-revision> … ]`, required.
7. `surface-generation = <n>`, required.
8. `}`, required.

<!-- keiro-example: fragment -->
```keiro
external-read order_totals_reader {
  version = 1
  query = order_totals_lookup
  result-schema = "app_contract"
  result-type = "order_totals_row_v1"
  compatible-revisions = [ reporting_v1 reporting_v2 ]
  surface-generation = 1
}
```

Semantics: [Projection catalogs](keiro-dsl-queues-and-read-models.md#projection-catalogs).

### `workflow`

A `workflow` declares the durable steps, waits, sleeps, children, patches, and
extension points of a hand-written workflow body.

1. `workflow <Id>`, required.
2. `name "<stable name>"`, required.
3. `in <Type>`, required, then `{ <field>[:<Type>] … }`, optional.
4. `out <Type>`, required.
5. `id from input[.<field>] via <function>`, required.
6. `body`, required, followed by zero or more items:
   `step <label> -> <Type>`, `await <label> -> <Type>`,
   `sleep <label> after <field>`, `child <label> id input via <function> -> <Type>`,
   `patch <id> { items }`, `continueAsNew <Type>` (last top-level item only), and
   `extension <point> [prefixed]` (top level only; default: an open point).

```keiro
language keiro-dsl 6
context my-service

workflow HospitalTransferReservation
  name "hospital-transfer-reservation"
  in ReservationWorkflowInput { reservationId:Id hospitalId:Id }
  out ReservationWorkflowSummary
  id from input.reservationId via idText
  body
    step create-transfer-hold -> ReservationHold
    await reservation-confirmation -> ReservationConfirmation
    extension flows prefixed
    step summarize-reservation -> ReservationWorkflowSummary
```

Semantics: [Workflows](keiro-dsl-workflows-and-operations.md#workflows).

### `fragment`

A `fragment` declares, from a separate package, the body items that run at one
extension point of a host workflow.

1. `fragment <Id>`, required.
2. `name "<wire-word>"`, required.
3. `of "<host workflow stable name>"`, required.
4. `at <point>`, required.
5. `body`, required, followed by zero or more of the workflow body items
   `step`, `await`, `sleep`, `child`, and `patch`.

```keiro
language keiro-dsl 6
context my-extension

fragment ReviewFlows
  name "review"
  of "hospital-transfer-reservation" at flows
  body
    step review-classify -> Classification
    await review-decision -> ReviewDecision
```

A `.keiro-composition` checks a fragment against its host; see
[File kinds](#file-kinds). Semantics:
[Workflow fragments](keiro-dsl-workflows-and-operations.md#workflow-fragments) and
[workflow fragment diagnostics](keiro-dsl-validation-and-evolution.md#workflow-fragment-diagnostics).

### `operation`

An `operation` names an application entry point: a command, query, signal, or
workflow run.

1. `operation <Name>`, required.
2. One shape, required:
   - `command on <Aggregate> stream from <field> via <function>`, then
     `project [ <readmodel> … ]`, optional (default: none);
   - `query <readmodel> input <Type> result <type phrase>`, then
     `consistency Strong | Eventual | PositionWait`, optional (default `Strong`);
   - `signal <label> of <Workflow> key from <field> via <function> value <Type>`;
   - `run <Workflow> input <Type> outcome -> <Type>`.

```keiro
language keiro-dsl 6
context my-service

operation SignalReservationConfirmation
  signal reservation-confirmation of HospitalTransferReservation
    key from reservationId via reservationWorkflowId
    value ReservationConfirmation

operation RunReservationWorkflow
  run HospitalTransferReservation
    input ReservationWorkflowInput
    outcome -> ReservationWorkflowRun

workflow HospitalTransferReservation
  name "hospital-transfer-reservation"
  in ReservationWorkflowInput { reservationId:Id hospitalId:Id }
  out ReservationWorkflowSummary
  id from input.reservationId via idText
  body
    step create-transfer-hold -> ReservationHold
    await reservation-confirmation -> ReservationConfirmation
    step summarize-reservation -> ReservationWorkflowSummary
```

Semantics: [Operations](keiro-dsl-workflows-and-operations.md#operations).

## Parser scaling

Source-span capture derives each production's consumed slice from Megaparsec
offsets, so attaching exact locations does not measure the complete remaining
input before and after every nested field, expression, state, or transition.
Run the manual scaling benchmark with:

```bash
cabal bench keiro-dsl:keiro-dsl-parser-bench \
  --benchmark-options='-j1 --csv /tmp/keiro-dsl-parser.csv'
```

The benchmark keeps a service at eight aggregates and doubles nested transitions
from 32 to 256, measuring both `parseSurfaceSource` and the compatibility
`parseSource` route. Its workspace group keeps eight aggregates and 128
transitions while splitting them across one, two, four, or eight in-memory
members and loads them with `loadWorkspace`, which also constructs source
indices and composes the semantic service graph.

Span capture affects parsing performed by the CLI, workspace loading, code
generation, and source-aware library or editor tooling; it does not affect the
generated application at runtime.

## Commands

| Command | Purpose |
| --- | --- |
| `new <kind>` | Print a valid Language 6 starter for a declaration kind. |
| `parse` | Parse a file and print its canonical form. |
| `pretty` | Print canonical syntax. |
| `check` | Run semantic validation and the scaffold-planning gates. |
| `inspect` | Report the declared language, its semantic contract, and workspace members. |
| `topology` | Write or check the service topology document. |
| `behavior-obligations` | List the behavior keys the application must cover, with source locations. |
| `scaffold` | Write generated, create-once, and harness files. |
| `diff` | Classify the compatibility impact of a change against a Git revision. |

Options, exit codes, and CI recipes are in the [command reference](keiro-dsl-cli.md).

## Retired language versions

Language 6 is the only language this frontend accepts. A source that declares
`language keiro-dsl 1` through `5` is refused with `RetiredLanguageVersion`, and a
source without a `language` line is refused with `MissingLanguageDeclaration`.
Migrate those sources to Language 6 with keiro-dsl 0.27.0.0, the last release
that reads them, before upgrading; the
[pre-1.0 migration guide](../guides/migrating-keiro-pre-1.0-compatibility.md)
gives the steps.
