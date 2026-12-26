#!/usr/bin/env bash
# Asks the Omarchy plugin marketplace to list omaUse, or to publish this commit
# if it is listed already. Needs GH_TOKEN; --dry-run prints instead of filing.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
market=omacom/omarchy-plugin-marketplace
owner=codesmith28
url="https://github.com/$owner/omaUse"
id="$(jq -er .id manifest.json)"
version="$(jq -er .version manifest.json)"
commit="$(git rev-parse HEAD)"

fail() { echo "submit-marketplace: $*" >&2; exit 1; }

# Users get this commit, so it has to pin the tracker that anyone can download.
curl -fsSL "$url/releases/download/v$version/SHA256SUMS" | cmp -s - plugin/SHA256SUMS \
  || fail "plugin/SHA256SUMS does not match a public release v$version"

submission() {
  cat <<BODY
### Repository URL

$url

### Category

Productivity

### Tags

bar, system, quickshell

### Suggest a missing tag

_No response_

### Maintainer notes

Release v$version, commit $commit.

- Tracks active screen time and the focused app ID. No window titles, keystrokes or telemetry. Data stays in a local SQLite database.
- The tracker is a small Rust program, built from this repository by GitHub Actions. On first start, plugin/fetch-binary.sh downloads the one for this version from the repository's releases. It is run only if it matches the SHA-256 pinned in this commit's plugin/SHA256SUMS, and so is a copy already on disk. That is the plugin's only network access.
- Runs as the user, without root. scripts/uninstall.sh is a development helper; omarchy plugin remove is all a user needs.

### Submission checklist

- [x] The repository is public and contains installation and removal instructions.
- [x] I have documented the plugin license and any external dependencies.
- [x] I confirm that I own or have permission to submit this plugin and its preview assets.
- [x] The plugin does not overwrite user configuration without explicit consent.
- [x] I understand that approval is for listing and is not a security review.
BODY
}

update() {
  cat <<BODY
### Verification action

Verify and publish a newer upstream commit

### Plugin ID

$id

### Repository URL

$url

### Target commit

$commit

### Verification acknowledgment

- [x] I understand that only the exact target commit can become a verified marketplace snapshot and that verification is not a security audit.

### Standard installation acknowledgment

- [x] I confirm that this listed root plugin supports the standard Omarchy installation path and does not require manual setup.
BODY
}

issues="$(gh api --paginate "repos/$market/issues?creator=$owner&state=all&per_page=100" \
  | jq -s --arg url "$url" '[add[] | select((.body // "" | ascii_downcase | contains($url | ascii_downcase)))]')"
# pick <title prefix> <jq condition>: number of the newest such issue, or nothing.
pick() { jq -r --arg t "$1" "[.[] | select((.title | startswith(\$t)) and ($2))][0].number // empty" <<<"$issues"; }

if [[ -n "$(pick "[Plugin]:" 'any(.labels[]; .name == "listed")')" ]]; then
  title="[Verify]: Update $id to v$version (${commit:0:7})"
  body="$(update)"
  open="$(pick "[Verify]:" '.state == "open"')"
else
  title="[Plugin]: omaUse"
  body="$(submission)"
  open="$(pick "[Plugin]:" '.state == "open"')"
  closed="$(pick "[Plugin]:" '.state == "closed"')"
  [[ -n $open || -z $closed ]] || fail "submission #$closed was closed without a listing; settle it there first"
fi

if [[ ${1:-} == --dry-run ]]; then
  printf '%s\n%s\n\n%s\n' "${open:+would edit #$open}" "$title" "$body"
elif jq -e --arg c "$commit" --arg n "${open:-0}" 'any(.[]; (.number | tostring) == $n and (.body | contains($c)))' <<<"$issues" >/dev/null; then
  echo "#$open already asks for $commit"
elif [[ -n $open ]]; then
  # The marketplace validates again when an issue is edited, and asks for no duplicates.
  gh issue edit "$open" --repo "$market" --title "$title" --body "$body"
else
  gh issue create --repo "$market" --title "$title" --body "$body"
fi
