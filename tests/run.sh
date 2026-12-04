#!/usr/bin/env bash
# Run every tests/*.test.sh. No root or network needed. Exits non-zero if any
# test fails.
#   tests/run.sh            all test files
#   tests/run.sh NAME ...   only tests/NAME.test.sh

set -uo pipefail
cd "$(dirname "$0")" || exit 1

files=()
if (($#)); then
    for n in "$@"; do files+=("$n.test.sh"); done
else
    files=(*.test.sh)
fi

failed=0
for f in "${files[@]}"; do
    printf '=== %s\n' "$f"
    bash "$f" || failed=1
done
exit "$failed"
