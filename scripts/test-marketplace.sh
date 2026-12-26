#!/usr/bin/env bash
# Checks which marketplace request submit-marketplace.sh makes, with gh and curl faked.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
printf '#!/bin/sh\ncat "${SUMS:-plugin/SHA256SUMS}"\n' > "$tmp/curl"
cat > "$tmp/gh" <<'GH'
#!/usr/bin/env bash
if [[ $1 == api ]]; then printf '%s' "$ISSUES"; else echo "$1 $2 $3 | $*" | head -1; fi
GH
chmod +x "$tmp/gh" "$tmp/curl"

issue() { # number, title, state, label, extra body
  jq -nc --argjson n "$1" --arg t "$2" --arg s "$3" --arg l "$4" --arg b "${5:-}" \
    '{number: $n, title: $t, state: $s, labels: [{name: $l}], body: ("https://github.com/Codesmith28/omaUse " + $b)}'
}
expect() { # description, issues, pattern
  local out
  out="$(ISSUES="$2" PATH="$tmp:$PATH" scripts/submit-marketplace.sh 2>&1 || true)"
  [[ $out == $3 ]] || { echo "FAIL $1: $out" >&2; exit 1; }
}

listed="$(issue 1 '[Plugin]: omaUse' closed listed)"
other='{"number":9,"title":"[Plugin]: Omalt-tab","state":"closed","labels":[{"name":"listed"}],"body":"https://github.com/Codesmith28/omalt-tab"}'
expect "first submission" "[$other]" 'issue create*\[Plugin\]: omaUse*'
expect "waiting submission is edited" "[$(issue 2 '[Plugin]: omaUse' open validated)]" 'issue edit 2*\[Plugin\]: omaUse*'
expect "rejected submission is not repeated" "[$(issue 2 '[Plugin]: omaUse' closed needs-fixes)]" '*#2 was closed without a listing*'
expect "listed plugin gets an update" "[$listed]" 'issue create*\[Verify\]: Update codesmith28.omause*'
expect "open update is edited" "[$(issue 3 '[Verify]: Update' open validated),$listed]" 'issue edit 3*\[Verify\]*'
expect "same commit is left alone" "[$(issue 3 '[Verify]: Update' open validated "$(git rev-parse HEAD)"),$listed]" '#3 already asks for*'
SUMS=/dev/null expect "commit without the released checksums" "[]" '*SHA256SUMS does not match*'
echo "marketplace requests ok"
