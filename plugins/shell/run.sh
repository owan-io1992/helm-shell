#!/usr/bin/env bash
# helm shell <script>... -- <helm command>
set -euo pipefail
# lib/ is a symlink in the repo and a real copy in the packaged plugin.
# shellcheck source-path=SCRIPTDIR source=lib/run-script.sh
source "$(dirname -- "${BASH_SOURCE[0]}")/lib/run-script.sh"

usage='usage: helm shell "<script> [args]"... -- <helm command>'

specs=()
while (($#)) && [[ $1 != -- ]]; do
  specs+=("$1")
  shift
done
((${#specs[@]} && $# > 1)) || die "$usage"
shift
helm_args=("$@")

# Last match wins: in "install NAME CHART", NAME may also be a directory.
# The value of --output-dir may be a chart directory too, but never the chart.
chart=
prev=
for arg in "${helm_args[@]}"; do
  if [[ $prev != --output-dir && $arg != -* && -f $arg/Chart.yaml ]]; then chart=$arg; fi
  prev=$arg
done
[[ -n $chart ]] || die "no local chart directory found in: ${helm_args[*]}"

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

values=()
for i in "${!specs[@]}"; do
  # Split on whitespace only; no glob expansion, no eval.
  # -d '' reads past newlines; read then returns 1 at end of input.
  read -r -d '' -a words <<<"${specs[i]}" || true
  ((${#words[@]})) || die "empty script name"
  run_script "$chart" "${words[@]}" >"$tmp/$i.yaml" || {
    status=$?
    echo "helm-shell: script failed with code $status: ${specs[i]}" >&2
    exit "$status"
  }
  if [[ -s $tmp/$i.yaml ]]; then values+=(-f "$tmp/$i.yaml"); fi
done

# Generated values go before the user's first -f, so the user's files win.
# -if is "upgrade -i -f" combined.
at=${#helm_args[@]}
for i in "${!helm_args[@]}"; do
  case ${helm_args[i]} in
    -f* | -if* | --values | --values=*)
      at=$i
      break
      ;;
  esac
done

# ${a[@]+...} keeps empty arrays safe under set -u on bash 3.2 (macOS).
"${HELM_BIN:-helm}" "${helm_args[@]:0:at}" ${values[@]+"${values[@]}"} "${helm_args[@]:at}"
