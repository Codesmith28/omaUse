#!/usr/bin/env bash
# Checks that fetch-binary.sh never runs a tracker that SHA256SUMS does not pin, with curl faked.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
plugin="$tmp/plugins/omause/plugin"
mkdir -p "$plugin/bin" "$tmp/path"
cp manifest.json "$plugin/.."
cp plugin/fetch-binary.sh "$plugin"

printf '#!/bin/sh\necho "omause %s"\n' "$(jq -r .version manifest.json)" > "$tmp/good"
printf '#!/bin/sh\ntouch "%s"\necho "omause %s"\n' "$tmp/ran" "$(jq -r .version manifest.json)" > "$tmp/bad"
chmod +x "$tmp/good" "$tmp/bad"
echo "$(sha256sum < "$tmp/good" | cut -d' ' -f1)  omause-linux-$(uname -m)" > "$plugin/SHA256SUMS"

cat > "$tmp/path/curl" <<'CURL'
#!/usr/bin/env bash
[[ -n $SERVED ]] || exit 22
while [[ $1 != -o ]]; do shift; done
cp "$SERVED" "$2"
CURL
chmod +x "$tmp/path/curl"

expect() { # description, cached file, served file, exit code, tracker left in place
  local code=0
  rm -f "$plugin/bin/omause"
  if [[ -n $2 ]]; then cp "$2" "$plugin/bin/omause"; fi
  SERVED="$3" PATH="$tmp/path:$PATH" "$plugin/fetch-binary.sh" 2>/dev/null || code=$?
  [[ $code == "$4" ]] || { echo "FAIL $1: exit code $code" >&2; exit 1; }
  [[ ! -e $tmp/ran ]] || { echo "FAIL $1: an unpinned tracker ran" >&2; exit 1; }
  [[ -z $5 ]] || cmp -s "$5" "$plugin/bin/omause" || { echo "FAIL $1: wrong tracker installed" >&2; exit 1; }
}

expect "fresh install" "" "$tmp/good" 0 "$tmp/good"
expect "pinned tracker needs no download" "$tmp/good" "" 0 "$tmp/good"
expect "unpinned cached tracker is replaced" "$tmp/bad" "$tmp/good" 0 "$tmp/good"
expect "unpinned cached tracker, offline" "$tmp/bad" "" 1 ""
expect "replaced release asset" "" "$tmp/bad" 1 ""
: > "$plugin/SHA256SUMS"
expect "no pin" "$tmp/good" "$tmp/good" 1 ""
echo "tracker verification ok"
