#!/usr/bin/env bash
# Two adjacent opposite-order pairs per group: candidate, base, base, candidate.
set -uo pipefail
base=7d410f36
root=$PWD
out=$root/keiro/bench/results/release-gates/0.28.0.0-candidate/initiative-pair
scratch=$root/dist-newstyle/initiative-base
rm -rf "$scratch" && mkdir -p "$scratch" "$out"
git archive "$base" | tar -x -C "$scratch" || exit 1
(cd "$scratch" && cabal build keiro:bench:keiro-bench) > "$out/base-build.log" 2>&1 || exit 1
cabal build keiro:bench:keiro-bench > "$out/candidate-build.log" 2>&1 || exit 1
base_bin=$(cd "$scratch" && cabal list-bin keiro:bench:keiro-bench)
cand_bin=$(cabal list-bin keiro:bench:keiro-bench)
{ git rev-parse "$base" HEAD; shasum -a 256 "$base_bin" "$cand_bin"; } > "$out/identity.txt"
measure() { # role group pair
  local bin=$cand_bin dir=$root/keiro p95=0
  if [ "$1" = base ]; then bin=$base_bin; dir=$scratch/keiro; fi
  if [ "$2" = projection ]; then p95=1; fi   # as scripts/bench-regression.sh sets it
  (cd "$dir" && if [ "$p95" = 1 ]; then export KEIRO_READ_MODEL_P95=1; fi
   "$bin" -p "$2" -j1 --time-mode wall --hide-progress --stdev 5 --timeout 10s \
     --csv "$out/$2-$3-$1.csv" +RTS -N2 -RTS) > "$out/$2-$3-$1.log" 2>&1
  echo "$2 $3 $1 exit=$? load=$(uptime | sed 's/.*averages*: //')" >> "$out/runs.txt"
}
for group in "${@:-outbox workflow durable-tracing inbox command projection read-model}"; do
  for g in $group; do
    measure candidate "$g" 1; measure base "$g" 1
    measure base "$g" 2; measure candidate "$g" 2
  done
done
