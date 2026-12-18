#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

omarchy plugin disable "$PLUGIN_ID" || true
rm -rf "$PLUGIN_DIR"
if [ "${PURGE:-0}" = "1" ]; then
  rm -rf "$STATE_DIR"
fi
