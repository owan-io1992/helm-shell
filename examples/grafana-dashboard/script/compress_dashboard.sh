#!/usr/bin/env bash
# Print values YAML with every dashboards/*.json gzipped and base64 encoded.
set -euo pipefail
shopt -s nullglob

files=(dashboards/*.json)
((${#files[@]})) || exit 0

echo "dashboards:"
for f in "${files[@]}"; do
  name=$(basename -- "$f" .json)
  # -n drops the timestamp, so unchanged JSON gives unchanged output.
  data=$(gzip -nc -- "$f" | base64 | tr -d '\n')
  printf '  "%s": "%s"\n' "$name" "$data"
  echo "compressed $f" >&2
done
