.PHONY: check check-server check-client check-quaky check-db fmt lint test image

check: check-server check-client

check-server: fmt lint test

check-client: check-quaky
	cd apps/client && flutter pub get --enforce-lockfile
	cd apps/client && dart format -o none --set-exit-if-changed .
	cd apps/client && flutter analyze
	cd apps/client && flutter test --dart-define-from-file=config/dev.json

check-quaky:
	cd packages/quaky && flutter pub get
	cd packages/quaky && dart format -o none --set-exit-if-changed .
	cd packages/quaky && flutter analyze
	cd packages/quaky && flutter test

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
