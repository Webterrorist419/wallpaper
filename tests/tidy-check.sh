#!/usr/bin/env bash
set -Eeuo pipefail
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
errors=0; count=0; diagnostics=$(mktemp); trap 'rm -f -- "$diagnostics"' EXIT
while IFS= read -r -d '' file; do
  count=$((count+1))
  if tidy -errors -quiet -utf8 --show-warnings no "$file" 2> "$diagnostics"; then :;
  else code=$?; if (( code>1 )); then cat "$diagnostics"; errors=$((errors+1)); fi; fi
done < <(find "$ROOT/public" -name '*.html' -type f -print0)
printf 'Tidy checked %s HTML files; files with errors: %s. Attribute compatibility warnings are excluded.\n' "$count" "$errors"
(( errors==0 ))
