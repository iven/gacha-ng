.PHONY: check check-server check-client check-quaky prime-hooks-cache run-client build-client-windows-debug build-client-windows-kernel check-db fmt lint test image

check: check-server check-client

check-server: fmt lint test

check-client:
	$(MAKE) prime-hooks-cache
	$(MAKE) check-quaky
	cd apps/client && dart format -o none --set-exit-if-changed .
	cd apps/client && flutter analyze
	cd apps/client && flutter test --dart-define-from-file=config/dev.json
	dart apps/client/tool/hooks_cache.dart save

prime-hooks-cache:
	dart apps/client/tool/hooks_cache.dart prime

run-client: prime-hooks-cache
	@trap 'status=$$?; cd "$(CURDIR)" && dart apps/client/tool/hooks_cache.dart save; exit $$status' INT TERM HUP; \
	cd apps/client && GDK_BACKEND=x11 flutter run -d linux --dart-define-from-file=config/dev.json; \
	status=$$?; \
	cd "$(CURDIR)" && dart apps/client/tool/hooks_cache.dart save; \
	exit $$status

check-quaky:
	flutter pub get --enforce-lockfile
	cd packages/quaky && dart format -o none --set-exit-if-changed .
	cd packages/quaky && flutter analyze
	cd packages/quaky && flutter test

# These targets are not checks and not part of `make check`.
# build-client-windows-debug builds the Windows debug shell; the Windows build
# workflow runs it on manual workflow_dispatch.
# build-client-windows-kernel builds the Dart kernel for the debug shell on
# Linux.
build-client-windows-debug:
	$(MAKE) prime-hooks-cache
	flutter pub get --enforce-lockfile
	cd apps/client && flutter build windows --debug --dart-define-from-file=config/prod.json

build-client-windows-kernel:
	$(MAKE) prime-hooks-cache
	flutter pub get --enforce-lockfile
	cd apps/client && dart run tool/windows/build_windows_kernel.dart

# The only entry point that enables the `db-tests` feature. Never pass
# --all-features to `make check`.
TEST_DATABASE_URL ?= postgres://postgres:postgres@127.0.0.1:5432/postgres
check-db:
	CARGO_BUILD_WARNINGS=deny cargo clippy --workspace --all-targets --features gacha-server/db-tests
	DATABASE_URL=$(TEST_DATABASE_URL) cargo test --workspace --features gacha-server/db-tests

fmt:
	cargo fmt --all -- --check

lint:
	CARGO_BUILD_WARNINGS=deny cargo clippy --workspace --all-targets

test:
	cargo test --workspace

image:
	docker build -t gacha-server:local .
