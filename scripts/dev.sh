#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

cargo build --manifest-path "$REPO_ROOT/core/Cargo.toml" --release
install_plugin_files "$REPO_ROOT/core/target/release/omause"
reload_shell_plugin
