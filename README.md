# Gacha NG

Gacha rebuilt as a client-server app: a Rust API server and a Flutter client
for desktop and Android. The macOS app is `gacha`, the Tauri app is `gacha-tarui`.

## Requirements

- Rust stable, 1.97 or newer (`rust-toolchain.toml`, `rust-version`)
- Flutter stable, for the client (`apps/client`)
- On Linux, the Flutter desktop client needs GTK 3, X11 and Xi development
  packages (`libgtk-3-dev`, `libx11-dev`, `libxi-dev`)
- On Linux, `libsecret` (development package to build, e.g. `libsecret-1-dev`;
  runtime package to run, e.g. `libsecret-1-0`) and a running Secret Service
  keyring (GNOME Keyring or KWallet) are required for the client's secure storage
- `prek` for the pre-commit hook
- Optional: kache 2.5.1+ for local Rust build caching across worktrees
  (install with matching kache-engine and set up per
  https://github.com/kunobi-ninja/kache#install); builds work without it

## Commands

```
make check                                   # rustfmt, clippy, tests, dart format, flutter analyze, flutter test
cd apps/client && GDK_BACKEND=x11 flutter run -d linux --dart-define-from-file=config/dev.json    # run the desktop client
cd apps/client && flutter build linux --release --dart-define-from-file=config/prod.json # release build
cargo run -p gacha-server --bin gacha-server # start the API server
cargo run -p gacha-server --bin migrate      # apply migrations
make image                                   # build the Docker image locally
```

The server listens on `127.0.0.1:8080` unless `PORT` is set, in which case it
listens on `0.0.0.0:$PORT`; it serves `GET /healthz`, `GET /readyz`,
`GET /openapi.json` and the authenticated `GET /me`.

## Environment

`dotenvy` loads `.env` for local runs; deployments use real environment
variables.

- `DATABASE_URL` (required): application connection, Supabase transaction
  pooler (port 6543).
- `MIGRATE_DATABASE_URL`: migration connection, Supabase session pooler (port
  5432). Only needed when running the `migrate` binary.
- `SUPABASE_URL` (required): project URL, for example
  `https://project.supabase.co`. Access tokens are verified against the
  project's JWKS at `{SUPABASE_URL}/auth/v1/.well-known/jwks.json`, which is
  fetched on demand and cached; tokens must be issued by this project.

Rust checks in `make check` need neither a database nor network access. Client
checks need Flutter stable and fetch pub dependencies on the first run (`flutter
pub get`); they work offline once the pub and SDK caches are populated. The
server itself requires `DATABASE_URL` and `SUPABASE_URL` to start.

## Authenticated requests

`GET /me` requires a Supabase Auth access token and returns the user it belongs
to:

```
curl -H "Authorization: Bearer $ACCESS_TOKEN" http://127.0.0.1:8080/me
{"user_id":"6f9c1c1e-..."}
```

Requests without Bearer credentials get `401` with `WWW-Authenticate: Bearer`;
an invalid token gets `401` with `WWW-Authenticate: Bearer
error="invalid_token"`. While the signing keys cannot be fetched, authenticated
routes answer `503`.
