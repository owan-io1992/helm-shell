# helm-shell

Run shell scripts shipped with a chart to generate values before `helm <cmd>`.
Inspired by [helm-secrets](https://github.com/jkroepke/helm-secrets). Helm 4, Linux and macOS 12.3+.

## Install

Helm allows one type per plugin, so there are two.

From release tarballs:

```bash
helm plugin install ./shell-0.1.0.tgz          # helm shell ...
helm plugin install ./shell-getter-0.1.0.tgz   # -f shell://...
```

Signed tarballs need the `.prov` file next to them and your public key in `--keyring`.
Unsigned tarballs need `--verify=false`.

From a clone (keep the clone; the plugins are linked into it):

```bash
helm plugin install ./plugins/shell
helm plugin install ./plugins/shell-getter
```

Installing straight from a Git URL is not supported.

## Usage

Wrapper: script names are relative to `<chart>/script/`, and `--` is required.

```bash
helm shell compress_dashboard.sh -- install myrel ./chart
helm shell "a.sh p1 p2" b.sh -- upgrade myrel ./chart -f prod.yaml
```

Native commands: give the path to the script.

```bash
helm install myrel ./chart -f "shell://./chart/script/a.sh p1 p2"
```

## Writing a script

- Put it in the chart's `script/` directory, with a shebang and `chmod +x`. Any language works.
- **stdout** is values YAML (empty output is ignored). Log to **stderr**.
- It runs in the chart root; `HELM_SHELL_CHART_DIR` holds that path.
- A non-zero exit stops helm.

## Behaviour and limits

- Scripts run in the order given.
- With the wrapper, your own `-f` and `--set` override generated values.
  With `shell://`, the usual Helm order applies (later `-f` wins).
- Only local chart directories. Remote charts (repo, OCI) are not supported.
- Arguments are split on whitespace; they cannot contain spaces.
  In `shell://` they cannot contain commas either (Helm splits `-f` on commas),
  a literal `%` must be followed by two hex digits (Helm parses it as a URL),
  and the chart path cannot contain spaces.

**Scripts run with your user's full permissions. Only run them from charts you trust.**

## Example

[`examples/grafana-dashboard`](examples/grafana-dashboard) gzips `dashboards/*.json` into
[`gzipJson`](https://grafana.github.io/grafana-operator/docs/examples/dashboard/gzip_json/readme/):

```bash
helm shell compress_dashboard.sh -- template demo ./examples/grafana-dashboard
```

## Development

```bash
mise install
mise run test
```

## Packaging

```bash
mise run package                    # signed tarballs, .prov and pubring.gpg in dist/
HELM_SIGN=false mise run package    # unsigned
```

Signing uses the gpg key in `HELM_SIGN_KEY` (set in `mise.toml`, override in `mise.local.toml`).
The secret key is exported to a private temp dir and removed afterwards.
If it has a passphrase, gpg and Helm prompt for it, or set `HELM_SIGN_PASSPHRASE_FILE` for Helm.

Publish `pubring.gpg` for installers; it contains the key's uid, including any email.
The version comes from each `plugin.yaml`.
