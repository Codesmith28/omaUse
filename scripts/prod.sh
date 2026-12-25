#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# A local build of the same version would pass for the release.
rm -f "$REPO_ROOT/plugin/bin/omause"
"$REPO_ROOT/plugin/fetch-binary.sh"
install_plugin_files
reload_shell_plugin
