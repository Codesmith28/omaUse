#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

"$REPO_ROOT/plugin/fetch-binary.sh"
install_plugin_files
reload_shell_plugin
