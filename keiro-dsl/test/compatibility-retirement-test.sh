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
"$cli" pretty "$scratch/process.keiro" > "$scratch/pretty.keiro"
"$cli" pretty "$scratch/pretty.keiro" > "$scratch/pretty-twice.keiro"
cmp "$scratch/pretty.keiro" "$scratch/pretty-twice.keiro"
"$cli" scaffold "$scratch/process.keiro" --out "$scratch/generated" > /dev/null
hole="$(find "$scratch/generated" -name 'ProcessHoles.hs' -type f -print -quit)"
test -n "$hole"
printf '\n-- application code must survive regeneration\n' >> "$hole"
cp "$hole" "$scratch/expected-hole.hs"
"$cli" scaffold "$scratch/process.keiro" --out "$scratch/generated" > /dev/null
cmp "$hole" "$scratch/expected-hole.hs"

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
    refuse RetiredLanguageVersion check "$scratch/old.keiro"
  done
  printf 'context old-language\n' > "$scratch/old.keiro"
  refuse MissingLanguageDeclaration check "$scratch/old.keiro"
fi

printf 'ok: compatibility retirement %s proof\n' "$phase"
