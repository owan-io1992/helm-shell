# Integration tests: real helm, plugins installed into a throwaway HELM_PLUGINS.

bats_require_minimum_version 1.5.0

setup() {
  repo="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  # "plugin install" follows HELM_DATA_HOME, running follows HELM_PLUGINS.
  export HELM_DATA_HOME="$BATS_TEST_TMPDIR/data" TMPDIR="$BATS_TEST_TMPDIR/tmp"
  export HELM_PLUGINS="$HELM_DATA_HOME/plugins"
  mkdir -p "$HELM_PLUGINS" "$TMPDIR"
  helm plugin install "$repo/plugins/shell" >/dev/null
  helm plugin install "$repo/plugins/shell-getter" >/dev/null

  cd "$BATS_TEST_TMPDIR"
  mkdir -p chart/templates chart/script
  printf 'apiVersion: v2\nname: c\nversion: 0.1.0\n' >chart/Chart.yaml
  printf 'a: default\nb: default\n' >chart/values.yaml
  printf 'out: "a={{ .Values.a }};b={{ .Values.b }}"\n' >chart/templates/t.yaml
  script a 'echo "a: \"${1:-A}${2:-}\""'
  script b 'echo "b: B"'
  script noop 'echo log >&2'
  script fail 'exit 7'
}

script() {
  printf '#!/usr/bin/env bash\n%s\n' "$2" >"chart/script/$1.sh"
  chmod +x "chart/script/$1.sh"
}

@test "wrapper: passes generated values to helm" {
  run helm shell a.sh -- template r ./chart
  [ "$status" -eq 0 ]
  [[ "$output" == *"a=A;b=default"* ]]
}

@test "wrapper: runs several scripts with arguments" {
  run helm shell "a.sh p1 p2" b.sh -- template r ./chart
  [[ "$output" == *"a=p1p2;b=B"* ]]
}

@test "wrapper: user -f and --set override generated values" {
  echo 'a: user' >user.yaml
  run helm shell a.sh b.sh -- template r ./chart -f user.yaml --set b=set
  [[ "$output" == *"a=user;b=set"* ]]
  run helm shell a.sh -- template -f user.yaml r ./chart
  [[ "$output" == *"a=user;"* ]]
  run helm shell a.sh -- template r ./chart --values=user.yaml
  [[ "$output" == *"a=user;"* ]]
}

@test "wrapper: script runs in chart dir with HELM_SHELL_CHART_DIR" {
  script a 'echo "a: \"$PWD|$HELM_SHELL_CHART_DIR\""'
  run helm shell a.sh -- template r ./chart
  chart="$(cd chart && pwd -P)"
  [[ "$output" == *"a=$chart|$chart;"* ]]
}

@test "wrapper: picks chart even if release name is also a chart dir" {
  mkdir r && cp chart/Chart.yaml r/
  run helm shell a.sh -- template r ./chart
  [[ "$output" == *"a=A;"* ]]
}

@test "wrapper: --output-dir is not mistaken for the chart" {
  mkdir -p out/script && cp chart/Chart.yaml out/
  printf '#!/bin/sh\necho "a: wrong"\n' >out/script/a.sh && chmod +x out/script/a.sh
  run helm shell a.sh -- template r ./chart --output-dir out
  [ "$status" -eq 0 ]
  grep -q 'a=A;' out/c/templates/t.yaml
}

@test "wrapper: failing script stops helm, keeps exit code, leaves no temp files" {
  run helm shell a.sh fail.sh b.sh -- template r ./chart
  [[ "$output" != *"out:"* ]]
  [ "$status" -eq 7 ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "wrapper: removes temp files after success" {
  run helm shell a.sh -- template r ./chart
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "wrapper: empty stdout adds no -f and helm flags reach the child helm" {
  # "helm env NAME" rejects -f. NAME doubles as the chart dir the wrapper needs.
  for check in HELM_KUBECONTEXT=ctx1 HELM_NAMESPACE=ns1 HELM_DEBUG=true; do
    ln -s chart "${check%=*}"
    run --separate-stderr helm shell noop.sh --kube-context ctx1 -n ns1 --debug -- env "${check%=*}"
    [ "$status" -eq 0 ]
    [ "$output" = "${check#*=}" ]
  done
}

@test "wrapper: rejects paths, missing scripts, symlinks out of script/" {
  printf '#!/bin/sh\necho "a: evil"\n' >evil.sh && chmod +x evil.sh
  ln -s ../../evil.sh chart/script/link.sh
  for s in ../../evil.sh missing.sh link.sh ..; do
    run helm shell "$s" -- template r ./chart
    [ "$status" -ne 0 ]
    [[ "$output" != *"out:"* ]]
  done
}

@test "wrapper: rejects non-executable script" {
  chmod -x chart/script/a.sh
  run helm shell a.sh -- template r ./chart
  [ "$status" -ne 0 ]
  [[ "$output" == *"not executable"* ]]
}

@test "wrapper: usage error without -- or local chart" {
  run helm shell a.sh template r ./chart
  [ "$status" -ne 0 ]
  [[ "$output" == *"usage"* ]]
  run helm shell a.sh -- template r repo/remote
  [ "$status" -ne 0 ]
  [[ "$output" == *"local chart"* ]]
}

@test "wrapper: arguments are not glob-expanded or evaluated" {
  touch glob1 chart/glob2
  run helm shell 'a.sh * $(id)' -- template r ./chart
  [[ "$output" == *'a=*$(id);'* ]]
}

@test "wrapper: a newline separates arguments like any whitespace" {
  run helm shell $'a.sh p1\np2' -- template r ./chart
  [[ "$output" == *"a=p1p2;"* ]]
}

@test "wrapper: generated values go before a combined -if flag" {
  # Stub helm: "upgrade" would need a cluster.
  HELM_BIN=echo run "$repo/plugins/shell/run.sh" a.sh -- upgrade -if user.yaml r ./chart
  [ "$status" -eq 0 ]
  [[ "$output" == "upgrade -f $TMPDIR/"*"/0.yaml -if user.yaml r ./chart" ]]
}

@test "both: an exported CDPATH does not redirect the chart lookup" {
  mkdir -p other && cp -R chart other/chart
  printf '#!/bin/sh\necho "a: wrong"\n' >other/chart/script/a.sh
  export CDPATH="$PWD/other"
  run helm shell a.sh -- template r chart
  [[ "$output" == *"a=A;"* ]]
  run helm template r chart -f shell://chart/script/a.sh
  [[ "$output" == *"a=A;"* ]]
}

@test "getter: -f shell:// runs script with arguments" {
  run helm template r ./chart -f "shell://./chart/script/a.sh p1 p2" -f shell://chart/script/b.sh
  [ "$status" -eq 0 ]
  [[ "$output" == *"a=p1p2;b=B"* ]]
}

@test "getter: failing script stops helm" {
  run helm template r ./chart -f shell://./chart/script/fail.sh
  [ "$status" -ne 0 ]
}

@test "getter: rejects scripts outside a chart script/ dir" {
  printf '#!/bin/sh\necho "a: evil"\n' >chart/evil.sh && chmod +x chart/evil.sh
  run helm template r ./chart -f shell://./chart/evil.sh
  [ "$status" -ne 0 ]
  run helm template r ./chart -f shell://./chart/script/../evil.sh
  [ "$status" -ne 0 ]
}

@test "example: dashboard json round-trips through gzipJson, deterministically" {
  ex="$repo/examples/grafana-dashboard"
  run helm shell compress_dashboard.sh -- template r "$ex"
  [ "$status" -eq 0 ]
  first="$output"
  [[ "$first" == *"kind: GrafanaDashboard"* ]]
  b64="$(sed -n 's/^ *gzipJson: "\{0,1\}\([A-Za-z0-9+\/=]*\)"\{0,1\}$/\1/p' <<<"$first")"
  diff <(base64 -d <<<"$b64" | gunzip) "$ex/dashboards/simple.json"
  run helm shell compress_dashboard.sh -- template r "$ex"
  [ "$output" = "$first" ]
}
