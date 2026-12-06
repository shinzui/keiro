#!/usr/bin/env bash
# The Language 6 workflow proof pins generated patch and await keys.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

runtime="keiro-dsl/test/conformance-workflow-language6/Generated/HospitalCapacity/HospitalTransferReservation/WorkflowRuntime.hs"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/keiro-workflow-mutation.XXXXXX")"
cp "$runtime" "$scratch/WorkflowRuntime.hs"
restore() {
  cp "$scratch/WorkflowRuntime.hs" "$runtime"
}
cleanup() {
  restore
  rm -f "$scratch/WorkflowRuntime.hs" "$scratch/test.log"
  rmdir "$scratch"
}
trap cleanup EXIT

run_proof() {
  cabal test keiro-dsl:keiro-dsl-conformance-workflow-language6 --test-show-details=direct
}
expect_failure() {
  if run_proof > "$scratch/test.log" 2>&1 ||
    ! rg -F "workflow runtime preserves declared await and patch keys" "$scratch/test.log"; then
    tail -50 "$scratch/test.log"
    printf 'FAIL: expected the workflow key assertion after %s\n' "$1" >&2
    exit 1
  fi
  restore
}

run_proof > "$scratch/test.log" 2>&1
perl -0pi -e 's/reservation-confirmation/reservation-confirmed/g' "$runtime"
expect_failure "renaming an await"
perl -0pi -e 's/Set.fromList \[PatchId "fraud-check-v2"\]/Set.empty/' "$runtime"
expect_failure "removing a patch"
run_proof > "$scratch/test.log" 2>&1
echo "PASS: current workflow patch and await mutations were detected"
