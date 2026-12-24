# Packaged tarballs must work on their own, without the repo.
bats_require_minimum_version 1.5.0

setup() {
  repo="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export HELM_DATA_HOME="$BATS_TEST_TMPDIR/data" TMPDIR="$BATS_TEST_TMPDIR/tmp"
  export HELM_PLUGINS="$HELM_DATA_HOME/plugins"
  mkdir -p "$HELM_PLUGINS" "$TMPDIR"
  dist="$BATS_TEST_TMPDIR/dist"
}

teardown() {
  # Only the throwaway keyring made by the signing test.
  if [[ ${GNUPGHOME:-} == /tmp/helm-shell-gpg.* ]]; then
    gpgconf --kill all
    rm -rf -- "$GNUPGHOME"
  fi
}

smoke() {
  ex="$repo/examples/grafana-dashboard"
  run helm shell compress_dashboard.sh -- template r "$ex"
  [ "$status" -eq 0 ]
  [[ "$output" == *"gzipJson:"* ]]
  run helm template r "$ex" -f "shell://$ex/script/compress_dashboard.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"gzipJson:"* ]]
}

@test "package: unsigned tarballs install and run" {
  HELM_SIGN=false run "$repo/mise-tasks/package" "$dist"
  [ "$status" -eq 0 ]
  [ -z "$(ls -A "$TMPDIR")" ]
  for t in "$dist"/*.tgz; do helm plugin install --verify=false "$t"; done
  [ -f "$HELM_PLUGINS/shell/lib/run-script.sh" ]
  [ ! -L "$HELM_PLUGINS/shell/lib" ]
  smoke
}

@test "package: signs by default with a passphrase-protected key" {
  # Short path: gpg-agent sockets have a length limit.
  export GNUPGHOME="$(mktemp -d /tmp/helm-shell-gpg.XXXXXX)"
  echo secret >"$GNUPGHOME/pass"
  printf 'pinentry-mode loopback\npassphrase-file %s\n' "$GNUPGHOME/pass" >"$GNUPGHOME/gpg.conf"
  gpg --batch --quiet --quick-generate-key 'Test User <test@example.invalid>' rsa2048 sign never
  fpr="$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"

  HELM_SIGN_KEY="$fpr" HELM_SIGN_PASSPHRASE_FILE="$GNUPGHOME/pass" \
    run "$repo/mise-tasks/package" "$dist"
  [ "$status" -eq 0 ]
  [ -z "$(ls -A "$TMPDIR")" ] # exported secret key is gone
  for t in "$dist"/*.tgz; do
    helm plugin install --keyring "$dist/pubring.gpg" "$t"
  done
  smoke
}

@test "package: unknown signing key fails instead of building unsigned" {
  export GNUPGHOME="$(mktemp -d /tmp/helm-shell-gpg.XXXXXX)"
  HELM_SIGN_KEY=nobody run "$repo/mise-tasks/package" "$dist"
  [ "$status" -ne 0 ]
  [ -z "$(ls "$dist")" ]
}
