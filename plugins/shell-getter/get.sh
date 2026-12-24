#!/usr/bin/env bash
# Helm getter: -f "shell://<chart>/script/<name> [args]"
# Helm calls this as: get.sh <certFile> <keyFile> <caFile> <url>
set -euo pipefail
# lib/ is a symlink in the repo and a real copy in the packaged plugin.
# shellcheck source-path=SCRIPTDIR source=lib/run-script.sh
source "$(dirname -- "${BASH_SOURCE[0]}")/lib/run-script.sh"

read -r -a words <<<"${4#shell://}"
((${#words[@]})) || die 'usage: -f "shell://<chart>/script/<name> [args]"'
path=${words[0]}
dir=$(dirname -- "$path")
chart=$(dirname -- "$dir")
[[ $(basename -- "$dir") == script && -f $chart/Chart.yaml ]] ||
  die "expected shell://<chart>/script/<name>, got: $4"

run_script "$chart" "$(basename -- "$path")" ${words[@]+"${words[@]:1}"}
