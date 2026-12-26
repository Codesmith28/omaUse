#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

cargo build --manifest-path "$REPO_ROOT/core/Cargo.toml" --release
install -Dm755 "$REPO_ROOT/core/target/release/omause" "$REPO_ROOT/plugin/bin/omause"
install_plugin_files
# The plugin only runs the tracker pinned there; in the installed copy that is this build.
echo "$(sha256sum < "$PLUGIN_DIR/plugin/bin/omause" | cut -d' ' -f1)  omause-linux-$(uname -m)" > "$PLUGIN_DIR/plugin/SHA256SUMS"
reload_shell_plugin
