#!/usr/bin/env bash
# scripts/tests/*.test.sh をすべて実行します。
set -uo pipefail

cd "$(dirname "$0")"
status=0
for test in *.test.sh; do
  echo "== $test"
  bash "$test" || status=1
done
exit "$status"
