set shell := ["zsh", "-cu"]

pg_host := env_var_or_default("PGHOST", "db")
pg_data := env_var_or_default("PGDATA", "db/db")
pg_log := env_var_or_default("PGLOG", "db/postgres.log")
pg_user := env_var_or_default("PGUSER", `whoami`)
pg_database := env_var_or_default("PGDATABASE", "keiro")
jitsurei_database := env_var_or_default("JITSUREI_DATABASE", "jitsurei")

[group('meta')]
default:
    just --list

[group('meta')]
verify:
    python3 scripts/release_workflow.py locked -- just _verify

# release-static runs first: its checks take under a minute and need no build,
# so a stale inventory or an invalid document fails before the long Haskell
# build and test run instead of after it.
[private]
_verify: release-static dsl-falsification-proofs mapped-structural-enum-equality-proof consumer-enum-literal-proof mapped-register-construction-proof natural-wrapper-writes-proof process-compose-check jitsurei-verify haskell-verify doc-keiro-examples adr-validate research-validate capabilities-validate reviews-validate bug-reports-validate user-documentation-validate terminology-validate extension-policy dsl-api-boundaries topology-schema-validate keiro-reexports record-migration-policy generated-name-policy conformance-corpus-policy compatibility-retirement-policy process-reaction-proof service-package-proof initial-hole-proof checked-mapping-adoption
    cabal test keiro-migrations-test

# Run before compilation. Registry reachability and generated inventories must
# not first be discovered after the test suites finish.
[group('meta')]
release-static: terminology-validate record-migration-policy adr-validate research-validate capabilities-validate reviews-validate bug-reports-validate user-documentation-validate extension-policy dsl-api-boundaries keiro-reexports corpus-document-policy changelog-exports
    scripts/check-generated-name-policy.sh --paths-only
    python3 -m unittest discover -s scripts/tests -p 'test_release*.py'
    python3 -m unittest discover -s scripts/tests -p test_bench_guard.py

[group('meta')]
release-prepare:
    python3 scripts/release_workflow.py prepare

[group('meta')]
release-preflight:
    python3 scripts/release_workflow.py preflight

[group('meta')]
release-artifacts:
    python3 scripts/release_workflow.py artifacts

[group('meta')]
release-consumer mode:
    python3 scripts/release_consumer.py {{mode}}

[group('meta')]
release-ready manifest:
    python3 scripts/release_workflow.py ready {{manifest}}

# Strict OKF enforcement for the architecture-decision bundle (docs/adr,
# registered as OKF bundle "adrs" in mori.dhall). Fails on any profile
# deviation, missing required/recommended frontmatter, malformed/duplicate
# docId, or stale log.md.
[group('docs')]
adr-validate:
    okf validate docs/adr --strict --profile docs/adr/profile.dhall --profile-enforce --log-enforce

[group('meta')]
extension-policy:
    scripts/check-extension-policy.sh

[group('meta')]
dsl-api-boundaries:
    python3 scripts/check-keiro-dsl-api-boundaries.py

# Validate every committed service-topology golden document against the JSON
# Schema its own `schema` field names (docs/user/schemas/).
[group('meta')]
topology-schema-validate:
    scripts/check-topology-schemas.sh

# A consumer of a generated service is expected to need one direct `keiro`
# dependency, but the scaffolder emits `keiro-core` imports as string literals,
# so nothing forces `keiro` to re-export a newly exposed module. The in-repo
# conformance suites depend on keiro-core directly and cannot catch it. This
# gap shipped in 0.7.0.0 and was caught only at the 0.18.0.0 release gate.
[group('meta')]
keiro-reexports:
    python3 scripts/check-keiro-reexports.py
    python3 -m unittest discover -s scripts/tests -p test_keiro_reexports.py

# Repository-only migration inventories and omission detectors. This policy
# identifies serialized surfaces for review; exact byte contracts live in the
# package test goldens.
[group('meta')]
record-migration-policy:
    python3 scripts/generate-record-migration-manifests.py --check

[group('meta')]
generated-name-policy:
    scripts/check-generated-name-policy.sh

[group('haskell')]
corpus-regen:
    python3 scripts/release_workflow.py locked -- cabal run -v0 keiro-dsl-corpus-regen -- regenerate

[group('meta')]
conformance-corpus-policy:
    scripts/check-conformance-corpus.sh

# Every removed exposed module or export, and every changed exported signature,
# since the last release tag must be named in the open changelog section; the
# changelogs keep their four headings and published sections stay unedited.
# Reads files only (one git cat-file process); joins release-static in plan 364 M8.
# Runs every fenced `keiro` example in the documentation through the built
# keiro-dsl. It needs a compiled executable, so it follows haskell-verify in
# _verify and cannot join release-static, which runs before compilation.
[group('docs')]
doc-keiro-examples:
    python3 scripts/check-doc-keiro-examples.py --keiro-dsl "$(cabal list-bin -v0 keiro-dsl:exe:keiro-dsl)" --max-clause 27 --require-top-level docs/user/keiro-dsl-reference.md
    python3 -m unittest discover -s scripts/tests -p test_doc_keiro_examples.py

[group('meta')]
changelog-exports *args:
    python3 scripts/check-changelog-exports.py {{args}}
    python3 -m unittest discover -s scripts/tests -p test_changelog_exports.py

# The corpus page is hand-written; this keeps it naming only files that exist,
# every compiled suite and script, and no retired source language. Files only.
[group('meta')]
corpus-document-policy:
    python3 scripts/check-corpus-document.py
    python3 -m unittest discover -s scripts/tests -p test_corpus_document.py

# Falsification scripts with no recipe of their own. Each must turn its named
# gate red and leave the keiro-dsl test tree exactly as it found it.
[group('meta')]
dsl-falsification-proofs:
    scripts/run-falsification-proofs.sh \
        aggregate-scalar-expression-mutation-test.sh \
        aggregate-scalars-mutation-test.sh \
        source-anchor-mutation-test.sh \
        structural-mutation-test.sh \
        domain-command-outcome-mutation-test.sh \
        mapped-queue-mutation-test.sh \
        mapped-readmodel-mutation-test.sh \
        projection-supply-mutation-test.sh \
        router-mutation-test.sh \
        workflow-mutation-test.sh \
        structural-nominal-mutation-test.sh \
        structural-nominal-key-ordering-mutation-test.sh \
        diff-test.sh

# The two slowest falsification scripts (about 16 minutes together; one rebuilds
# the keiro-dsl library four times). The owner moved them out of `verify` on
# 2026-12-11; every release-gate correctness stage still runs them.
[group('meta')]
release-falsification-proofs:
    scripts/run-falsification-proofs.sh \
        mapped-surface-mutation-test.sh \
        behavior-complete-mutation-test.sh

# The release gate's correctness stage: all of `verify` plus the release-only proofs.
_release-verify: _verify release-falsification-proofs

[group('meta')]
compatibility-retirement-policy:
    python3 scripts/check-compatibility-retirement.py docs/maintenance/pre-1.0-compatibility-retirement.json
    python3 -m unittest discover -s scripts/tests -p test_compatibility_retirement.py
    bash keiro-dsl/test/compatibility-retirement-test.sh removal

[group('meta')]
initial-hole-proof:
    bash keiro-dsl/test/history-dependent-holes-mutation-test.sh

[group('meta')]
process-reaction-proof:
    bash keiro-dsl/test/process-reaction-mutation-test.sh
    bash keiro-dsl/test/process-hydration-test.sh

# A changed workflow fact must compile and fail with its exact runtime
# diagnostic while the accepted Expectations.hs stays untouched, then pass once
# restored. Builds against the sibling keiro and keiro-core sources in a
# persistent, locked area under dist-conformance/service-package.
[group('meta')]
service-package-proof:
    python3 scripts/check-service-package-mutation.py

# The full gate already exercises these components through haskell-test.
[group('haskell')]
current-replay-proof:
    cabal test keiro-dsl:keiro-dsl-conformance-checked-mapping-replay --test-show-details=direct
    cabal test keiro:keiro-test --test-show-details=direct --test-options='--match "current serialized aggregate replay" --match "current workflow continuation" --match "current partial recovery traces" --match "Keiro.Workflow snapshot wake-safety"'

[group('meta')]
checked-mapping-adoption:
    bash keiro-dsl/test/checked-mapping-adoption-test.sh

# Strict OKF enforcement for the research bundle (docs/research, registered as
# OKF bundle "research" in mori.dhall). Stable RES-N handles and review
# provenance follow the shared documentation.researchDocuments profile.
[group('docs')]
research-validate:
    okf validate docs/research --strict --profile docs/research/profile.dhall --profile-enforce --log-enforce

# Not `--strict`: the records are machine-authored and carry no `reviews` family,
# which `--strict` would report. Enforces the shared coordination.capabilities
# profile and the log for the "capabilities" bundle registered in mori.dhall, and
# checks that every `requires` is mirrored as a graph edge.
[group('docs')]
capabilities-validate:
    okf validate docs/capabilities --profile docs/capabilities/profile.dhall --profile-enforce --log-enforce
    okf graph docs/capabilities

# Strict OKF enforcement for the assurance.reviews bundle. Every record names
# one exact subject and immutable reviewed commit. Findings in existing reviews
# remain there until each can be filed with bug-report reproduction evidence.
[group('docs')]
reviews-validate:
    okf validate docs/reviews --strict --profile docs/reviews/profile.dhall --profile-enforce --log-enforce

# Strict enforcement for defects in behavior Keiro already provides. Each
# report uses a stable BUG-N handle, observable consequence, and reproduction.
[group('docs')]
bug-reports-validate:
    okf validate docs/bug-reports --strict --profile mori/bug-reports-profile.dhall --profile-enforce --log-enforce

# Strict OKF enforcement for user-facing documentation. Both bundles share the
# published documentation.userDocumentation profile while retaining independent
# DOC-N handle namespaces and change logs.
[group('docs')]
user-documentation-validate:
    okf validate docs/user --strict --profile mori/user-documentation-profile.dhall --profile-enforce --log-enforce
    okf graph docs/user
    okf validate docs/guides --strict --profile mori/user-documentation-profile.dhall --profile-enforce --log-enforce
    okf graph docs/guides

# Strict OKF enforcement for the published controlled vocabulary, then Mori's
# repository gate: relation resolution, replaces/replacedBy mirrors, discouraged
# wording, and file/doc/module anchors against this checkout.
[group('docs')]
terminology-validate:
    okf validate docs/terminology --strict --profile mori/terminology-profile.dhall --profile-enforce --log-enforce
    mori terms validate --path .

[group('haskell')]
haskell-build:
    cabal build all

[group('haskell')]
haskell-test:
    cabal test keiro-test-support:test:keiro-test-support-test
    cabal test keiro:test:workflow-recording-test
    cabal test keiro-test
    cabal test keiro-retention
    cabal test keiro-pgmq-test
    cabal test keiro-ops-test
    cabal test keiro-ops-http-test
    # `<package>:tests`, not `<package>`. A bare package name resolves to a
    # single component, so `cabal test keiro-dsl` ran only keiro-dsl-test and
    # silently skipped the other 37 suites — the conformance corpus compiled
    # under `cabal build all` but never had its assertions run. The `:tests`
    # target expands to every declared test-suite, so adding one is enough to
    # get it run. keiro-pgmq and jitsurei each declare exactly one; keiro's
    # retention suite is invoked separately above.
    cabal test keiro-dsl:tests
    cabal test jitsurei-test
    cabal test jitsurei-ops-http-test
    cabal run jitsurei:exe:jitsurei-diagrams -- --check

# Manual/local benchmark guard. The committed baseline reflects the primary
# dev machine; this is deliberately not wired into verify/CI. Cabal runs the
# benchmark from the keiro package directory, so the baseline path is
# package-relative.
# Every guard runs even when an earlier one fails, and the script prints a
# GUARD(name)=status line per guard plus BENCH_REGRESSION=PASSED|FAILED at the
# end. The guards are timing-sensitive: run them on a quiet machine, with no
# compiler, test suite, or other benchmark alongside. Pass guard names to run
# a subset, e.g. `just bench-regression workflow`. Each of the seven CSV families
# has a pinned reference source. Producer identity is the eighth guard.
[group('haskell')]
bench-regression *guards:
    scripts/bench-regression.sh {{guards}}

# Preflight always runs. Matching successful stages can be reused for 24 hours;
# the manifest references original checksum-verified logs rather than splicing
# them. --fresh forces every stage. Failed correctness never starts benchmarks.
[group('meta')]
release-gate *args:
    python3 scripts/release_workflow.py gate {{args}}

[group('haskell')]
haskell-verify: haskell-build haskell-test

[group('database')]
postgres-init:
    mkdir -p "{{pg_host}}" .dev
    if [ ! -d "{{pg_data}}" ]; then PGDATA="{{pg_data}}" initdb --auth=trust --no-locale --encoding=UTF8; fi

[group('database')]
postgres-start: postgres-init
    pg_ctl status -D "{{pg_data}}" >/dev/null || pg_ctl start -w -D "{{pg_data}}" -l "{{pg_log}}" -o "--unix_socket_directories='{{pg_host}}'" -o "-c listen_addresses=''"

[group('database')]
postgres-stop:
    pg_ctl stop -D "{{pg_data}}"

[group('database')]
process-compose:
    PGHOST="{{pg_host}}" PGDATA="{{pg_data}}" PGLOG="{{pg_log}}" PGUSER="{{pg_user}}" PGDATABASE="{{pg_database}}" JITSUREI_DATABASE="{{jitsurei_database}}" process-compose up -f process-compose.yaml

[group('database')]
process-compose-check:
    PGHOST="{{pg_host}}" PGDATA="{{pg_data}}" PGLOG="{{pg_log}}" PGUSER="{{pg_user}}" PGDATABASE="{{pg_database}}" JITSUREI_DATABASE="{{jitsurei_database}}" process-compose -f process-compose.yaml --dry-run

[group('database')]
create-database db=pg_database:
    PGHOST="{{pg_host}}" createdb "{{db}}" 2>/dev/null || PGHOST="{{pg_host}}" psql -d "{{db}}" -Atqc 'SELECT 1' >/dev/null

[group('database')]
db-create db=pg_database: postgres-start
    just create-database "{{db}}"

[group('jitsurei')]
jitsurei-db-create:
    just db-create "{{jitsurei_database}}"

[group('jitsurei')]
jitsurei-migrate: jitsurei-db-create
    cabal run keiro-migrate -- up --database-url "host={{pg_host}} dbname={{jitsurei_database}} user={{pg_user}}"

[group('jitsurei')]
jitsurei-fulfillment: jitsurei-migrate
    PGHOST="{{pg_host}}" PGDATABASE="{{jitsurei_database}}" PG_CONNECTION_STRING="host={{pg_host}} dbname={{jitsurei_database}} user={{pg_user}}" cabal run jitsurei-demo

[group('jitsurei')]
jitsurei-paging: jitsurei-migrate
    PGHOST="{{pg_host}}" PGDATABASE="{{jitsurei_database}}" PG_CONNECTION_STRING="host={{pg_host}} dbname={{jitsurei_database}} user={{pg_user}}" cabal run jitsurei-demo -- paging

[group('jitsurei')]
jitsurei-snapshots: jitsurei-migrate
    PGHOST="{{pg_host}}" PGDATABASE="{{jitsurei_database}}" PG_CONNECTION_STRING="host={{pg_host}} dbname={{jitsurei_database}} user={{pg_user}}" cabal run jitsurei-demo -- snapshots

[group('jitsurei')]
jitsurei-registers: jitsurei-migrate
    PGHOST="{{pg_host}}" PGDATABASE="{{jitsurei_database}}" PG_CONNECTION_STRING="host={{pg_host}} dbname={{jitsurei_database}} user={{pg_user}}" cabal run jitsurei-demo -- registers

[group('jitsurei')]
jitsurei-escalation: jitsurei-migrate
    PGHOST="{{pg_host}}" PGDATABASE="{{jitsurei_database}}" PG_CONNECTION_STRING="host={{pg_host}} dbname={{jitsurei_database}} user={{pg_user}}" cabal run jitsurei-demo -- escalation

[group('jitsurei')]
jitsurei-agent-qual: jitsurei-migrate
    PGHOST="{{pg_host}}" PGDATABASE="{{jitsurei_database}}" PG_CONNECTION_STRING="host={{pg_host}} dbname={{jitsurei_database}} user={{pg_user}}" cabal run jitsurei-demo -- agent-qual

[group('jitsurei')]
jitsurei-workflow: jitsurei-migrate
    PGHOST="{{pg_host}}" PGDATABASE="{{jitsurei_database}}" PG_CONNECTION_STRING="host={{pg_host}} dbname={{jitsurei_database}} user={{pg_user}}" cabal run jitsurei-demo -- workflow

[group('jitsurei')]
jitsurei-all: jitsurei-migrate
    PGHOST="{{pg_host}}" PGDATABASE="{{jitsurei_database}}" PG_CONNECTION_STRING="host={{pg_host}} dbname={{jitsurei_database}} user={{pg_user}}" cabal run jitsurei-demo -- all

[group('jitsurei')]
jitsurei-ops-http *args: jitsurei-migrate
    cabal run jitsurei-ops-http -- --database-url "host={{pg_host}} dbname={{jitsurei_database}} user={{pg_user}}" {{args}}

[group('jitsurei')]
jitsurei: jitsurei-all

# Keep verification independent of an interactive demo's migration/data history.
[group('jitsurei')]
jitsurei-verify:
    PGHOST="{{pg_host}}" PGDATA="{{pg_data}}" PGLOG="{{pg_log}}" PGUSER="{{pg_user}}" bash scripts/verify-jitsurei.sh

# Candidate mapped writes preserve generated ownership, recovery, and replay identity.
[group('haskell')]
mapped-register-construction-proof:
    bash keiro-dsl/test/mapped-register-construction-mutation-test.sh

# A dishonest binding or witness must fail its named check, in a private copy.
[group('haskell')]
natural-wrapper-writes-proof:
    bash keiro-dsl/test/natural-wrapper-writes-mutation-test.sh

# Exact domains must reject dishonest bindings and under-declared keys.
[group('meta')]
mapped-structural-enum-equality-proof:
    bash keiro-dsl/test/mapped-structural-enum-equality-mutation-test.sh

# Consumer enum literal guards must compile and sample by canonical key.
[group('meta')]
consumer-enum-literal-proof:
    bash keiro-dsl/test/consumer-enum-literal-sampling-test.sh

# Optional Buck2 pilot (plan 305). Not part of `verify`: Buck2 is never a
# release prerequisite. Works only in the detached worktree under
# dist-conformance/buck2-pilot/checkout; see tools/buck2-conformance/README.md.
[group('buck2-pilot')]
buck2-pilot-bootstrap:
    python3 tools/buck2-conformance/bootstrap.py

[group('buck2-pilot')]
buck2-pilot operation *args:
    python3 scripts/run-buck2-conformance.py {{operation}} {{args}}
