#!/bin/sh
# Runs every tests/sh/*_test.sh suite; exits non-zero if any suite fails.
set -u
dir=$(cd "$(dirname "$0")" && pwd)
status=0
for t in "$dir"/*_test.sh; do
  echo "$(basename "$t")"
  if ! sh "$t"; then status=1; fi
done
exit $status
