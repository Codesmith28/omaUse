#!/usr/bin/env bash
# Shared configuration and helpers for omaUse scripts.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

PLUGIN_ID="${PLUGIN_ID:-codesmith28.omause}"
PLUGIN_DIR="${PLUGIN_DIR:-$HOME/.config/omarchy/plugins/$PLUGIN_ID}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/omause"
SHELL_CONFIG="${SHELL_CONFIG:-$HOME/.config/omarchy/shell.json}"

# Expects the tracker in plugin/bin already.
install_plugin_files() {
  # Asked before any file changes: the shell rewrites its config in answer to
  # them, and a read during that write finds nothing.
  PLUGIN_WAS_ENABLED=0
  if grep -q "\"$PLUGIN_ID\"" "$SHELL_CONFIG" 2>/dev/null; then PLUGIN_WAS_ENABLED=1; fi
  mkdir -p "$PLUGIN_DIR"
  find "$PLUGIN_DIR" -maxdepth 1 -mindepth 1 -exec rm -rf {} +
  cp -r "$REPO_ROOT/manifest.json" "$REPO_ROOT/plugin" "$PLUGIN_DIR/"
  omarchy plugin validate "$PLUGIN_DIR"
}

reload_shell_plugin() {
  if [ "$PLUGIN_WAS_ENABLED" = 1 ]; then
    # reloadPlugins keeps already loaded QML cached, so an update needs a restart.
    omarchy restart shell
  else
    omarchy-shell shell rescanPlugins || true
    omarchy plugin enable "$PLUGIN_ID"
  fi
}
