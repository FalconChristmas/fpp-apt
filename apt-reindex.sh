#!/bin/bash
#############################################################################
# apt-reindex.sh - Regenerate + sign the FPP apt repo index from its pool.
#
# The FalconChristmas/fpp-apt repository IS the state: pool/ holds every .deb
# (contributed by per-tool build workflows like FalconChristmas/nocc). This
# script scans that pool and (re)writes the dists/ metadata, then GPG-signs it.
# It NEVER rebuilds packages -- adding a dependency is just "drop its .deb into
# pool/, re-run this". Existing packages are untouched.
#
# It's stateless: the committed pool/ is the only source of truth (no aptly DB
# to persist across CI runs). Runs on any Debian/Ubuntu host or GitHub runner
# with apt-utils.
#
# Usage:
#   apt-reindex.sh --repo <fpp-apt checkout> [--dist trixie] \
#       [--gpg-key <id>] [--origin FPP] [--label "FPP apt repo"]
#
# Components: each directory under pool/ is one, indexed from that directory
# only -- pool/main/ is what every FPP version reads; pool/fpp11/ (and later
# fpp12, ...) holds packages only that FPP version's installer lists, such as
# a newer drogon that must not reach the players of an earlier version.  A
# component's packages never appear in another's index.
#
# With --gpg-key it writes signed InRelease + Release.gpg (required for a real
# repo). Without it, the repo is UNSIGNED (clients need [trusted=yes]); TESTING
# ONLY. In CI the key comes from an fpp-apt Actions secret.
#############################################################################

set -euo pipefail

REPO=""; DIST="trixie"; GPG_KEY=""
ORIGIN="FPP"; LABEL="FPP apt repo"
while [ $# -gt 0 ]; do
    case "$1" in
        --repo)      REPO="$2"; shift 2 ;;
        --dist)      DIST="$2"; shift 2 ;;
        --component) echo "apt-reindex: --component is gone: each pool/<component>/ is indexed" >&2; exit 2 ;;
        --gpg-key)   GPG_KEY="$2"; shift 2 ;;
        --origin)    ORIGIN="$2"; shift 2 ;;
        --label)     LABEL="$2"; shift 2 ;;
        -h|--help)   sed -n '2,36p' "$0"; exit 0 ;;
        *) echo "apt-reindex: unknown option: $1" >&2; exit 2 ;;
    esac
done
[ -n "$REPO" ] || { echo "apt-reindex: --repo required" >&2; exit 2; }
REPO="$(readlink -f "$REPO")"
[ -d "$REPO/pool" ] || { echo "apt-reindex: $REPO/pool not found (put .debs under pool/)" >&2; exit 1; }
command -v apt-ftparchive   >/dev/null 2>&1 || { echo "apt-reindex: apt-ftparchive missing (apt-get install apt-utils)" >&2; exit 1; }
command -v dpkg-scanpackages >/dev/null 2>&1 || { echo "apt-reindex: dpkg-scanpackages missing (apt-get install dpkg-dev)" >&2; exit 1; }

# Architectures actually present in the pool (fall back to the standard set).
ARCHES="$(find "$REPO/pool" -name '*.deb' -exec dpkg-deb -f {} Architecture \; 2>/dev/null | sort -u | tr '\n' ' ' | sed 's/ *$//')"
[ -n "$ARCHES" ] || ARCHES="armhf arm64 amd64"
cd "$REPO"
# A .deb straight under pool/ belongs to no component: refuse it rather than
# guess (putting it in main would offer it to every FPP version).
STRAY="$(find pool -maxdepth 1 -name '*.deb' | head -1)"
[ -z "$STRAY" ] || { echo "apt-reindex: $STRAY is in no component: move it under pool/<component>/" >&2; exit 1; }
COMPONENTS="$(find pool -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort | tr '\n' ' ' | sed 's/ *$//')"
[ -n "$COMPONENTS" ] || COMPONENTS="main"
echo "==> Re-indexing $REPO  dist=$DIST components=[$COMPONENTS] arches=[$ARCHES]"

# Per-component, per-arch Packages index from that component's own pool
# directory (Filename paths come out relative to the repo root, e.g.
# pool/main/n/nocc/...). --multiversion keeps every version in the index so
# older releases stay installable (rollback).
rm -rf "dists/$DIST"
for comp in $COMPONENTS; do
    for arch in $ARCHES; do
        d="dists/$DIST/$comp/binary-$arch"
        mkdir -p "$d"
        if [ -d "pool/$comp" ]; then
            dpkg-scanpackages --multiversion --arch "$arch" "pool/$comp" /dev/null > "$d/Packages" 2>/dev/null
        else
            : > "$d/Packages"
        fi
        gzip -9kf "$d/Packages"
        echo "  $comp/$arch: $(grep -c '^Package:' "$d/Packages" 2>/dev/null || echo 0) package(s)"
    done
done

apt-ftparchive \
    -o APT::FTPArchive::Release::Origin="$ORIGIN" \
    -o APT::FTPArchive::Release::Label="$LABEL" \
    -o APT::FTPArchive::Release::Suite="$DIST" \
    -o APT::FTPArchive::Release::Codename="$DIST" \
    -o APT::FTPArchive::Release::Components="$COMPONENTS" \
    -o APT::FTPArchive::Release::Architectures="$ARCHES" \
    release "$REPO/dists/$DIST" > "$REPO/dists/$DIST/Release"

if [ -n "$GPG_KEY" ]; then
    rm -f "$REPO/dists/$DIST/InRelease" "$REPO/dists/$DIST/Release.gpg"
    gpg --batch --yes --local-user "$GPG_KEY" --clearsign \
        -o "$REPO/dists/$DIST/InRelease" "$REPO/dists/$DIST/Release"
    gpg --batch --yes --local-user "$GPG_KEY" --detach-sign --armor \
        -o "$REPO/dists/$DIST/Release.gpg" "$REPO/dists/$DIST/Release"
    echo "==> Signed with GPG key $GPG_KEY"
else
    echo "WARNING: no --gpg-key -> UNSIGNED repo (clients need [trusted=yes]); TESTING ONLY." >&2
fi

touch "$REPO/.nojekyll"   # GitHub Pages: serve dists/ verbatim, no Jekyll
echo "==> Done. Published tree under $REPO (dists/ + pool/)."
