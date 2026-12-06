#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."
phase="${1:?choose deprecation or removal}"
case "$phase" in
  deprecation|removal) ;;
  *) printf 'unknown retirement phase: %s\n' "$phase" >&2; exit 2 ;;
esac

scratch_parent="${TMPDIR:-/tmp}"
scratch="$(mktemp -d "${scratch_parent%/}/keiro-retirement-proof.XXXXXX")"
cleanup() {
  case "$scratch" in
    "${scratch_parent%/}"/keiro-retirement-proof.*) rm -rf -- "$scratch" ;;
    *) printf 'refusing unsafe cleanup target: %s\n' "$scratch" >&2 ;;
  esac
}
trap cleanup EXIT

cli="${KEIRO_DSL_EXECUTABLE:-}"
if [[ -z "$cli" ]]; then
  cabal build keiro-dsl:exe:keiro-dsl
  cli="$(cabal list-bin keiro-dsl:exe:keiro-dsl)"
fi

# Check current skeletons individually and scaffold a process with a real Hole.
for kind in aggregate process router contract intake emit publisher workqueue dispatch workflow operation; do
  source_path="$scratch/$kind.keiro"
  "$cli" new "$kind" > "$source_path"
  [[ "$(head -1 "$source_path")" == 'language keiro-dsl 6' ]]
  "$cli" check "$source_path" --min-language 6 > /dev/null
done
# These public names intentionally share the same compilable skeletons.
cmp "$scratch/emit.keiro" "$scratch/publisher.keiro"
cmp "$scratch/workqueue.keiro" "$scratch/dispatch.keiro"
cmp "$scratch/workflow.keiro" "$scratch/operation.keiro"

check_regeneration() {
  local source_path="$1" output="$2" hole_path="$3" ledger_path="$4"
  rg -q -x 'naming-edition idiomatic-v2' "$ledger_path"
  cp "$ledger_path" "$scratch/expected-ledger.txt"
  printf '\n-- application code must survive regeneration\n' >> "$hole_path"
  cp "$hole_path" "$scratch/expected-hole.hs"
  "$cli" scaffold "$source_path" --out "$output" > /dev/null
  cmp "$hole_path" "$scratch/expected-hole.hs"
  cmp "$ledger_path" "$scratch/expected-ledger.txt"
}

"$cli" pretty "$scratch/process.keiro" > "$scratch/pretty.keiro"
"$cli" pretty "$scratch/pretty.keiro" > "$scratch/pretty-twice.keiro"
cmp "$scratch/pretty.keiro" "$scratch/pretty-twice.keiro"
"$cli" scaffold "$scratch/process.keiro" --out "$scratch/generated" > /dev/null
hole="$(find "$scratch/generated" -name 'ProcessHoles.hs' -type f -print -quit)"
ledger="$(find "$scratch/generated" -name 'keiro-dsl-ledger.context.*.txt' -type f -print -quit)"
test -n "$hole"
test -n "$ledger"
rg -q -F 'source-language {"declaredLanguageVersion":6,"effectiveLanguageVersion":6,"sourceForm":"declared"}' "$ledger"
check_regeneration "$scratch/process.keiro" "$scratch/generated" "$hole" "$ledger"
printf 'ok: current single-file scaffold keeps the Language 6 ledger and Hole bytes\n'

mkdir -p "$scratch/workspace/domain"
cp keiro-dsl/test/fixtures/process-reactions-minimal.keiro "$scratch/workspace/domain/process.keiro"
printf 'service process-reactions-minimal\nspec domain/process.keiro\n' > "$scratch/workspace/service.keiro-workspace"
workspace="$scratch/workspace/service.keiro-workspace"
workspace_out="$scratch/workspace-generated"
"$cli" scaffold "$workspace" --out "$workspace_out" > /dev/null
workspace_ledger="$workspace_out/keiro-dsl-ledger.workspace.process-reactions-minimal.txt"
workspace_hole="$(find "$workspace_out" -name 'ProcessHoles.hs' -type f -print -quit)"
test -n "$workspace_hole"
rg -q -F 'source-language {"declaredLanguageVersion":6,"effectiveLanguageVersion":6,"path":"domain/process.keiro","sourceForm":"declared"}' "$workspace_ledger"
rg -q -F 'semantic-contract {"languageSupport":"stable","languageVersion":6,' "$workspace_ledger"
check_regeneration "$workspace" "$workspace_out" "$workspace_hole" "$workspace_ledger"
printf 'ok: current workspace scaffold keeps the Language 6 ledger and Hole bytes\n'

refuse() {
  local expected="$1"
  shift
  if "$cli" "$@" > "$scratch/stdout" 2> "$scratch/stderr"; then
    printf 'unexpected successful %s\n' "$*" >&2
    return 1
  fi
  rg -F "[$expected]" "$scratch/stderr"
}

printf 'language keiro-dsl 6\nlanguage keiro-dsl 6\ncontext probe\n' > "$scratch/invalid.keiro"
refuse DuplicateLanguagePreamble check "$scratch/invalid.keiro"
printf 'context probe\n\nlanguage keiro-dsl 6\n' > "$scratch/invalid.keiro"
refuse MisplacedLanguagePreamble check "$scratch/invalid.keiro"
rg -F 'invalid.keiro:3:1:' "$scratch/stderr"
for version in 0 malformed; do
  printf 'language keiro-dsl %s\ncontext probe\n' "$version" > "$scratch/invalid.keiro"
  refuse InvalidLanguageVersion check "$scratch/invalid.keiro"
done
printf 'language keiro-dsl 999999\ncontext probe\n' > "$scratch/invalid.keiro"
refuse UnsupportedLanguageVersion check "$scratch/invalid.keiro"

fixtures=keiro-dsl/test/fixtures
refuse ProcessReactionsRequired scaffold "$fixtures/language-6-process-reactions-required.keiro" --out "$scratch/refused"
refuse ReadModelGroupRequired scaffold "$fixtures/language-6-readmodel-group-required.keiro" --out "$scratch/refused"
test ! -e "$scratch/refused"

if [[ "$phase" == deprecation ]]; then
  for version in 1 2 3 4 5; do
    printf 'language keiro-dsl %s\ncontext old-language\n' "$version" > "$scratch/old.keiro"
    "$cli" check "$scratch/old.keiro" > "$scratch/stdout" 2> "$scratch/stderr"
    rg -x 'OK' "$scratch/stdout"
    rg -F 'warning[DeprecatedLanguageVersion]' "$scratch/stderr"
  done
  printf 'context old-language\n' > "$scratch/old.keiro"
  printf 'service older\nspec old.keiro\n' > "$scratch/old.keiro-workspace"
  refuse DeprecatedLanguageVersion check "$scratch/old.keiro-workspace" \
    --deny DeprecatedLanguageVersion --report-out "$scratch/report.json"
  python3 - "$scratch/report.json" <<'PY'
import json
import sys
from pathlib import Path
report = json.loads(Path(sys.argv[1]).read_text())
assert not report["ok"]
warnings = [item for item in report["diagnostics"] if item["code"] == "DeprecatedLanguageVersion"]
assert len(warnings) == 1
warning = warnings[0]
assert warning["file"].endswith("/old.keiro") or warning["file"] == "old.keiro"
assert warning["severity"] == "warning" and warning["denied"]
PY
else
  for version in 1 2 3 4 5; do
    printf 'language keiro-dsl %s\ncontext old-language\n' "$version" > "$scratch/old.keiro"
    refuse RetiredLanguageVersion check "$scratch/old.keiro" --min-language 6
  done
  for command in parse pretty inspect behavior-obligations; do
    refuse RetiredLanguageVersion "$command" "$scratch/old.keiro"
  done

  sed '1s/ 6$/ 5/' "$scratch/workspace/domain/process.keiro" > "$scratch/workspace/domain/retired.keiro"
  printf 'service process-reactions-minimal\nspec domain/process.keiro\nspec domain/retired.keiro\n' > "$scratch/workspace/mixed.keiro-workspace"
  refuse RetiredLanguageVersion scaffold "$scratch/workspace/mixed.keiro-workspace" --out "$scratch/refused"
  rg -F 'domain/retired.keiro' "$scratch/stderr"
  test ! -e "$scratch/refused"

  printf 'context old-language\n' > "$scratch/old.keiro"
  refuse MissingLanguageDeclaration check "$scratch/old.keiro"

  mkdir "$scratch/diff"
  git -C "$scratch/diff" init -q
  sed '1s/ 6$/ 5/' "$scratch/aggregate.keiro" > "$scratch/diff/service.keiro"
  git -C "$scratch/diff" add service.keiro
  git -C "$scratch/diff" -c user.name=Keiro -c user.email=keiro@example.invalid -c core.hooksPath=/dev/null \
    -c commit.gpgsign=false commit -qm 'test: record a retired language declaration'
  cp "$scratch/aggregate.keiro" "$scratch/diff/service.keiro"
  refuse RetiredLanguageVersion diff "$scratch/diff/service.keiro" --since HEAD
  rg -F '0.27.0.0' "$scratch/stderr"
fi

refuse_missing_ledger_provenance() {
  local source_path="$1" output="$2" ledger_path="$3" tree_before
  rg -v '^(source-language|semantic-contract) ' "$ledger_path" > "$scratch/ledger-without-source.txt"
  cp "$scratch/ledger-without-source.txt" "$ledger_path"
  tree_before="$(find "$output" -type f -exec sha256sum {} + | LC_ALL=C sort)"
  if "$cli" scaffold "$source_path" --out "$output" > "$scratch/stdout" 2> "$scratch/stderr"; then
    printf 'unexpected successful scaffold with an unversioned ledger\n' >&2
    return 1
  fi
  rg -F '0.27.0.0' "$scratch/stderr"
  [[ "$(find "$output" -type f -exec sha256sum {} + | LC_ALL=C sort)" == "$tree_before" ]]
}

refuse_missing_ledger_provenance "$scratch/process.keiro" "$scratch/generated" "$ledger"
printf 'ok: obsolete context ledger refusal preserves generated and hand-owned files\n'
refuse_missing_ledger_provenance "$workspace" "$workspace_out" "$workspace_ledger"
printf 'ok: obsolete workspace ledger refusal preserves generated and hand-owned files\n'

printf 'ok: compatibility retirement %s proof\n' "$phase"
