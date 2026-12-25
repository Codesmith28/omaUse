#!/usr/bin/env bash
# Makes sure bin/omause is the tracker built for this plugin version: downloads
# it from the matching GitHub release, checksum verified, unless already here.
set -euo pipefail

fail() { echo "fetch-binary: $*" >&2; exit 1; }

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
binary="$root/plugin/bin/omause"
version="$(jq -er .version "$root/manifest.json")"
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "bad version in manifest.json: $version"

if [[ "$("$binary" --version 2>/dev/null)" == "omause $version" ]]; then exit 0; fi

arch="$(uname -m)"
[[ $arch == x86_64 || $arch == aarch64 ]] || fail "no prebuilt tracker for $arch"
asset="omause-linux-$arch"
release="https://github.com/codesmith28/omaUse/releases/download/v$version"

# Beside the plugin folder, not in it: the shell reloads a plugin, stopping this
# script, as soon as anything inside changes.
work="$(mktemp -d "$root/../.omause.XXXXXX")"
trap 'rm -rf "$work"' EXIT

for file in "$asset" SHA256SUMS; do
  curl -fsSL --proto '=https' --connect-timeout 10 --max-time 120 --max-filesize 20000000 \
    -o "$work/$file" "$release/$file" || fail "could not download $release/$file"
done

(cd "$work" && grep -E "^[0-9a-f]{64}  $asset\$" SHA256SUMS | sha256sum --check --quiet --strict -) \
  || fail "checksum mismatch for $asset"

chmod 755 "$work/$asset"
[[ "$("$work/$asset" --version)" == "omause $version" ]] || fail "the downloaded tracker does not run (is sqlite installed?)"

mkdir -p "$root/plugin/bin"
mv -f "$work/$asset" "$binary"
