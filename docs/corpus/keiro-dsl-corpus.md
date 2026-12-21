# keiro-dsl conformance corpus

Worked examples of the typed-spec toolchain: the curated fixtures below, every compiled
conformance component, and every mutation and gate script. Paths are relative to the keiro-dsl
package in the Keiro repository. Start with a fixture, then use its negative or diff variants to
see the exact diagnostic and evolution rules. The repository's
[corpus check](../../scripts/check-corpus-document.py) (recipe `corpus-document-policy`) fails
when this page names a path that does not exist, leaves out a compiled suite or a script, or
describes a retired source language.

## Source language

Language 6 is the only source language. Keiro 0.28.0.0 retired every earlier one; the
[retirement manifest](../maintenance/pre-1.0-compatibility-retirement.json) maps each retired
case to the Language 6 test that replaced it. `test/conformance-baseline.json` lists every
compiled suite and its sources, and the checker compares fresh scaffold plans with the committed
generated-module and ledger inventories.

The suites exercise delegated inbox receipts, guarded reactions, timer identities, accepted-only
fan-out, partial target-success recovery, catalog-aware queries and rebuilds, router redelivery
and workflow generation changes against PostgreSQL.

## Source-selection refusals

These fixtures are the only sources outside Language 6, and each must be refused:

| Fixture | Refusal |
| --- | --- |
| `test/fixtures/language-6-process-reactions-required.keiro` | Language 6 requires process reactions |
| `test/fixtures/language-6-readmodel-group-required.keiro` | Language 6 requires a projection group |
| `test/fixtures/language-duplicate.keiro` | current source-selection refusal |
| `test/fixtures/language-legacy.keiro` | current source-selection refusal |
| `test/fixtures/language-malformed.keiro` | current source-selection refusal |
| `test/fixtures/language-misplaced.keiro` | current source-selection refusal |
| `test/fixtures/language-v1.keiro` | current source-selection refusal |
| `test/fixtures/language-zero.keiro` | current source-selection refusal |

## Core fixture inventory

This curated inventory covers the primary feature, negative and evolution surfaces. Names such
as `test/fixtures/reservation-v2.keiro` describe event-schema evolution, not the source language.
The complete fixture set has 435 source files as of 2026-12-11.

| Fixture | Role / primary coverage |
| --- | --- |
| `test/fixtures/mapped-register-construction.keiro` | target initial and versioned unary mapped writes under generated guard ownership |
| `test/fixtures/natural-wrapper-writes.keiro` | checked arithmetic on consumer-owned Natural wrappers in aggregate writes |
| `test/fixtures/aggregate-bad-refs.keiro` | negative aggregate register, command, and write references |
| `test/fixtures/behavior-complete.keiro` | complete finite behavior inventory: later/terminal cells, guarded siblings, no-op, generated command identity, and replay-only twin |
| `test/fixtures/behavior-complete-workspace/service.keiro-workspace` | the same behavior inventory split across attributable workspace members |
| `test/fixtures/contract-bump-fieldadd.keiro` | additive contract field with schema-version bump |
| `test/fixtures/contract-discriminator.keiro` | contract discriminator evolution |
| `test/fixtures/contract-eventadd.keiro` | additive contract event evolution |
| `test/fixtures/contract-eventdrop.keiro` | breaking contract event removal |
| `test/fixtures/contract-fieldadd.keiro` | contract field addition without a version bump |
| `test/fixtures/contract-fieldtype.keiro` | breaking contract field-type evolution |
| `test/fixtures/contract-topic.keiro` | breaking contract topic evolution |
| `test/fixtures/contract.keiro` | valid contract topics, events, fields, and codecs |
| `test/fixtures/dispatch-dedup-bad-field.keiro` | negative dispatch dedupe payload field reference |
| `test/fixtures/dispatch-dedup-ghost-queue.keiro` | negative dispatch dedupe queue reference |
| `test/fixtures/duplicate-names.keiro` | duplicate declarations and generated-name collision diagnostics |
| `test/fixtures/emit-badevent.keiro` | negative emit mapping to an undeclared contract event |
| `test/fixtures/emit-derive.keiro` | emit derivation evolution |
| `test/fixtures/emit-mapchange.keiro` | breaking emit status-map evolution |
| `test/fixtures/emit-noskip.keiro` | negative emit map without `_ => skip` |
| `test/fixtures/emit-ordering.keiro` | publisher ordering-policy evolution |
| `test/fixtures/emit-outboxfield.keiro` | publisher/outbox identity evolution |
| `test/fixtures/emit-topic-mismatch.keiro` | negative emit event/topic affinity |
| `test/fixtures/emit.keiro` | valid contract, emit, and publisher vertical |
| `test/fixtures/hospital-surge-badref.keiro` | negative process saga/target/fire reference |
| `test/fixtures/hospital-surge-clock.keiro` | negative sampled timer deadline |
| `test/fixtures/hospital-surge-inputtype.keiro` | process input-shape evolution |
| `test/fixtures/hospital-surge-procname.keiro` | process stable-name evolution |
| `test/fixtures/hospital-surge.keiro` | valid process, timer, saga category, and worker policies |
| `test/fixtures/incident-paging/incident-paging.keiro` | valid readmodel-backed router plus target aggregate |
| `test/fixtures/intake-decode.keiro` | inbox decode-posture evolution |
| `test/fixtures/intake-dedupekey.keiro` | inbox dedupe-identity evolution |
| `test/fixtures/intake-dedupepolicy.keiro` | inbox dedupe-policy evolution |
| `test/fixtures/intake-dup-retry.keiro` | negative duplicate-as-retry inversion |
| `test/fixtures/intake-dup-row.keiro` | negative duplicate disposition outcome |
| `test/fixtures/intake-incomplete.keiro` | negative incomplete inbox disposition table |
| `test/fixtures/intake-pf-retry.keiro` | negative previously-failed-as-retry inversion |
| `test/fixtures/intake-topic-mismatch.keiro` | negative intake event/topic affinity |
| `test/fixtures/intake.keiro` | valid contract and inbox intake vertical |
| `test/fixtures/intake-delegated.keiro` | delegated intake and generated no-Store runner |
| `test/fixtures/intake-delegated-noop.keiro` | delegated intake plus an outcome-enabled aggregate whose command has a typed no-op edge |
| `test/fixtures/mapped-workqueue.keiro` | mapped workqueue payload with nested structural, opaque, nullable, required-key, and explicit Json coverage |
| `test/fixtures/mapped-readmodel.keiro` | typed read-model input/result contract with direct, nested, shared, and unused mapped declarations |
| `test/fixtures/mapped-readmodel-workspace/service.keiro-workspace` | two-member workspace proving cross-member query-contract type resolution and ownership |
| `test/fixtures/operation-ghost-aggregate.keiro` | negative command operation aggregate reference |
| `test/fixtures/operation-signal-value.keiro` | negative signal/await value-type mismatch |
| `test/fixtures/order.keiro` | minimal register-free aggregate smoke fixture |
| `test/fixtures/process-reactions.keiro` | guarded and no-action generated reaction managers |
| `test/fixtures/process-reactions-*.keiro` | reaction input totality, guard, acceptance, mapping, timer-reference, fingerprint/version, arm-order, and fan-out validation/diff boundaries |
| `test/fixtures/process-timers.keiro` | typed reaction timers, schedule modes, cancellation, and firing |
| `test/fixtures/process-timers-{identity,payload}-changed.keiro` | timer identity and pending-payload evolution boundaries |
| `test/fixtures/process-state-authority.keiro` | accepted-only fan-out and partial-success recovery |
| `test/fixtures/projection-catalog.keiro` | target/group/owner/query catalog with versioned external-read lowering plus inline, async, clear, preserve, aggregate, and category coverage |
| `test/fixtures/readmodel-dispatch-unresolved.keiro` | negative dispatch readmodel and column references |
| `test/fixtures/readmodel-query-unresolved.keiro` | negative query readmodel and consistency references |
| `test/fixtures/readmodel-runtime.keiro` | valid standalone readmodel runtime scaffold |
| `test/fixtures/readmodel-shape-drift.keiro` | negative captured shape and column-type validation |
| `test/fixtures/readmodel-strong-inline.keiro` | negative strong inline readmodel |
| `test/fixtures/readmodel.keiro` | valid readmodels, projection, query, workqueue, and dispatch |
| `test/fixtures/reservation-bad-command.keiro` | negative aggregate command reference |
| `test/fixtures/reservation-clock.keiro` | negative wall-clock sampling in a transition |
| `test/fixtures/reservation-cmdfieldtype.keiro` | command-derived event field-type evolution |
| `test/fixtures/reservation-deprecated.keiro` | deprecated event still emitted on the write path |
| `test/fixtures/reservation-enumadd.keiro` | additive enum constructor evolution |
| `test/fixtures/reservation-enumdrop.keiro` | breaking enum constructor removal |
| `test/fixtures/reservation-enumwire.keiro` | breaking enum wire-spelling change |
| `test/fixtures/reservation-fieldadd.keiro` | event field added without a version bump |
| `test/fixtures/reservation-fieldremove.keiro` | event field removed at the same version |
| `test/fixtures/reservation-fieldtype.keiro` | breaking event field-type change |
| `test/fixtures/reservation-idprefix.keiro` | id-prefix evolution |
| `test/fixtures/reservation-no-statusmap.keiro` | negative missing total status map |
| `test/fixtures/reservation-projection.keiro` | projection evolution |
| `test/fixtures/reservation-snapshot.keiro` | valid snapshot policy and captured codec identity |
| `test/fixtures/reservation-v2-noupcast.keiro` | negative v2 event without an upcaster |
| `test/fixtures/reservation-v2.keiro` | valid v2 event and contiguous upcaster |
| `test/fixtures/reservation-v3-dangling.keiro` | negative dangling v1-to-v3 upcaster chain |
| `test/fixtures/reservation-wire.keiro` | wire-policy evolution |
| `test/fixtures/reservation-work-dedupkey.keiro` | dispatch dedupe-key evolution |
| `test/fixtures/reservation-work-df-retry.keiro` | negative decode-failure-as-retry inversion |
| `test/fixtures/reservation-work-divergent.keiro` | negative captured physical queue drift |
| `test/fixtures/reservation-work-fieldtype.keiro` | workqueue payload field-type evolution |
| `test/fixtures/reservation-work-fifo-nokey.keiro` | negative FIFO queue without a group key |
| `test/fixtures/reservation-work-key-unordered.keiro` | negative group key on an unordered queue |
| `test/fixtures/reservation-work-optfield.keiro` | optional workqueue payload field evolution |
| `test/fixtures/reservation-work-partitioned-empty.keiro` | negative empty partition fixture |
| `test/fixtures/reservation-work-rename.keiro` | queue identity evolution |
| `test/fixtures/reservation-work-reqfield.keiro` | required workqueue payload field evolution |
| `test/fixtures/reservation-work-retarget.keiro` | dispatch queue retargeting |
| `test/fixtures/reservation-work-sf-deadletter.keiro` | negative store-failure-as-dead-letter inversion |
| `test/fixtures/reservation-work-unlogged.keiro` | unlogged durability warning |
| `test/fixtures/reservation-work-wirename.keiro` | workqueue payload wire-name evolution |
| `test/fixtures/reservation-work.keiro` | valid readmodel, workqueue, ordering, and dispatch vertical |
| `test/fixtures/reservation.keiro` | canonical aggregate, guard, status-map, codec, and projection |
| `test/fixtures/rule-bad-domain.keiro` | negative unresolved rule domain |
| `test/fixtures/rule-not-total.keiro` | negative rule totality, constructor, clock, and atom checks |
| `test/fixtures/statusmap-dangling.keiro` | negative dangling status-map event names |
| `test/fixtures/statusmap-dup-key.keiro` | negative duplicate status-map key |
| `test/fixtures/subscription.keiro` | cold-start aggregate authored from the skill |
| `test/fixtures/surge-service.keiro` | full process-service scaffold source |
| `test/fixtures/transfer-routing.keiro` | fresh-agent aggregate + hospital-load readmodel + dead-lettering router cold-start |
| `test/fixtures/workflow-body.keiro` | workflow body evolution |
| `test/fixtures/workflow-can-mid.keiro` | negative non-terminal/nested `continueAsNew` |
| `test/fixtures/workflow-continue-seed-v2.keiro` | breaking continuation seed evolution |
| `test/fixtures/workflow-continue.keiro` | valid terminal `continueAsNew` |
| `test/fixtures/workflow-dup-label.keiro` | negative duplicate replay label |
| `test/fixtures/workflow-evolution-diff.keiro` | workflow patch/body diff target |
| `test/fixtures/workflow-evolution.keiro` | valid patch and continuation runtime declarations |
| `test/fixtures/workflow-idfield.keiro` | workflow id-source evolution |
| `test/fixtures/workflow-inputfield.keiro` | workflow input-shape evolution |
| `test/fixtures/workflow-output.keiro` | workflow output-shape evolution |
| `test/fixtures/workflow-patch-colon.keiro` | negative reserved colon in a patch id |
| `test/fixtures/workflow-patch-dup.keiro` | negative duplicate nested patch id |
| `test/fixtures/workflow-rename.keiro` | workflow stable-name evolution |
| `test/fixtures/workflow-signal-mismatch.keiro` | negative signal without a matching await |
| `test/fixtures/workflow-stepadd.keiro` | workflow journal-step addition |
| `test/fixtures/workflow-unresolved-fields.keiro` | negative workflow id and sleep input fields |
| `test/fixtures/workflow.keiro` | valid workflow, all operation shapes, readmodel, and aggregate |
| `test/fixtures/workqueue-dlq-divergent.keiro` | negative captured DLQ drift |
| `test/fixtures/workqueue-dup-row.keiro` | negative duplicate workqueue disposition outcome |
| `test/fixtures/workqueue-fifo-heads.keiro` | Language 6 strict grouped-head FIFO parsing, scaffolding, and diff evolution |
| `test/fixtures/workqueue-group-key-change.keiro` | breaking group-key evolution |
| `test/fixtures/workqueue-hashed-logical.keiro` | long logical queue name and hashed physical derivation |
| `test/fixtures/workqueue-incomplete.keiro` | negative incomplete workqueue disposition table |
| `test/fixtures/workqueue-ordering-change.keiro` | breaking ordering-policy evolution |
| `test/fixtures/workqueue-policy-base.keiro` | baseline ordering/provisioning diff fixture |
| `test/fixtures/workqueue-provision-change.keiro` | breaking provisioning evolution |
| `test/fixtures/workqueue-table-divergent.keiro` | negative captured backing-table drift |
| `test/fixtures/workqueue-uppercase-logical.keiro` | uppercase logical name normalization parity |

## Compiled suites

| Component | Proves |
| --- | --- |
| `test/conformance-aggregates-language6/` (`keiro-dsl-conformance-aggregates-language6`) | seven aggregate corpora in one suite: scalar ledger, scalar expressions, complete behavior, import-name collisions, nominal scalars, structural codecs and the v2 reservation upcaster; each generated harness must pass, and the behavior report must reconcile every obligation |
| `test/conformance-projections-language6/` (`keiro-dsl-conformance-projections-language6`) | the mapped read-model contract and the projection catalog: typed query input and result, inline, async, clear and preserve targets, category decoding and rebuild |
| `test/conformance-skeletons-language6/` (`keiro-dsl-conformance-skeletons-language6`) | every distinct skeleton scaffolds and compiles with the current package set |
| `test/conformance-workflow-fragment/` (`keiro-dsl-conformance-workflow-fragment`) | a pure recording of a hand-written workflow fragment matches the generated ordered journal declarations |
| `test/conformance-mapped-structural-enum-equality/` (`keiro-dsl-conformance-mapped-structural-enum-equality`) | exact finite structural enum equality, literals, model reconstruction, total-binding conformance and replay |
| `test/conformance-initial-guarded-pair/` (`keiro-dsl-conformance-initial-guarded-pair`) | guarded transitions for one command out of the initial state share one probe, and register-only guards compile without unused names (BUG-17, BUG-18, BUG-19) |
| `test/conformance-replay-disjointness/` (`keiro-dsl-conformance-replay-disjointness`) | characterizes which same-event guarded pairs Keiki default validation reports as ambiguous (IR-68) |
| `test/conformance-mapped-register-construction/` (`keiro-dsl-conformance-mapped-register-construction`) | guarded target initial and mapped lift construction with complete register replay |
| `test/conformance-natural-wrapper-writes/` (`keiro-dsl-conformance-natural-wrapper-writes`) | checked Natural wrapper writes with binding agreement, complete register replay and solver evidence |
| `test/conformance-keyword-segments/` (`keiro-dsl-conformance-keyword-segments`) | keyword-segment naming, catalog-aware query and rebuild, and reservation queue runtime and wire proof |
| `test/conformance-history-dependent-holes/` (`keiro-dsl-conformance-history-dependent-holes`) | history-backed initial-hole acceptance, exact live/replay-only attribution, and persisted-codec replay proof for BUG-10 |
| `test/conformance-workspace-nominals/` (`keiro-dsl-conformance-workspace-nominals`) | cross-member structural nominal ownership proof |
| `test/conformance-structural-nominals/` (`keiro-dsl-conformance-structural-nominals`) | structural nominal admission proof |
| `test/conformance-id-admission-domains/` (`keiro-dsl-conformance-id-admission-domains`) | explicit UUIDv5-or-v7 admission across aggregate, structural, keyed-map, queue, and contract boundaries |
| `test/conformance-checked-mapping-replay/` (`keiro-dsl-conformance-checked-mapping-replay`) | integrated retained-history proof for checked dates, text sets, base16 bytes, UUIDv5-or-v7 identities, consumer bindings, aggregate replay, workflow journals, and process recovery observations |
| `test/conformance-bare-containers/` (`keiro-dsl-conformance-bare-containers`) | direct optional, list, text-map, nested nominal and replay proof |
| `test/conformance-calendar-days/` (`keiro-dsl-conformance-calendar-days`) | full-carrier calendar-day codec, generated surface, replay, and wire normalization proof |
| `test/conformance-refined-base16/` (`keiro-dsl-conformance-refined-base16`) | checked base16-byte refinement, generated surface, replay, and wire normalization proof |
| `test/conformance-structural-text-sets/` (`keiro-dsl-conformance-structural-text-sets`) | structural text-set codec, normalization, generated surface, and strict replay proof |
| `test/conformance-contract-declared-id/` (`keiro-dsl-conformance-contract-declared-id`) | declared generated-ID and consumer-bound-ID contract proof |
| `test/conformance-contract-list-fields/` (`keiro-dsl-conformance-contract-list-fields`) | list fields of declared, consumer-bound, literal TypeID, text, and int elements in a public contract |
| `test/conformance-contract-foreign-event/` (`keiro-dsl-conformance-contract-foreign-event`) | optional fields of declared, literal TypeID, text, and int scalars and a contract discriminated by the envelope event type |
| `test/conformance-contract-rollout/` (`keiro-dsl-conformance-contract-rollout`) | two contract revisions scaffolded under Before and After module roots decode each other's output in the rollout order keiro-dsl diff reports |
| `test/conformance-intake-delegated/` (`keiro-dsl-conformance-intake-delegated`) | delegated and transactional inbox dispositions, dedupe-only receipts, and publisher policy |
| `test/conformance-intake-delegated-noop/` (`keiro-dsl-conformance-intake-delegated-noop`) | delegated intake covering accepted, rejected, and no-op domain commands and their receipts against PostgreSQL |
| `test/conformance-workflow-language6/` (`keiro-dsl-conformance-workflow-language6`) | one workflow corpus proves facts, generated await signalling and hand-written continuation across generations |
| `test/conformance-process-reactions/` (`keiro-dsl-conformance-process-reactions`) | guarded reactions, no-action worker acknowledgement, target fan-out, and durable redelivery proof |
| `test/conformance-process-timers/` (`keiro-dsl-conformance-process-timers`) | typed timer payload, rearm/once/cancel accounting, and deterministic firing proof |
| `test/conformance-process-state-authority/` (`keiro-dsl-conformance-process-state-authority`) | saga acceptance authority, accepted-only fan-out, no-advance, and partial-success recovery proof |
| `test/conformance-topology-machine/` (`keiro-dsl-conformance-topology-machine`) | proof that the exported topology machine equals the generated keiki transducers, including a process saga |
| `test/conformance-router-language6/` (`keiro-dsl-conformance-router-language6`) | custom and declarative routers with one catalog and aggregate, covering selection, target identity, redelivery, and conflict against PostgreSQL |

## Mutation and gate scripts

Every script runs in `just verify` through the recipe named in the last column, except the two
under `release-falsification-proofs`, which only the release gate's correctness stage
(`_release-verify`) runs. Each one must leave the keiro-dsl test tree exactly as it found it.

| Script | Shows | Recipe |
| --- | --- | --- |
| `test/aggregate-scalar-expression-mutation-test.sh` | arithmetic, generated guard and write, explicit-Hole envelope and fold, and verification mutations fail by name; fresh scaffolding restores exact bytes (it includes the case "generated guard is bypassed") | `dsl-falsification-proofs` |
| `test/aggregate-scalars-mutation-test.sh` | a dishonest `Natural` event persistence fails the named replay-safety register boundary | `dsl-falsification-proofs` |
| `test/behavior-complete-mutation-test.sh` | missing, dishonest, wrong-command, misattributed, codec, register and generated-output mutations fail exact behavior obligations | `release-falsification-proofs` |
| `test/checked-mapping-adoption-test.sh` | a consumer adopts checked mappings with the built CLI and the generated service still builds | `checked-mapping-adoption` |
| `test/compatibility-retirement-test.sh` | current single-file and workspace scaffolds keep the ledger and Hole bytes, and obsolete ledgers are refused without writing | `compatibility-retirement-policy` |
| `test/consumer-enum-literal-sampling-test.sh` | a consumer enum compared with a qualified literal compiles under `-Werror` and the harness samples by canonical key, not fixture order | `consumer-enum-literal-proof` |
| `test/diff-test.sh` | `keiro-dsl diff --since` against real git history: unsafe evolution blocks the merge as BREAKING, versioned or upcast evolution is ADDITIVE | `dsl-falsification-proofs` |
| `test/domain-command-outcome-mutation-test.sh` | changing the selected typed rejection reason or decision kind fails behavior conformance, and invalid clauses fail source validation | `dsl-falsification-proofs` |
| `test/history-dependent-holes-mutation-test.sh` | each of eight invalid initial-Hole witnesses fails the harness by name (BUG-10) | `initial-hole-proof` |
| `test/mapped-queue-mutation-test.sh` | reversing an ordered-list binding or removing a nested queue field encoder or decoder turns the mapped queue gate red | `dsl-falsification-proofs` |
| `test/mapped-readmodel-mutation-test.sh` | changing the query input type, deleting the result alias, altering a nested binding or restoring a stale alias turns the mapped read-model gate red | `dsl-falsification-proofs` |
| `test/mapped-register-construction-mutation-test.sh` | nine named negative gates for cases, lift identity, recovery, generated guards and slots, write-only placement, recursive projections and exclusive ownership; restores bytes and reruns green | `mapped-register-construction-proof` |
| `test/natural-wrapper-writes-mutation-test.sh` | named negative gates for a dishonest binding, a bounded wrapper, a wrong witness or result type and generated arithmetic; works on a copy | `natural-wrapper-writes-proof` |
| `test/mapped-structural-enum-equality-mutation-test.sh` | each dishonest binding or under-declared key reaches its specific runtime assertion | `mapped-structural-enum-equality-proof` |
| `test/mapped-surface-mutation-test.sh` | transposing the structural binding authority or removing a queue encoder arm turns its named integrated gate red | `release-falsification-proofs` |
| `test/process-hydration-test.sh` | opt-in probes distinguish saga hydration, acceptance witnesses and target hydration for fan-out, replay, no-advance and conflict retries | `process-reaction-proof` |
| `test/process-reaction-mutation-test.sh` | changed guards, dropped timer payload fields, wrong commands and wrong timer or dispatch identities redden generated reaction facts | `process-reaction-proof` |
| `test/projection-supply-mutation-test.sh` | duplicating a shared owner's inline handler per query, or keeping only the first supplier, reddens projection-catalog conformance | `dsl-falsification-proofs` |
| `test/router-mutation-test.sh` | changing the custom router rejection policy or admitting a zero-capacity declarative recipient fails the named runtime assertion | `dsl-falsification-proofs` |
| `test/source-anchor-mutation-test.sh` | moving a behavior source anchor makes the failing witness report the moved file, line and column; every touched file is restored | `dsl-falsification-proofs` |
| `test/structural-mutation-test.sh` | binding, fixture-coverage and generated mapped-state event omissions fail their structural and replay gates | `dsl-falsification-proofs` |
| `test/structural-nominal-key-ordering-mutation-test.sh` | reversing a consumer identifier's `Ord` instance compiles and turns the named key-ordering assertion red | `dsl-falsification-proofs` |
| `test/structural-nominal-mutation-test.sh` | bypassing the generated-ID parser turns the named negative admission assertion red | `dsl-falsification-proofs` |
| `test/workflow-mutation-test.sh` | changing a generated patch or await key reddens the workflow proof | `dsl-falsification-proofs` |

## Reference fills

Generated trees under each suite's Generated directory are raw scaffold output and are pinned
byte-for-byte where the suite supports regeneration. Hand-owned modules next to those trees are
the worked fills. Useful starting points:

- `test/conformance-aggregates-language6/v2/HospitalCapacity/Reservation/Holes.hs` for a typed transition-output mapping and projection apply beside a generated transducer.
- `test/conformance-aggregates-language6/behavior-complete/BehaviorComplete/Journey/BehaviorHoles.hs` for a complete typed behavior-witness list spanning later states, terminal rejections and replay-only history.
- `test/conformance-process-reactions/ProcessReactions/IncidentReaction/ProcessHoles.hs` for the sole typed decoder Hole beside a generated reaction manager and worker.
- `test/conformance-process-timers/ProcessTimers/IncidentTimers/ProcessHoles.hs` for typed timer payloads beside generated rearm, once and cancel lowering.
- `test/conformance-process-state-authority/IncidentResponse/IncidentEscalation/ProcessHoles.hs` for saga acceptance that owns accepted-only fan-out.
- `test/conformance-router-language6/TransferRouting/ManualHospitalRouter/RouterHoles.hs` for a custom resolver and target-keyed router.
- `test/conformance-router-language6/TransferRouting/HospitalLoad/ReadModelHoles.hs` for schema-qualified read-model SQL.
- `test/conformance-projections-language6/projection-catalog/CatalogDemo/ProjectionCatalog/ProjectionCatalogHoles.hs` for separate live and replay applies, a total category decoder, and event-id dedupe under one generated catalog.
