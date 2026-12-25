#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

cargo build --manifest-path "$REPO_ROOT/core/Cargo.toml" --release
install -Dm755 "$REPO_ROOT/core/target/release/omause" "$REPO_ROOT/plugin/bin/omause"
install_plugin_files
reload_shell_plugin
