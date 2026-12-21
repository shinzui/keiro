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

# Interpret the copy with exactly the packages Cabal planned for the suite, so
# that another version in the store cannot be picked up.
package_args="$(python3 - <<'PY'
import json, pathlib
plan = json.loads(pathlib.Path("../dist-newstyle/cache/plan.json").read_text())
suite = [unit for unit in plan["install-plan"]
         if unit.get("component-name") == "test:keiro-dsl-conformance-natural-wrapper-writes"]
assert len(suite) == 1, len(suite)
print(" ".join(f"--ghc-arg=-package-id={unit}" for unit in suite[0]["depends"]))
PY
)"
run_copy() {
  # shellcheck disable=SC2086 # one argument per package
  (cd "$1" && cabal --project-dir="$OLDPWD/.." exec --enable-tests -v0 -- runghc \
    --ghc-arg=-hide-all-packages $package_args \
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
  '    { bindingToShape = CountShape.Count . countValue,
      bindingFromShape = \(CountShape.Count value) -> count value
    }' \
  '    { bindingToShape = CountShape.Count . swap . countValue,
      bindingFromShape = \(CountShape.Count value) -> count (swap value)
    }
  where
    swap value = if value == 0 then 1 else if value == 1 then 0 else value' & pids+=($!)
expect_red clamped-binding \
  "FAIL  structural/natural witness agrees with bindingFromShape: wrapper.Count.v1/18446744073709551617" \
  Wrapper/Bindings.hs \
  '\(CountShape.Count value) -> count value' '\(CountShape.Count value) -> count (min value (2 ^ (64 :: Int)))' & pids+=($!)
expect_red wrong-witness-type \
  "Couldn't match type" \
  Wrapper/Domain.hs \
  'countWitness :: NaturalWitness Count' 'countWitness :: NaturalWitness Natural' & pids+=($!)
expect_red changed-increment \
  "FAIL  count goes through 0, 1, 2, 0 in every replay prefix" \
  "$transducer" 'K.addNatural Domain.countWitness (B.reg @"criterionCount") (K.buildNatural Domain.countWitness (K.lit 1))' \
  'K.addNatural Domain.countWitness (B.reg @"criterionCount") (K.buildNatural Domain.countWitness (K.lit 2))' & pids+=($!)
expect_red swapped-difference \
  "FAIL  solver/delta is exact above the accepted level: no counterexample exists" \
  "$transducer" 'K.subNatural Domain.levelWitness d.targetLevel (B.reg @"acceptedLevelHigh")' \
  'K.subNatural Domain.levelWitness (B.reg @"acceptedLevelHigh") d.targetLevel' & pids+=($!)
expect_red swapped-gap \
  "FAIL  solver/gap is exact above the accepted level: no counterexample exists" \
  "$transducer" '(K.tsub (K.readNatural Domain.levelWitness d.targetLevel) (K.readNatural Domain.levelWitness (B.reg @"acceptedLevelHigh")))' \
  '(K.tsub (K.readNatural Domain.levelWitness (B.reg @"acceptedLevelHigh")) (K.readNatural Domain.levelWitness d.targetLevel))' & pids+=($!)
expect_red gap-built-as-level \
  "HasIndexN \"gapSize\"" \
  "$transducer" 'K.buildNatural Domain.gapWitness (K.tsub' 'K.buildNatural Domain.levelWitness (K.tsub' & pids+=($!)
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=1; done
exit "$status"
