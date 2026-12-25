#!/usr/bin/env bash
# Fails unless manifest.json, Cargo.toml, Cargo.lock and CHANGELOG.md agree on the
# version, and the release tag too when one is given: check-version.sh v1.2.3
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
version="$(jq -er .version manifest.json)"
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "manifest.json: bad version '$version'" >&2; exit 1; }

check() { [[ $2 == "$version" ]] || { echo "$1 has version '$2', manifest.json has '$version'" >&2; exit 1; }; }
check core/Cargo.toml "$(sed -n 's/^version = "\(.*\)"$/\1/p' core/Cargo.toml | head -1)"
check core/Cargo.lock "$(sed -n '/^name = "omause"$/{n;s/^version = "\(.*\)"$/\1/p}' core/Cargo.lock)"
check CHANGELOG.md "$(sed -n 's/^## \([0-9.]*\) - .*/\1/p' CHANGELOG.md | head -1)"
if [[ $# -gt 0 ]]; then check "tag $1" "${1#v}"; fi
echo "version $version is consistent"
