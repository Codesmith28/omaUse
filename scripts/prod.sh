#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

ensure_sqlite_dep

ARCH="$(uname -m)"
case "$ARCH" in
  x86_64|aarch64) ;;
  *)
    echo "Unsupported architecture: $ARCH" >&2
    exit 1
    ;;
esac

ASSET="omause-linux-$ARCH"
TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

download_release_assets() {
  local base_url="https://github.com/$REPO/releases/latest/download"
  if curl -fsSL "$base_url/$ASSET" -o "$TMPDIR/$ASSET" \
    && curl -fsSL "$base_url/SHA256SUMS" -o "$TMPDIR/SHA256SUMS"; then
    return 0
  fi

  if command -v gh >/dev/null 2>&1; then
    echo "curl download failed; retrying via gh release download..." >&2
    rm -f "$TMPDIR/$ASSET" "$TMPDIR/SHA256SUMS"
    gh release download --repo "$REPO" --pattern "$ASSET" --pattern "SHA256SUMS" --dir "$TMPDIR"
    return 0
  fi

  echo "Failed to download release assets from $base_url (if $REPO is private, install/authenticate gh or run make dev)." >&2
  return 1
}

download_release_assets

(
  cd "$TMPDIR"
  grep -E "^[0-9a-f]{64}  ${ASSET}$" SHA256SUMS > SHA256.one
  [ "$(wc -l < SHA256.one)" -eq 1 ]
  sha256sum -c SHA256.one
)

install_plugin_files "$TMPDIR/$ASSET"
reload_shell_plugin
