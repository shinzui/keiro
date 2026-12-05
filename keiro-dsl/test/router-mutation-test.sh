#!/usr/bin/env bash
# Exercise the compiled Language 6 worker policy and recipient predicate.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

generated="keiro-dsl/test/conformance-router-language6/Generated/TransferRouting"
manual="$generated/ManualHospitalRouter/Router.hs"
declarative="$generated/HospitalTransferRouter/Router.hs"
backup="$(mktemp -d "${TMPDIR:-/tmp}/keiro-router-mutation.XXXXXX")"
cp "$manual" "$backup/manual"
cp "$declarative" "$backup/declarative"
restore() {
  cp "$backup/manual" "$manual"
  cp "$backup/declarative" "$declarative"
}
cleanup() {
  restore
  rm -f "$backup/manual" "$backup/declarative" "$backup/test.log"
  rmdir "$backup"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

run_proof() {
  cabal test -v0 keiro-dsl:keiro-dsl-conformance-router-language6 --test-show-details=direct
}

expect_red() {
  local label="$1"
  if run_proof >"$backup/test.log" 2>&1 || ! rg -F "$label" "$backup/test.log" >/dev/null; then
    cat "$backup/test.log"
    echo "FAIL: mutation did not reach $label"
    exit 1
  fi
  echo "PASS: mutation reached $label"
  restore
}

run_proof

perl -0pi -e 's/rejectedCommandPolicy = RejectedDeadLetter/rejectedCommandPolicy = RejectedHalt/' "$manual"
if cmp -s "$backup/manual" "$manual"; then
  echo "FAIL: custom router rejection policy anchor was missing"
  exit 1
fi
expect_red "user error (custom router uses generated rejection and poison policies)"

perl -0pi -e 's/hospitalLoadRowAvailableBedsWitness row\) > 0/hospitalLoadRowAvailableBedsWitness row) >= 0/' "$declarative"
if cmp -s "$backup/declarative" "$declarative"; then
  echo "FAIL: declarative router bed predicate anchor was missing"
  exit 1
fi
expect_red "declarative router conformance failed: query deliberately returns unstable order with an exact duplicate"

run_proof
echo 'PASS: Language 6 router mutations reached the expected assertions and the originals were restored'
