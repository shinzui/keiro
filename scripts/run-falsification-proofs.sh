#!/usr/bin/env bash
# Run keiro-dsl falsification scripts in order. Each must turn its named gate
# red and leave keiro-dsl/test exactly as it found it; print each one's time.
#
# Usage: scripts/run-falsification-proofs.sh <script under keiro-dsl/test>...
set -euo pipefail
cd "$(dirname "$0")/.."
total_start=$SECONDS
for script in "$@"; do
    start=$SECONDS
    bash "keiro-dsl/test/$script"
    dirty=$(git status --porcelain -- keiro-dsl/test)
    if [ -n "$dirty" ]; then
        printf 'FAIL: %s left keiro-dsl/test changed:\n%s\n' "$script" "$dirty" >&2
        exit 1
    fi
    printf 'timing: %s %ss\n' "$script" "$((SECONDS - start))"
done
printf 'timing: total %ss for %s scripts\n' "$((SECONDS - total_start))" "$#"
