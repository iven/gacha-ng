# Gacha NG

Gacha rebuilt as a client-server app: a Rust API server, with Flutter desktop
and Android clients to come. The macOS app is `gacha`, the Tauri app is
`gacha-tarui`.

## Requirements

- Rust stable, 1.97 or newer (`rust-toolchain.toml`, `rust-version`)
- `prek` for the pre-commit hook

## Commands

```
make check                              # rustfmt --check, clippy, tests
cargo run -p gacha-server               # start the API server
cargo run -p gacha-server --bin migrate # apply migrations
make image                              # build the Docker image locally
```

The server listens on `127.0.0.1:8080` unless `PORT` is set, in which case it
listens on `0.0.0.0:$PORT`; it serves `GET /healthz`, `GET /readyz` and
`GET /openapi.json`.

## Environment

`dotenvy` loads `.env` for local runs; deployments use real environment
variables.

- `DATABASE_URL` (required): application connection, Supabase transaction
  pooler (port 6543).
- `MIGRATE_DATABASE_URL`: migration connection, Supabase session pooler (port
  5432). Only needed when running the `migrate` binary.

Tests and `make check` do not need a database; the server itself requires
`DATABASE_URL` to start.
