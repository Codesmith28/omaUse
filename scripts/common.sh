#!/usr/bin/env bash
# Shared configuration and helpers for omaUse scripts.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

PLUGIN_ID="${PLUGIN_ID:-codesmith28.omause}"
PLUGIN_DIR="${PLUGIN_DIR:-$HOME/.config/omarchy/plugins/$PLUGIN_ID}"
REPO="${REPO:-codesmith28/omaUse}"
STATE_DIR="${STATE_DIR:-$HOME/.local/state/omarchy/omause}"
SHELL_CONFIG="${SHELL_CONFIG:-$HOME/.config/omarchy/shell.json}"

ensure_sqlite_dep() {
  if ! ldconfig -p 2>/dev/null | grep -q 'libsqlite3\.so' && ! command -v sqlite3 >/dev/null 2>&1; then
    sudo pacman -S --needed sqlite
  fi
}

install_plugin_files() {
  local binary_src="$1"
  mkdir -p "$PLUGIN_DIR/bin"
  find "$PLUGIN_DIR" -maxdepth 1 -mindepth 1 ! -name bin -exec rm -rf {} +
  cp -r "$REPO_ROOT/plugin/"* "$PLUGIN_DIR/"
  install -m 755 "$binary_src" "$PLUGIN_DIR/bin/omause"
  omarchy plugin validate "$PLUGIN_DIR"
}

reload_shell_plugin() {
  if ! grep -q "\"$PLUGIN_ID\"" "$SHELL_CONFIG" 2>/dev/null; then
    omarchy-shell shell rescanPlugins || true
    omarchy plugin enable "$PLUGIN_ID"
  fi
  omarchy-shell shell reloadPlugins || true
}
