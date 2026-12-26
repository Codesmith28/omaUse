#!/usr/bin/env bash
# Makes sure bin/omause is the tracker this commit pins in SHA256SUMS: downloads
# it from the matching GitHub release unless already here. Nothing is run before
# its checksum matches.
set -euo pipefail

fail() { echo "fetch-binary: $*" >&2; exit 1; }

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
binary="$root/plugin/bin/omause"
arch="$(uname -m)"
[[ $arch == x86_64 || $arch == aarch64 ]] || fail "no prebuilt tracker for $arch"
asset="omause-linux-$arch"
pinned="$(sed -nE "s/^([0-9a-f]{64})  $asset\$/\1/p" "$root/plugin/SHA256SUMS")"
[[ $pinned =~ ^[0-9a-f]{64}$ ]] || fail "no checksum for $asset in SHA256SUMS"

is_pinned() { [[ -f $1 && "$(sha256sum < "$1")" == "$pinned  -" ]]; }

if is_pinned "$binary"; then exit 0; fi

version="$(jq -er .version "$root/manifest.json")"
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "bad version in manifest.json: $version"
url="https://github.com/codesmith28/omaUse/releases/download/v$version/$asset"

# Beside the plugin folder, not in it: the shell reloads a plugin, stopping this
# script, as soon as anything inside changes.
work="$(mktemp -d "$root/../.omause.XXXXXX")"
trap 'rm -rf "$work"' EXIT

curl -fsSL --proto '=https' --connect-timeout 10 --max-time 120 --max-filesize 20000000 \
  -o "$work/$asset" "$url" || fail "could not download $url"
is_pinned "$work/$asset" || fail "checksum mismatch for $asset"

chmod 755 "$work/$asset"
[[ "$("$work/$asset" --version)" == "omause $version" ]] || fail "the downloaded tracker does not run (is sqlite installed?)"

mkdir -p "$root/plugin/bin"
mv -f "$work/$asset" "$binary"
