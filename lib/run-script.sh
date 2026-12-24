# shellcheck shell=bash
# Shared by both plugins: validate and run one script from <chart>/script/.

die() {
  echo "helm-shell: $*" >&2
  exit 1
}

# run_script <chart_dir> <script_name> [args...]
# The script's stdout is left on stdout; its exit code is returned.
run_script() {
  local chart name=$2 path
  # An exported CDPATH would redirect cd and make it print.
  chart=$(CDPATH='' cd -P -- "$1" && pwd) || die "cannot enter chart dir: $1"
  shift 2
  [[ $name != */* ]] || die "script must be a file name inside script/: $name"
  path=$chart/script/$name
  [[ -f $path ]] || die "script not found: $path"
  # A symlink must not lead outside script/.
  [[ $(dirname -- "$(readlink -f -- "$path")") == "$chart/script" ]] || die "script resolves outside script/: $path"
  [[ -x $path ]] || die "script not executable (chmod +x): $path"
  (cd -- "$chart" && HELM_SHELL_CHART_DIR=$chart exec "$path" "$@")
}
