.PHONY: dev prod test validate uninstall clean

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
