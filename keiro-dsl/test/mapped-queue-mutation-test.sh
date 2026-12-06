#!/usr/bin/env bash
set -euo pipefail

repo_root="$(git rev-parse --show-toplevel)"
cd "$repo_root"

bindings="keiro-dsl/test/conformance-bare-containers/Conformance/BareContainers/Bindings.hs"
queue="keiro-dsl/test/conformance-bare-containers/Generated/BareContainers/BareJobs/Queue.hs"
backup_dir="$(mktemp -d "${TMPDIR:-/tmp}/keiro-mapped-queue-mutation.XXXXXX")"
cp "$bindings" "$backup_dir/Bindings.hs"
cp "$queue" "$backup_dir/Queue.hs"

restore_all() {
  cp "$backup_dir/Bindings.hs" "$bindings"
  cp "$backup_dir/Queue.hs" "$queue"
}

cleanup() {
  restore_all
  rm -f "$backup_dir/Bindings.hs" "$backup_dir/Queue.hs" "$backup_dir/mutation.log"
  rmdir "$backup_dir"
}
trap cleanup EXIT

expect_red() {
  local label="$1"
  set +e
  cabal test -v0 keiro-dsl:keiro-dsl-conformance-bare-containers >"$backup_dir/mutation.log" 2>&1
  local status=$?
  set -e
  if [[ "$status" -eq 0 ]]; then
    sed -n '1,240p' "$backup_dir/mutation.log"
    echo "FAIL: mutation stayed green: $label"
    exit 1
  fi
  echo "PASS: mutation turned the mapped queue gate red: $label"
}

perl -0pi -e 's/Domain\.TextList value -> value/Domain.TextList value -> reverse value/' "$bindings"
expect_red "reverse an ordered-list binding"
restore_all

perl -0pi -e 's/"geometry" \.= toJSON payload\.geometry/"wrong_geometry" .= toJSON payload.geometry/' "$queue"
expect_red "remove the nested queue field encoder"
restore_all

perl -0pi -e 's/explicitParseField \(parseJSON\) objectValue "geometry"/explicitParseField (parseJSON) objectValue "wrong_geometry"/' "$queue"
expect_red "remove the nested queue field decoder"
restore_all

cabal test -v0 keiro-dsl:keiro-dsl-conformance-bare-containers
echo "PASS: mapped queue mutations were caught and exact files restored"
