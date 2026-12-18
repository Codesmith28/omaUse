#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

cargo test --manifest-path "$REPO_ROOT/core/Cargo.toml"
omarchy plugin validate "$REPO_ROOT/plugin"
