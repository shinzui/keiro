#!/usr/bin/env bash
# Each mutation below must fail for its own named reason. The suite is copied
# to a scratch directory first, so the working tree is never edited.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)/keiro-dsl"

suite="test/conformance-natural-wrapper-writes"
work="$(mktemp -d "${TMPDIR:-/tmp}/keiro-natural-wrapper-mutation.XXXXXX")"
case "$work" in *keiro-natural-wrapper-mutation.*) ;; *) exit 1 ;; esac
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

cabal test -v0 keiro-dsl-conformance-natural-wrapper-writes --test-show-details=direct >"$work/green.log" 2>&1 ||
  { cat "$work/green.log"; echo "FAIL: the unmutated suite does not pass"; exit 1; }
echo "PASS: the unmutated suite passes"

# Interpret the copy with the suite's own package environment and extensions.
run_copy() {
  (cd "$1" && cabal --project-dir="$OLDPWD/.." exec --enable-tests -v0 -- runghc \
    --ghc-arg=-XGHC2024 --ghc-arg=-XDuplicateRecordFields --ghc-arg=-XNoFieldSelectors \
    --ghc-arg=-XOverloadedRecordDot --ghc-arg=-XOverloadedStrings --ghc-arg=-XOverloadedLabels \
    --ghc-arg=-i. Main.hs)
}

# usage: expect_red <label> <expected text> <file> <old> <new>
expect_red() {
  local label="$1" expected="$2" copy="$work/$1"
  cp -R "$suite" "$copy"
  python3 - "$copy/$3" "$4" "$5" <<'PY'
import pathlib, sys
path, old, new = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
text = path.read_text()
assert text.count(old) == 1, (str(path), old, text.count(old))
path.write_text(text.replace(old, new))
PY
  if run_copy "$copy" >"$copy.log" 2>&1 || ! grep -qF "$expected" "$copy.log"; then
    tail -n 40 "$copy.log"
    echo "FAIL: mutation did not fail its named gate: $label ($expected)"
    return 1
  fi
  echo "PASS: mutation fails its named gate: $label"
}

transducer="Generated/NaturalWrapperWrites/Criteria/Transducer.hs"
pids=()
# Swapping zero and one is invertible, so only agreement with the witness fails.
expect_red permuted-binding \
  "FAIL  structural/natural witness agrees with bindingToShape: wrapper.Count.v1/zero" \
  Wrapper/Bindings.hs \
  '    { bindingToShape = Shape.Count . countValue,
      bindingFromShape = \(Shape.Count value) -> count value
    }' \
  '    { bindingToShape = Shape.Count . swap . countValue,
      bindingFromShape = \(Shape.Count value) -> count (swap value)
    }
  where
    swap value = if value == 0 then 1 else if value == 1 then 0 else value' & pids+=($!)
expect_red clamped-binding \
  "FAIL  structural/natural witness agrees with bindingFromShape: wrapper.Count.v1/18446744073709551617" \
  Wrapper/Bindings.hs \
  '\(Shape.Count value) -> count value' '\(Shape.Count value) -> count (min value (2 ^ (64 :: Int)))' & pids+=($!)
expect_red wrong-witness-type \
  "Couldn't match type" \
  Wrapper/Domain.hs \
  'countWitness :: NaturalWitness Count' 'countWitness :: NaturalWitness Natural' & pids+=($!)
expect_red changed-increment \
  "FAIL  count goes through 0, 1, 2, 0 in every replay prefix" \
  "$transducer" '(K.lit 1)' '(K.lit 2)' & pids+=($!)
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=1; done
exit "$status"
