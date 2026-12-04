.PHONY: check fmt lint test

check: fmt lint test

fmt:
	cargo fmt --all -- --check

lint:
	CARGO_BUILD_WARNINGS=deny cargo clippy --workspace --all-targets

test:
	cargo test --workspace
