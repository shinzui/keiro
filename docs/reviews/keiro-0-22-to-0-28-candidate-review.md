---
type: Review
title: Keiro 0.22.0.0 to 0.27.0.0 and the 0.28.0.0 removal candidate review
description: The six releases and the unreleased removal candidate keep every identity, replay and wire guarantee for data written in current formats, but Language 6 is not yet stable enough to freeze because reaction processes pass check and scaffold with undeclared targets and invalid categories, a declaration that follows an aggregate can fail to parse, the pretty-printer rewrites one invalid source into a valid one, stored workflow identities that 0.27 accepted are stranded without a signal after the upgrade, the HTTP mutation gate trusts the request's own Host header, and the documentation, changelogs and upgrade edge still describe Language 6 as a candidate and omit most of what 0.28 removes.
generated:
  by: process:claude-code
  at: "2026-12-10T00:52:40Z"
reviewId: REV-21
subject: mori://shinzui/keiro
subjectKind: project
reviewedSha: 43edc0f620a6f0e0058dbf2164f4b2bfc530958c
coverage: incremental
baseSha: a62850d33f47db60c55e91012f24c9a2a9e0ed3b
previousReview: REV-20
reviewedAt: "2026-12-10T00:52:40Z"
reviewerKind: model
reviewer: process:claude-code
provider: anthropic
model: claude-fable-5-2
effort: unspecified
outcome: changes-requested
dimensions:
  - correctness
  - security
  - design
  - test-coverage
  - documentation
  - operability
produced:
  - mori://shinzui/keiro/masterplans/49-address-the-rev-21-review-findings-and-stabilize-language-6-for-keiro-1-0
context: >-
  Reviewed the 300 commits between REV-20's reviewed commit and HEAD: the
  0.22.0.0, 0.23.0.0, 0.24.0.0, 0.25.0.0, 0.25.1.0, 0.26.0.0 and 0.27.0.0
  releases and the unreleased 0.28.0.0 removal candidate, none of which had a
  review record. The owner's stated frame is stabilizing the DSL for 1.0 now
  that Languages 1 to 5 and their features are removed. Five delegated readers
  each read one area at HEAD without building: the keiro-dsl front end, the
  keiro-dsl back end and topology consumers, the workflow, timer,
  process-manager, router and read-model runtime, the outbox, inbox,
  telemetry, keiro-ops and keiro-ops-http changes, and the release surface,
  documentation and gates. This reviewer re-read the cited code for every
  finding that bears on the verdict, reproduced the DSL defects with the
  keiro-dsl 0.28.0.0 binary built from the reviewed sources, and ran
  `just verify` at the reviewed commit. Performance was not a dimension of
  this review: no benchmark guard was run and no query plan was measured, so
  every statement about cost below is a reading of code or SQL. One project
  record covers the range, following REV-20, although the profile prefers one
  record per component; the sections below say which reader covered which
  component and what was not examined.
---

# Keiro 0.22.0.0 to 0.27.0.0 and the 0.28.0.0 removal candidate review

## Verdict

Changes requested before 0.28.0.0 is tagged and before Language 6 is treated
as a frozen contract.

What holds. For data written in current formats, nothing in the range weakens
a guarantee. Stream names, journal ids, sleep timer ids, step lock keys and
manager and reaction command ids derive exactly as they did at 0.26.0.0, and
the frozen identity vectors are retained. Language 6 is the only executable
language, predecessor source and predecessor ledgers are refused before any
write with a pointer to 0.27.0.0, and the topology export is canonical and
checked by its consumers. The outbox ordering change (IR-71) uses the new
sequence consistently in claim, head-of-line and listing SQL. Tracing costs
nothing when no tracer is supplied. Every step of `just verify` passes at
the reviewed commit except one racy `keiro-ops-http` test, which failed the
first run and fails about one run in six in isolation (F36; see Evidence).

What does not. The findings fall into five groups, in the order they matter
for the owner's goal:

1. **Language 6 accepts programs it should reject, and rejects programs it
   should accept.** Reaction processes, which 0.28 makes the only process
   form, are checked for almost nothing: an undeclared target aggregate, an
   unknown correlation field, a category that is not a legal stream category
   and a zero attempt ceiling all pass `check` and `scaffold`. A `target`,
   `rebuild-group`, `external-read` or `fragment` declaration placed after an
   aggregate does not parse. `pretty` inserts a clause that turns one invalid
   source into a valid one.
2. **The removal left a large amount of predecessor machinery in the public
   surface.** A one-entry language registry still drives 28 feature gates and
   15 capability tests that are all constant, 21 diagnostic codes have no
   emitter, edition and sidecar migration code is reachable only from a
   hand-edited ledger, and almost every back-end module is exposed. Freezing
   this at 1.0 freezes the residue.
3. **The 0.28 runtime removals fail quietly for stored data that 0.27
   accepted.** A workflow whose stored id contains `:` or `#` is skipped by
   resume, never collected by GC, and cannot be inspected or cancelled, and
   nothing tells the operator to look for such rows before upgrading.
4. **The HTTP surface still has a mutation-gate gap and unbounded reads.**
5. **The documentation, changelogs and upgrade edge describe a different
   release.** About twenty pages call Language 6 a candidate; the Unreleased
   changelogs name a small fraction of the removed exports.

None of the findings is a regression on a per-event path, and none corrupts
stored data.

## Findings

Each finding has an identifier used by the MasterPlan that this review
produced. "Reproduced" means run by this reviewer or a delegated reader with
the `keiro-dsl` 0.28.0.0 binary built from the reviewed sources; "read" means
established from the code at the reviewed commit and not executed.

### Language 6 correctness

- **F1. Reaction processes pass `check` and `scaffold` with almost no
  reference or safety validation.** (correctness, blocks freezing the
  language; reproduced.) `validateProcess` in
  `keiro-dsl/src/Keiro/Dsl/Validate.hs` calls only `checkProcessReaction`
  (`keiro-dsl/src/Keiro/Dsl/ProcessReaction.hs`). The rules for process
  references lived in `validateLegacyProcess`, which this range deleted with
  the legacy process form; the reaction checker never had equivalents, and
  `checkBindings` and `checkTimerFireBindings` return `pure ()` for a binding
  whose name is not a field of the target command. Starting from
  `keiro-dsl new process`, each of the following single edits still gives
  `check` `OK` with exit 0: `target Nope` (undeclared aggregate),
  `correlate input.nonexistent`, `saga IncidentSaga category
  "incident-saga:x y"`, `timers max-attempts 0`, `correlate … via
  totallyBogus`, `projections [ nope ]`. `scaffold` on the first and third
  together exits 0 and writes `import Generated.MyService.Nope.Domain
  qualified as Target` and `incidentProcessCategory = Stream.categoryUnsafe
  "incident-saga:x y"`, under a generated comment that says the literal
  passed the DSL category proof. A delegated reader reproduced further
  accepted edits: an unknown dispatch key field, a binding to an unknown
  binding name, an unknown `decode unknown-status` outcome, a blank
  dead-letter text, an overflowing timer offset (`+ 9000000000000000h`
  generates a negative `addUTCTime`), and a `commandId` supplied in a
  binding. The plan that addresses this finding found more while it was
  drafted: a dispatch to a non-target aggregate is rendered as a target
  command, duplicate bindings and duplicate payload fields pass, and
  `on-appended Retry` passes although a comment in `validateRouter` claims a
  process twin of that rule. The failure moves to GHC for some, to runtime for
  the unsafe category, and nowhere for clauses that generate nothing.
  Fourteen `DiagnosticCode` constructors that named these rules
  (`SagaCategoryIllegal`, `ProcessUnresolvedRef`,
  `ProcessFieldBindingUnresolved`, `ProcessKeyFieldUnknown`,
  `ProcessDispatchKeyUnresolved`, `ProcessBindingUnscoped`,
  `ProcessDispatchIdSupplied`, `ProcessFireAtNotInjected`,
  `ProcessTimerCeilingInvalid`, `ProcessBenignInversion`,
  `TimerNotMineUnsupported`, `TimerDecodeStatusUnknown`,
  `TimerDeadLetterTextInvalid`, `TimerIdFieldNotCorrelation`) have no
  emitter, and no test asserts that any of them is emitted.
- **F2. A declaration introduced by a non-reserved keyword cannot follow an
  aggregate or a query operation.** (correctness, blocks freezing the
  language; reproduced.) The last alternative of `pBodyItem` in
  `keiro-dsl/src/Keiro/Dsl/Parser/Aggregate.hs` is `pTransition` without
  `try`; it reads any non-reserved word as a transition source and then
  requires `--`. `target`, `rebuild-group`, `external-read`, `fragment` and
  `language` are not in `reservedWords`
  (`keiro-dsl/src/Keiro/Dsl/Parser/Core.hs`), and two fixtures exist to keep
  `language` and `fragment` usable as identifiers, so the repair is a
  lookahead for declaration headers and not a reservation. `pStatesLine`
  swallows a following declaration in the same way. A valid aggregate followed by
  `rebuild-group things { }` fails with `13:8: unexpected "-g" expecting "--"
  or '_'`; moving the block above the aggregate parses. The same happens
  after a query operation, where `pTypeExpr` in
  `keiro-dsl/src/Keiro/Dsl/Parser/Workflow.hs` consumes `target things` as
  result-type words; that parser already guards against `fragment` only. No
  fixture in the repository places one of these declarations after an
  aggregate, which is why no suite fails. Read models now require a catalog
  (`group =`, `targets =`), so every service with a read model has these
  declarations and the order restriction is undocumented.
- **F3. `pretty` inserts `silent no-action`.** (correctness; reproduced by a
  delegated reader.) `docAdvanceReaction` in
  `keiro-dsl/src/Keiro/Dsl/PrettyPrint.hs` prints the clause whenever
  `accepted` is present and ignores `AdvanceReaction.silentNoAction`. A
  source that fails with `ProcessSilentArmMissing` passes `check` after
  `keiro-dsl pretty`. The flag also feeds
  `keiro-dsl/src/Keiro/Dsl/CanonicalEncoding.hs`. Every other parseable
  fixture (518 files) is idempotent under `pretty`.
- **F4. `ClockSampled` fires on rooted fields named `now` or `today`.**
  (correctness; reproduced by a delegated reader; predates the range.)
  `exprNames` in `Validate.hs` drops the root of a path, so `guard cmd.now >
  reg.deadline` is reported as sampling the wall clock although `cmd.now` is
  the injected field the message asks for.
- **F5. Duplicate states fail in lowering with an internal message, and
  `AggregateDuplicateState` cannot be reached from the CLI.** (correctness;
  reproduced by a delegated reader; behaviour is the same at 0.27.) `states
  Pending Done! Pending` reports `error [SemanticSourceIndexInvalid
  DuplicateSourceSubject]: source index contains more than one entry for a
  semantic subject`, which names neither the state nor the aggregate and
  writes no `--report-out`.
- **F6. A signal operation cannot target an `await` declared in a
  fragment.** (correctness of the message; reproduced by a delegated reader.
  The limitation is stated in ADR-66 and the workflow reference.) The check at
  `Validate.hs` (`AwaitSignalMismatch`) searches only the host workflow body,
  so the operation is refused with "the workflow will wait forever". Either
  resolve fragment awaits or document the limitation in the fragment
  reference.
- **F7. Generated code for an all-accepted `domain-outcomes` aggregate has
  unused bindings.** (correctness; generated output reproduced, compile not
  run.) `outcomeHandlerLines` in `keiro-dsl/src/Keiro/Dsl/Scaffold.hs`
  always binds `registers` and `command` in the classifier head. With no
  rejected or no-op transition the body is `case edgeSource of _ ->
  outcomeInvariant edgeSource edgeIndex`, so both names are unused and the
  module fails under `-Wall -Werror`. No rule requires a silent outcome and
  every fixture with `domain-outcomes` has one. This is the class of defect
  0.26.0.0 fixed for fieldless events.
- **F8. CLI refusals are inconsistent.** (correctness, minor; partly
  reproduced.) `--report-out` is written only for `MissingLanguageDeclaration`
  and `RetiredLanguageVersion`; `language keiro-dsl 7`,
  `ProcessReactionsRequired` and `ReadModelGroupRequired` write none, and the
  last two are what a Language 5 source with only its preamble edited meets.
  A UTF-8 byte-order mark before a correct preamble is reported as a missing
  declaration. `language keiro-dsl 06` is accepted. `--deny` accepts codes
  that can never fire, against the rule stated beside it in
  `keiro-dsl/app/Main.hs`. `new` has no starter for `readmodel`, `target`,
  `rebuild-group`, `projection-owner` or `fragment`.
- **F9. Scaffold and topology output defects.** (correctness, minor; read.)
  `--topology-out` and `--comparison-out` naming the same path overwrite one
  another; an exception in `preflightComparison` leaves
  `<target>.keiro-dsl-tmp` behind and the next run refuses; a service that
  adds its first read-model query contract is told its previous ledger is a
  legacy one (`queryContractBaseline` in
  `keiro-dsl/src/Keiro/Dsl/ScaffoldRun.hs`). A fragment-only unit exports a
  topology with a fragment node and no `extends` edge; that is the behaviour
  ADR-62 specifies and is recorded here only because a reader raised it.

### Predecessor residue in the surface to be frozen

- **F10. The language registry has one entry and the gating around it is
  constant.** (design; read.) In
  `keiro-dsl/src/Keiro/Dsl/LanguageVersion.hs` all 28 `LanguageFeature`
  constructors are in the single syntax profile and all 15
  `RuntimeCapability` values in the single runtime profile, and ADR-18's
  statement that successor profiles are monotone "enforced by a registry
  test" has no such test, so
  `LanguageFeatureRequiresVersion`, the reject arms of
  `requireLanguageFeatureAt` and `optionalLanguageFeature`, every
  `runtimeProfileHasCapability` test and `LanguageVersionBelowMinimum` cannot
  change behaviour. `LanguageSupport` (`CompatibilityOnly`, `Candidate`),
  `LanguageMaturity`, `LanguageLifecycle` (`DeprecatedLanguage`,
  `RetiredLanguage`), `currentAuthoringLanguageVersion`,
  `languageFeatureMinimumVersion`, `sourceFormText`,
  `declaredLanguageVersionMaybe` and `predecessor = Just version5` are
  exported and vacuous. The profile identifiers are `keiro-dsl/syntax-profile/5`
  and `keiro-dsl/runtime-semantics/5` for Language 6; the runtime identifier
  is part of fold identity and must not change, but it needs a stated reason
  where a reader meets it (the scaffold ledger and the topology document).
  Capability gating is a guarantee the project keeps; the finding is that
  the dead arms (five `Maybe`-returning selectors in `IdDomain.hs` with
  37 call sites in `Scaffold.hs` and `Harness.hs`, three helper predicates
  at 43 sites in `Validate.hs`, and tests in `FoldEvidence.hs`,
  `NominalType.hs`, `RouterSelection.hs`, `ServiceHarness.hs` and
  `ExplainBindings.hs`) would emit
  old-shape code with no test behind them if a later language registered a
  narrower profile, because the predecessor corpora were archived in this
  range.
- **F11. Parser branches, grammar types and accepted syntax from retired
  languages remain.** (design; read.) Dead: `pLegacyTerm`,
  `legacyOperatorTable` and `pUnsupportedScalarTerm` in
  `Parser/Expression.hs`, the `consistency=` branch in `Parser/Aggregate.hs`,
  the `feed =` branch in `Parser/ProjectionCatalog.hs`. Exported grammar the
  parser cannot produce: `EAtom` and `Atom`, `Consistency` and
  `ProjectionSpec.consistency`, `RmFeed`, and `ReadModelNode.group :: Maybe
  Name` (always `Just`, with an `error` in `ProjectionSupply.hs` for the
  other case). Three spellings a delegated reader took for residue are
  current Language 6 and stay: scalar workqueue payloads with `required`
  (33 fixtures, and the printer always emits the keyword), router `resolve
  stable via read-model|hole` (8 fixtures) and `operation … query …
  consistency` (12 uses); only the constructor name `LegacyQueueScalar`
  misleads. Four user-visible messages name "Language 5" or "candidate
  Language 6".
- **F12. Twenty-one diagnostic codes have no emitter.** (design; read.) The
  fourteen in F1 plus `DeprecatedLanguageVersion`,
  `RmInlineFeedUnreferenced`, `RmInlineSubscriptionIgnored`,
  `RmConsistencyConflict`, `RmScopeWithoutStrong`,
  `MappedQueueLoweringPending` and `MappedReadModelLoweringPending`;
  `RmStrongInlineOnly` has an emitter the parser can no longer reach. The
  migration guide's `--deny DeprecatedLanguageVersion` still exits 0 because
  the code is still parsed.
- **F13. Edition migration, sidecar rename and legacy-record fallback still
  ship.** (design; read.) `parseGeneratedHaskellNamingEdition` accepts
  `legacy-v1` and `idiomatic-v1`, and `--apply-generated-haskell-edition`
  and `--apply-name-migrations` drive the backup and source-move machinery
  (`ScaffoldRun.hs`, `WorkspaceScaffold.hs`, `HaskellSourceMove.hs`,
  `SidecarMigration.hs`, `SidecarNames.hs`). No tool-written ledger can pair
  a Language 6 row with an older edition, since `idiomatic-v2` predates
  Language 6 and the ledger reader refuses any other language, so the path
  is reachable only from a hand-edited ledger; the tests that keep it alive
  synthesise such ledgers. The failure mode for a real predecessor ledger is
  safe (refusal before any rename).
- **F14. The ledger formats are awkward to freeze.** (design; read.) The
  header is still `keiro-dsl scaffold record v1` although 0.28 refuses v1
  files written before the provenance rows existed. `parseRecord` returns
  `Maybe`, so a retired ledger, a truncated one and a duplicate row all
  render as "exists but could not be used" and the specific
  `retiredLedgerLanguage` text is lost. `module-role`, `semantic-impact` and
  `query-contract-baseline` rows still default silently, each with a
  "legacy" branch downstream. The semantic-contract row writes
  `languageSupport`, a lifecycle label, into ledgers and the topology. The
  conformance ledger carries none of the provenance rows the other two now
  require and accepts one valid plus one malformed `service-key` row.
- **F15. Nearly the whole back end is in `exposed-modules`.** (design;
  read.) `keiro-dsl/keiro-dsl.cabal` exposes `ScaffoldRun`,
  `SidecarMigration`, `SidecarNames` (five `legacy*FileName` functions),
  `HaskellSourceMove`, `WorkspaceAdoption`, `ConformancePackage` and the
  record modules, and `GeneratedHaskellNamingEdition (..)` leaks through
  `ScaffoldRecord`. Under the Package Versioning Policy F13 and F14 become
  1.0 API. The `-Wno-deprecations` on generated output is justified in the
  cabal file by "Published Languages 1-4" and now masks deprecation warnings
  in current generated code.
- **F16. Runtime API residue.** (design; read.)
  `ProcessManagerProvenanceMode = ReadLegacyProvenance | NoReactionProvenance`
  and `legacyProvenanceFamily = "legacy-positional-v1"` name the
  hand-written positional manager form "legacy" while the 0.28 edge says it
  remains supported and three user pages say it retires. `Keiro.Workflow.Schema`,
  `Workflow.Instance`, `Awakeable.Schema`, `Child.Schema` and `Timer.Schema`
  stay exposed with raw `Text` coordinates, so the abstract identity types
  can be bypassed to write the rows F17 strands.

### Runtime removals

- **F17. Stored workflow identities that 0.27 accepted are refused on every
  read path, without a counter, a preflight or a documented check.**
  (correctness and operability, blocks the tag; read and re-read by this
  reviewer.) Through 0.27.0.0 the raw `WorkflowName` and `WorkflowId`
  constructors accepted any text and were only marked deprecated in 0.27. At
  the reviewed commit every path that reads coordinates from a row goes
  through `mkWorkflowIdentity` (`keiro/src/Keiro/Workflow/Identity.hs`),
  which rejects an id containing `:` or `#` and a name containing `:`, and
  accepts a name only if one of two validators does, so `order fulfillment`
  and `order-fulfillment` are accepted and `order-fulfillment v2` is not. A
  0.27 application using `WorkflowId "tenant:42"` was pointed at
  `mkWorkflowId`, which rejects that id. For such a row at 0.28:
  `Workflow/Resume.hs` logs `ResumeRetiredIdentity` and returns an empty
  summary, so the instance stays `running`, is rediscovered every pass and
  holds a head slot in a bounded pass because discovery orders by name and
  id; `Workflow/Gc.hs` returns `False`, and because eligibility is `ORDER BY
  completed_at LIMIT n` the same terminal rows are selected first on every
  pass, so once a batch of them exists GC collects nothing; the sleep fire
  path throws; awakeable signal throws and cancel returns `False`; the child
  paths throw; and `keiro-ops` refuses the reference before store access, so
  the instance cannot be shown, cancelled or released. The upgrade edge and
  the migration guide say only that accepted names and ids retain their
  identities. No test covers a stored retired identity. How many
  deployments hold such ids is unknown; none appear in this repository. The
  strictness itself is justified, which the remedy has to respect: stream
  names are `wf:<name>-<id>` with `#<generation>` appended, and journal and
  sleep timer ids join their parts with `:`, so id `x#2` shares a stream
  with id `x` at generation 2 and collecting one would delete the other's
  journal. The defect is that such rows are stranded silently, not that
  they are refused.
- **F18. A retired or unowned sleep timer re-throws on every requeue.**
  (operability; read.) `parseSleepPayload` returns `Left` for a payload
  without `gen` and `workflowSleepFireActionTraced` throws after
  `claimAndFireOne` has claimed the row. Nothing records `last_error` or
  dead-letters, and `drainDueTimersWith` abandons the rest of the batch.
  Under `defaultTimerWorkerOptions` (no attempt ceiling, requeue after 300
  seconds) the row has the oldest `fire_at`, is claimed first and throws
  again indefinitely. The parse failure precedes the terminal-instance
  check, so such a timer for an already-terminal workflow throws for ever
  where the code below would cancel it. Payloads without `gen` predate
  0.4.0.0, so the retired format is rare; the same loop serves F17's rows.
- **F19. The other retired formats fail in ways the guide understates.**
  (operability and documentation; read.) A raw child result throws
  `WorkflowStepDecodeError`, which after five attempts is a terminal
  `WorkflowFailed` for the parent and propagates up the tree; the
  `awaitChild` Haddock still promises a raw-success fallback. A
  generation-zero workflow whose journal lacks the `awkid:` step allocates a
  fresh awakeable id, the id the external party holds still signals
  successfully, and the workflow never observes it. A source event first
  handled under a retired positional or pre-UTF-8 dedupe id and redelivered
  after the upgrade dispatches again. Each is detectable by a query before
  upgrading; the edge provides none. `deterministicRouterCommandId` has no
  frozen literal in any test.
- **F20. `Keiro.Workflow.Recording` decides patches differently from the
  runtime.** (correctness of a new public module; read.) The runtime takes a
  fresh patch decision from the generation's recorded `__patches__` set,
  written only when the journal is fresh, so an in-flight instance gets
  `False`. `recordingHandler` uses `options.activePatches` whatever the
  seeded journal contains. Recording with a seeded journal and an active
  patch returns `True` where the runtime returns `False`, which is the
  distinction `patch` exists for. Fresh steps also run in the caller's
  effects, so recording a body with `spawnChild` against a real store writes
  durable child rows.
- **F21. A retired unmanaged read-model registration has no remedy inside
  0.28.** (operability, minor; read, remedy not traced to the end.)
  Registration refuses the row with a message to migrate or rebuild under
  the catalog, and the adoption statements were removed, so the operator
  needs a 0.27 binary.

### HTTP and operator surface

- **F22. The same-origin fallback trusts the request's own `Host`.**
  (security; read and re-read by this reviewer; exploit not run.)
  `originAllowed` in `keiro-ops-http/src/Keiro/Ops/Http/Cors.hs` accepts an
  `Origin` equal to `http(s)://<Host header>` and nothing checks `Host`
  against the bind address or an allow-list. With the default `--bind
  127.0.0.1 --enable-mutations`, a page whose name is rebound to 127.0.0.1
  is same-origin with itself and can post a confirmed mutation. Reads are
  not origin-checked at all, so with mutations disabled the same page can
  still read stream, outbox and journal content. This narrows REV-20's
  cross-site finding without closing it.
- **F23. `outbox list` and `inbox list` apply `--limit` after loading every
  row of the source.** (performance by reading, operability; read.)
  `listOutboxStmt` is `WHERE source = $1 ORDER BY enqueue_seq` with no
  `LIMIT` and selects payload bytes; `applyListOptions` in
  `keiro-ops/src/Keiro/Ops/Outbox.hs` filters and takes in Haskell. No index
  serves the order across `sent` rows. The pattern predates the range, the
  statement was rewritten in it, and it is served over HTTP.
- **F24. `/health` and error bodies forward `show` of database errors.**
  (security; read.) `verify` in `keiro-ops-http/src/Keiro/Ops/Http/Application.hs`
  maps a pool error to `Text.pack (show err)` and `/health` returns it
  unauthenticated; a schema-verification failure on a command request
  returns the same text as a 500, and command failures render `show
  storeError` as a 422.
- **F25. `/health` still needs an inspection permit.** (operability; read.)
  The delivery deadline added after REV-20 bounds one delivery at 30
  seconds, but four slow readers that re-request on expiry keep `/health` at
  503. The guide documents the shared admission. The confirmation body is
  also read inside the permit.
- **F26. Migration 0034 blocks every outbox writer and the cutover text
  names only publishers.** (operability and documentation; read.)
  `keiro-migrations/migrations/0034.sql` holds an exclusive table lock
  across a full-table update, a not-null validation, an identity addition
  and three index builds, with no `lock_timeout`. Command transactions that
  enqueue block for the whole migration. The stated order (stop, migrate,
  start) is otherwise correct, old binaries can insert afterwards, and the
  backfill preserves prior order except for ties. `SchemaCheck` does not
  read `attidentity`, so a database whose `enqueue_seq` lost its identity
  verifies clean.
- **F27. BUG-5 is still present beside the outbox work.** (correctness;
  reported by a delegated reader, not re-read.) The finalize statements in
  `keiro/src/Keiro/Outbox/Schema.hs` fence only on `status = 'publishing'`,
  so a stale publisher can finalize a reclaimed claim.

### Documentation and release surface

- **F28. The documentation calls Language 6 a candidate and presents
  rejected syntax.** (documentation, blocks the tag; re-read by this
  reviewer.) `README.md`, `docs/guides/choosing-keiro-dsl.md` ("Services
  requiring a stable language contract should stay on Language 5") and about
  twenty pages under `docs/user` and `docs/guides` say Language 6 is a
  candidate or that Languages 1 to 5 still execute, sometimes beside a sentence that
  says the opposite (`README.md` says "stable Language 6" 26 lines above
  "candidate"). Five further fenced examples in the user reference fail
  `check`.
  `docs/user/keiro-dsl-queues-and-read-models.md` and
  `agents/skills/keiro-dsl-authoring/NOTATION.md` show a standalone read
  model without `group =`, which the parser refuses; `NOTATION.md` says the
  legacy process form "is still accepted" and that `new` prints a Language 5
  starter. User pages still present `Keiro.Workflow.Awakeable.Compatibility`,
  `unmanagedReadModel`, the singleton rebuild lifecycle and the raw
  `WorkflowId` constructor. Version statements are frozen at 0.22.0.0 in
  `README.md` and eight user pages.
- **F29. There is no single Language 6 reference.**
  (documentation; reported by a delegated reader.)
  `docs/user/keiro-dsl-reference.md` is an index of deltas from Language 5
  across ten pages; `NOTATION.md` does not mention `discriminator from
  envelope`, fragments, extension points or `behavior-obligations`; neither
  contains a consolidated grammar. With one language, the reference should
  describe it directly.
- **F30. The Unreleased changelogs omit most of the 0.28 breaking surface.**
  (documentation, blocks the tag; re-read in part by this reviewer.)
  `keiro-test-support/CHANGELOG.md` Unreleased is empty although the exposed
  module `Keiro.Test.ReplayCompatibility` was deleted. About 45 removed
  `keiro-dsl` exports are unnamed (the changelog names two), as are the
  removed `Keiro.Workflow.Awakeable.Compatibility`, the changed
  `parseSleepPayload` and `dispatchDeduplicatedCommand` signatures, the
  removed deterministic-id probes and the new `ResumeRetiredIdentity`
  constructor. Several package changelogs have bullets outside the four
  required headings. `keiro/CHANGELOG.md` records IR-71 under the published
  0.27.0.0 section. This is the defect class REV-15, REV-17 and REV-20
  recorded, and nothing checks it mechanically.
- **F31. The 0.27 to 0.28 edge and the migration guide omit operator
  actions.** (documentation; read.) They do not cover F17 to F19, the
  disappearing `keiro.projection.lag` gauge, or the `outbox list` column
  shift.
- **F32. Codd history import and preflight still ship and are documented,
  and every test for them was deleted.** (test-coverage; reported by a
  delegated reader, deletion commit `1b06789d` confirmed.)
  `Keiro.Migrations.History.Codd`, `preflightFreshLedgerOverCodd` and
  `keiro-migrate import-codd-history` are live; their ten test cases, which
  used synthetic ledgers, and the legacy suite are gone. Plan 189 required moving the drills into the
  default suite first.
- **F33. Several gates check less than they claim.** (test-coverage;
  reported by a delegated reader.)
  `scripts/check-compatibility-retirement.py` treats a substring match in
  any file as a replacement assertion (requiring a whole test label instead
  refuses 21 of its 52 mappings, among them the one for the deleted
  codec-compare suite, which is "verified" by two import lines); `conformance-baseline.json` still
  lists primary languages 4, 5 and 6; 17 of 25 `keiro-dsl/test/*.sh` proofs
  are run by no recipe; `docs/corpus/keiro-dsl-corpus.md` describes the
  deleted corpus; `scaffold --codec-comparison` lost the only suite that
  compiled its output; three live diagnostic codes have no test.
- **F34. The candidate evidence predates the outbox change, and release
  gates are re-run to green.** (operability; reported by a delegated
  reader.) The 0.28 candidate evidence was committed on 2026-12-06; the
  outbox migration and claim SQL landed on 2026-12-08. Fifteen of 23
  retained gate manifests are not accepted (fourteen record a failed stage
  and one was interrupted), and 0.24.0.0 was tagged with
  three rejected manifests and a recorded waiver, while
  `keiro/bench/REGRESSION.md` says there is no retry-until-green loop. The
  outbox guard truncates the table before each scenario and so does not
  measure a claim against a large retained population.
- **F36. One `keiro-ops-http` test is racy and failed `just verify`.**
  (test-coverage; observed once by this reviewer.) "terminates a
  backpressured Warp delivery and recovers admission" in
  `keiro-ops-http/test/Main.hs` signals its `delivered` variable from inside
  the response callback and immediately requests `/health`, but the
  inspection permit is released only after that callback returns to the
  application's bracket. The test expected 200 and received 503 on the first
  run of this review, made while the delegated readers were loading the
  machine. See Evidence for the reruns.
- **F35. Tracking is stale.** (documentation, minor.) BUG-14 to BUG-19 say
  `fixedVersion: "unreleased"` and shipped in 0.27.0.0; BUG-3 to BUG-9 and
  BUG-13 are open and in no changelog; `docs/backlog.md` was last reconciled
  for 0.16.0.0; two fix plans reserve migration numbers 0033 and 0034 that
  shipped as other things.

## Guarantees

The owner asks of every review whether a guarantee was weakened.

| Guarantee | Verdict | Evidence |
| --- | --- | --- |
| Language-version capability gating | Held, and now vacuous | One registry entry holds every feature and capability; predecessor source and ledgers are refused before any write (`compatibility-retirement-test.sh removal`, reproduced for versions 5, 7 and unversioned). F10 records that the untaken arms are untested |
| Solver exactness | Not examined | No change to the symbolic lane was read; `keiro-dsl:tests` pass |
| Use-scoped fold identity | Held | `capabilityFoldSegment` and the runtime profile identifier are unchanged; the retained fold fingerprints pass in `keiro-dsl:tests` |
| Byte-identical generated and wire output | Held for current sources | The corpus and generated-name policies pass in `just verify`; F7 and F1 are cases with no fixture |
| Snapshot admission | Not examined | No snapshot code changed in the range |
| Replay of current-format events and journals | Held | Identity derivations unchanged for accepted input; frozen vectors retained; `CurrentEventReplaySpec` and `WorkflowContinuationSpec` keep the cases of the deleted suites |
| Replay of data 0.27 accepted | **Weakened** | F17 to F19: stored identities and three retired formats fail without a preflight |
| Performance no-regression | Not measured | No guard was run. By reading, the untraced command, step and dispatch paths gained no statement. Timer claim and fire, awakeable signal, child completion and all traced variants are covered by no default guard |

## What was examined and found sound

- **keiro-dsl front end.** Preamble selection and its diagnostics; the
  `reactions` and `group =` requirements; round trip of 518 fixtures; the
  `Optional`, `List` and `discriminator from envelope` contract rules;
  `validateWriteTerm`; input sources; fragment and extension-point rules;
  all eleven `new` starters pass `check`.
- **keiro-dsl back end.** Predecessor ledger refusal in standalone and
  workspace scaffolds; `diff` against predecessor source; `Diff` totality
  after BUG-15; guarded initial pairs after BUG-18; mapped queue imports;
  reaction timer dispatch. Topology bytes are RFC 8785 canonical, sorted on
  spelled keys, with no map iteration order reaching them; `--check`
  compares whole regenerated bytes; `keiro-ops` validates the schema id and
  vocabulary; HTTP serves the mounted bytes under admission, deadline and
  response cap.
- **Runtime.** Identity derivation for accepted input; the BUG-14 timer
  re-arm SQL and its rolling-deploy caveat; trace capture ordering; awakeable
  signal and child completion transactions; the instance upsert's terminal
  guard; the abstract read model; `keiro.cabal` keeps `Workflow.Identity`
  unexposed.
- **Outbox and inbox.** `enqueue_seq` used consistently; sequence gaps are
  harmless; commit-order inversion is possible, documented, and no worse
  than the previous `created_at` order; delegated no-op receipts resolve
  concurrent delivery to one insert and one duplicate.
- **HTTP limits.** Request, confirmation body, websocket frame and response
  caps; no mutation reachable by GET.
- **Release surface.** All eight packages are at 0.28.0.0 with consistent
  internal bounds; every bump across 0.22 to 0.27 matches the breakage in
  its package; migration numbers in each edge match the manifests; every
  declared test suite is run by a recipe.
- **REV-20's required items** were addressed under MasterPlan 46. Open by
  recorded decision: feeds re-verify the schema and re-encode snapshots on
  every refresh (ADR-56); confirmations are replayable; the standalone host
  opens a second store pool.

## Not examined

`Scaffold.hs` outside the cited regions (workflow fragments, read-model
query contracts, the inspector catalog); `Diff.hs` for the optional and
envelope contract rollout; `DiffReport.hs`, `MappedDiff.hs`, `ReplayImpact.hs`,
`WorkspaceDiff.hs`, `RuntimePackage.hs`; `Validate.hs` for mapped, nominal,
projection-catalog, router and workqueue rules; the topology JSON Schemas
against the emitter; `Keiro.ReadModel` rebuild runners; `Workflow/Instance.hs`
cancel, claim and revive bodies; `Workflow/Snapshot.hs`; `Feed/*`, `Views.hs`,
`Route.hs` and `Protocol.hs` in `keiro-ops-http`; the body of the 0.22
package changelogs against their diff; whether BUG-3, 4, 6, 7, 8, 9 and 13
are still present; `docs/adr`, `docs/terminology` and `docs/capabilities`;
any benchmark, query plan or compile of scaffolded output.

## Evidence

- `git rev-list --count a62850d3..HEAD` is 300; the tags `keiro-0.22.0.0`
  through `keiro-0.27.0.0` sit 46, 58, 95, 117, 127, 190 and 264 commits
  after the base. The range changes 5,551 files, most of them retained
  benchmark results and conformance fixtures; outside tests and fixtures it
  changes 177 Haskell, Cabal and SQL files (11,244 insertions, 7,480
  deletions).
- `nix develop -c just verify` at the reviewed commit, run while the five
  delegated readers were loading the machine: the
  static gates, the three mapped proofs, `process-compose-check`,
  `jitsurei-verify`, `cabal build all`, `keiro-test-support-test` (2
  examples), `workflow-recording-test` (9), `keiro-test` (831),
  `keiro-retention` (30), `keiro-pgmq-test` (83, 2 pending) and
  `keiro-ops-test` (73, 3 pending) passed, and `keiro-ops-http-test` failed
  one of 72 examples: "terminates a backpressured Warp delivery and recovers
  admission" expected status 200 and received 503 at `test/Main.hs:770`
  (seed 681851153). The recipe stops at the first failing suite.
- The remaining steps were then run in the same shell with the readers
  finished: `keiro-ops-http-test` passed (72 examples, 1 pending); all 34
  `keiro-dsl:tests` suites passed, `keiro-dsl-test` with 968 examples;
  `jitsurei-test` (29) and `jitsurei-ops-http-test` (5) passed and the
  jitsurei diagrams are up to date; `adr-validate`, `research-validate`,
  `capabilities-validate`, `bug-reports-validate`,
  `user-documentation-validate`, `terminology-validate`, `extension-policy`,
  `dsl-api-boundaries`, `topology-schema-validate`, `keiro-reexports`,
  `record-migration-policy`, `generated-name-policy`,
  `conformance-corpus-policy`, `compatibility-retirement-policy`,
  `process-reaction-proof`, `service-package-proof`, `initial-hole-proof`
  and `checked-mapping-adoption` each exited 0; `keiro-migrations-test`
  passed (33 examples). `reviews-validate` passes with this record in the
  bundle (21 concepts).
- The failing test was then run alone six times on the quiet machine
  (`cabal test keiro-ops-http-test --test-options="-m backpressured"`): five
  passes and one failure. The race is in the test, as F36 describes.
- DSL reproductions used the `keiro-dsl` 0.28.0.0 executable built from the
  reviewed sources, on scratch inputs outside the repository. From `keiro-dsl
  new process`: `check` printed `OK` and exited 0 after each of `target
  Nope`, `correlate input.nonexistent`, `category "incident-saga:x y"`,
  `max-attempts 0`, `via totallyBogus` and `projections [ nope ]`; `scaffold`
  of the first and third together exited 0 and wrote the two lines quoted in
  F1 to `Generated/MyService/IncidentProcess/Process.hs`. A valid aggregate
  followed by `rebuild-group things { }` failed with the message quoted in
  F2. A `domain-outcomes` aggregate with one accepted transition passed
  `check`, and its scaffolded `EventStream.hs` contains the classifier
  quoted in F7.
- No benchmark guard, `just release-gate`, query plan or compile of
  scaffolded scratch output was run.
