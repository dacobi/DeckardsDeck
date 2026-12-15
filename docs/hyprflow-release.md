# Publishing Forked `hyprflow` Releases for Deckard's Deck

`install.sh` downloads the latest precompiled `hyprflow` binary automatically from
`https://github.com/dacobi/hyprflow/releases/latest/download/` into `~/.local/bin/hyprflow`
via [install-hyprflow.sh](../sekaipop/scripts/system/install-hyprflow.sh).

## Expected Release Assets

Every GitHub Release on `dacobi/hyprflow` should include:

| Asset | Contents |
|---|---|
| `hyprflow-linux-x86_64.tar.gz` | Static stripped `hyprflow` executable (`x86_64-unknown-linux-musl`) |
| `hyprflow-linux-aarch64.tar.gz` | *(Optional)* Static stripped `hyprflow` executable (`aarch64-unknown-linux-musl`) |
| `SHA256SUMS` | Output of `sha256sum hyprflow-linux-*.tar.gz` |

Because the asset filenames are stable across releases, `install.sh` never needs to be edited when you publish a new `hyprflow` version — it checks the `/releases/latest` tag redirect, skips downloading when already up to date, and verifies `SHA256SUMS` before atomically replacing `~/.local/bin/hyprflow`.

---

## Option 1: Automated GitHub Actions Workflow (Recommended)

Commit this file as `.github/workflows/release.yml` in `dacobi/hyprflow`:

```yaml
name: Release

on:
  push:
    tags:
      - "v*"
  workflow_dispatch:

permissions:
  contents: write

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - uses: dtolnay/rust-toolchain@stable
        with:
          targets: x86_64-unknown-linux-musl

      - name: Install musl-tools
        run: sudo apt-get update && sudo apt-get install -y musl-tools

      - name: Build static x86_64 binary
        run: |
          cargo build --release --target x86_64-unknown-linux-musl
          strip target/x86_64-unknown-linux-musl/release/hyprflow

      - name: Package tarball and SHA256SUMS
        run: |
          mkdir -p dist
          tar -C target/x86_64-unknown-linux-musl/release -czf dist/hyprflow-linux-x86_64.tar.gz hyprflow
          (cd dist && sha256sum hyprflow-linux-*.tar.gz > SHA256SUMS)

      - name: Publish GitHub Release
        uses: softprops/action-gh-release@v2
        with:
          files: |
            dist/hyprflow-linux-x86_64.tar.gz
            dist/SHA256SUMS
          generate_release_notes: true
```

Then publish a new release anytime by tagging and pushing:

```sh
git tag v0.2.1-deck1
git push origin v0.2.1-deck1
```

---

## Option 2: Manual Upload with `gh` CLI

From your local `hyprflow` checkout (after `cargo build --release --target x86_64-unknown-linux-musl` or `cargo build --release`):

```sh
BIN_DIR=target/x86_64-unknown-linux-musl/release   # or target/release
mkdir -p dist
cp "$BIN_DIR/hyprflow" dist/hyprflow
strip dist/hyprflow
tar -C dist -czf dist/hyprflow-linux-x86_64.tar.gz hyprflow
(cd dist && sha256sum hyprflow-linux-x86_64.tar.gz > SHA256SUMS)

gh release create v0.2.1-deck1 \
  --repo dacobi/hyprflow \
  --title "v0.2.1-deck1" \
  --generate-notes \
  dist/hyprflow-linux-x86_64.tar.gz \
  dist/SHA256SUMS
```

## Updating Manually on Any Machine

```sh
bash ~/.config/quickshell/sekaipop/scripts/system/install-hyprflow.sh
# Or force re-download:
bash ~/.config/quickshell/sekaipop/scripts/system/install-hyprflow.sh --force
```
