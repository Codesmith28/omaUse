.PHONY: help dev prod test validate uninstall clean

help:
	@echo "omaUse targets:"
	@echo "  make dev        Build from source and install plugin"
	@echo "  make prod       Install prebuilt release"
	@echo "  make test       Run Rust unit tests and validate plugin"
	@echo "  make validate   Validate plugin manifest and QML"
	@echo "  make uninstall  Uninstall plugin (PURGE=1 to also remove usage.db)"
	@echo "  make clean      Remove build artifacts"

dev:
	@./scripts/dev.sh

prod:
	@./scripts/prod.sh

test:
	@./scripts/test.sh

validate:
	@./scripts/validate.sh

uninstall:
	@PURGE="$(PURGE)" ./scripts/uninstall.sh

clean:
	@./scripts/clean.sh
