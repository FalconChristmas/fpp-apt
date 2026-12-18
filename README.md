# fpp-apt — FPP's Debian apt repository

Signed apt repo served via GitHub Pages at
**https://falconchristmas.github.io/fpp-apt**.

- `pool/` — the `.deb` files (committed; the source of truth). Dependency build
  workflows (e.g. `FalconChristmas/nocc`) push debs here, under a component:
  - `pool/main/` — what every FPP version reads (nocc).
  - `pool/fpp11/` (and later `fpp12`, ...) — packages for one FPP version only,
    which its installer lists and earlier versions never see: FPP 11's newer
    drogon replaces Debian's under the same package names, which an FPP 10
    player must not pick up.
  Each directory under `pool/` is indexed as its own component and nothing
  else; a `.deb` directly under `pool/` is refused.
- `dists/` — **generated at publish time**, not committed. The `reindex` workflow
  scans `pool/`, signs the metadata, and deploys `pool/` + `dists/` to Pages.
- `.github/workflows/reindex.yml` — runs on any `pool/**` change.

The re-index logic is `apt-reindex.sh`, here.

## Install on a device

```
sudo wget -qO /usr/share/keyrings/fpp-archive-keyring.gpg \
    https://falconchristmas.github.io/fpp-apt/fpp-archive-keyring.gpg
sudo tee /etc/apt/sources.list.d/fpp.sources >/dev/null <<'EOF'
Types: deb
URIs: https://falconchristmas.github.io/fpp-apt
Suites: trixie
Components: main
Signed-By: /usr/share/keyrings/fpp-archive-keyring.gpg
EOF
sudo apt-get update && sudo apt-get install nocc
```

An FPP 11 player lists its own component too: `Components: main fpp11`.
