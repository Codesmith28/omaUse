PLUGIN_ID := codesmith28.omause
PLUGIN_DIR := $(HOME)/.config/omarchy/plugins/$(PLUGIN_ID)
REPO := codesmith28/omaUse
STATE_DIR := $(HOME)/.local/state/omarchy/omause

.PHONY: dev prod test validate uninstall clean

dev:
	cargo build --manifest-path core/Cargo.toml --release
	mkdir -p "$(PLUGIN_DIR)/bin"
	find "$(PLUGIN_DIR)" -maxdepth 1 -mindepth 1 ! -name bin -exec rm -rf {} +
	cp -r plugin/* "$(PLUGIN_DIR)/"
	install -m 755 core/target/release/omause "$(PLUGIN_DIR)/bin/omause"
	omarchy plugin validate "$(PLUGIN_DIR)"
	@if ! grep -q '"$(PLUGIN_ID)"' "$(HOME)/.config/omarchy/shell.json" 2>/dev/null; then \
		omarchy-shell shell rescanPlugins || true; \
		omarchy plugin enable $(PLUGIN_ID); \
	fi
	omarchy-shell shell reloadPlugins || true

prod:
	@ldconfig -p 2>/dev/null | grep -q 'libsqlite3\.so' || command -v sqlite3 >/dev/null 2>&1 || sudo pacman -S --needed sqlite
	@ARCH=$$(uname -m); \
	case "$$ARCH" in \
		x86_64|aarch64) ;; \
		*) echo "Unsupported architecture: $$ARCH" >&2; exit 1 ;; \
	esac; \
	TMPDIR=$$(mktemp -d); \
	trap 'rm -rf "$$TMPDIR"' EXIT; \
	curl -fsSL "https://github.com/$(REPO)/releases/latest/download/omause-linux-$$ARCH" -o "$$TMPDIR/omause-linux-$$ARCH"; \
	curl -fsSL "https://github.com/$(REPO)/releases/latest/download/SHA256SUMS" -o "$$TMPDIR/SHA256SUMS"; \
	(cd "$$TMPDIR" && grep -E "^[0-9a-f]{64}  omause-linux-$$ARCH$$" SHA256SUMS > SHA256.one && [ "$$(wc -l < SHA256.one)" -eq 1 ] && sha256sum -c SHA256.one); \
	mkdir -p "$(PLUGIN_DIR)/bin"; \
	find "$(PLUGIN_DIR)" -maxdepth 1 -mindepth 1 ! -name bin -exec rm -rf {} +; \
	cp -r plugin/* "$(PLUGIN_DIR)/"; \
	install -m 755 "$$TMPDIR/omause-linux-$$ARCH" "$(PLUGIN_DIR)/bin/omause"; \
	omarchy plugin validate "$(PLUGIN_DIR)"; \
	if ! grep -q '"$(PLUGIN_ID)"' "$(HOME)/.config/omarchy/shell.json" 2>/dev/null; then \
		omarchy-shell shell rescanPlugins || true; \
		omarchy plugin enable $(PLUGIN_ID); \
	fi; \
	omarchy-shell shell reloadPlugins || true

test:
	cargo test --manifest-path core/Cargo.toml
	omarchy plugin validate plugin

validate:
	omarchy plugin validate plugin

uninstall:
	omarchy plugin disable $(PLUGIN_ID) || true
	rm -rf "$(PLUGIN_DIR)"
	@if [ "$(PURGE)" = "1" ]; then rm -rf "$(STATE_DIR)"; fi

clean:
	cargo clean --manifest-path core/Cargo.toml
