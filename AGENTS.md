# Gacha NG

Client-server rewrite of Gacha: this repository holds the API server and the
Flutter client for desktop and Android. The macOS app lives in `gacha`, the Tauri
app in `gacha-tarui`.

All in-repo content is in English, except i18n translation resources.

Markdown documentation files must be minimal: no rationale, examples, or
multi-section structure unless explicitly requested.

## Where code goes

- `apps/` groups deliverables: `server` and `client` now, `cli` later.
- `packages/` holds Flutter packages shared within the repo (`quaky` now);
  `apps/` may depend on `packages/`, while `packages/` must not depend on
  `apps/` or business code.
- `apps/client/` is one Flutter project: Dart code lives in the shared `lib/`,
  and `linux/`, `windows/` and `android/` hold only platform shells. Prefer
  plugins for platform-specific logic. `apps/client/tool/` holds client build
  and development tool scripts.
- `apps/client/lib/` follows the Flutter architecture skill: `config/` holds
  app-wide configuration, `logging/` holds app-wide logging setup and facade,
  `data/services/` wraps external APIs and platform storage, `routing/` holds
  the router, and `ui/features/<feature>/` groups `views/` and `view_models/`.
  Tests under `apps/client/test/` mirror `lib/`. `ui` may depend on `data`;
  every layer may depend on `logging`, while `logging` does not depend on
  `data`, `ui` or `routing`; `data/services` does not depend on `ui` or
  `routing`; navigation between features goes through `routing`. Create layer
  directories only when they hold code.
- Inside a crate's `src/`, the top level holds cross-cutting infrastructure
  (`auth/`, `config/`, `db.rs`, `error.rs`, `http/`). Business code is grouped
  by bounded context into its own module; a capability shared by two contexts
  gets its own top-level module instead of nesting inside one consumer.
  `http/` may depend on `auth/`; `auth/` depends on neither `http/` nor
  `config/`.
- `apps/server/src/http/`: one file per endpoint or endpoint group, named after
  it, registered in `lib.rs`. Endpoints that only return framework-generated
  metadata, such as `/openapi.json`, are assembled inline in `lib.rs` instead of
  getting a handler file. Shared axum glue that is not an endpoint, such as the
  authenticated-user and JSON-body extractors in `http/extract.rs`, lives beside
  the endpoint files.
- Business SQL lives in the bounded context's `repository` module (a single
  file, or a directory once it grows); `db.rs` only builds pools and
  transactions. A repository module holds SQL primitives only: orchestration
  between them stays in the bounded context's own module.
- `apps/server/src/config/`: everything read from the environment.
- `apps/server/tests/`: one file per endpoint group, named after it;
  cross-cutting suites such as OpenAPI and rate limiting get their own file.
  Shared request helpers go in `tests/common/mod.rs` (a subdirectory, so cargo
  does not treat it as a test target) and are pulled in with `mod common;`.
  Test data files go in `tests/fixtures/`.
- Unit tests live in `#[cfg(test)]` in the file under test; anything needing a
  real router goes in `apps/server/tests/`.

## Working rules

- Commit messages use Conventional Commits.
- Logging uses the `tracing` macros; never `println!`.
- Run `make check` before reporting a change. It runs `check-server` (Rust
  format check, lints and tests) and `check-client` (Dart format, analyzer and
  tests for `apps/client`, plus `check-quaky` for `packages/quaky`); it does not
  build artifacts.
- `make check-client` and `make run-client` read and write the local hooks cache
  under `.git/gacha-hooks-cache/`, saved after `flutter test` succeeds or when
  `flutter run` exits. The cache is safe to delete and is rebuilt on the next
  build; run `make prime-hooks-cache` before bare `flutter` commands to reuse it.
- The server binds `0.0.0.0:$PORT` when `PORT` is set, and `127.0.0.1:8080`
  otherwise. Production must set `PORT`: Vercel's container runtime defaults to
  port 80, which the distroless non-root user cannot bind. Deployment uses the
  root `Dockerfile` only.
- Database connections use `db::connect_options`: TLS `VerifyFull` with the
  Supabase root CA added to the rustls trust store, and no statement cache. The server uses the
  transaction pooler (port 6543); `migrate` uses the session pooler (port 5432)
  because `sqlx::migrate` takes an advisory lock. Migrations never run at
  startup, and the `migrate` binary is not part of the image. `migrate` must
  connect as the table owner or a role with `BYPASSRLS`.
- `apps/server/certs/prod-ca-2021.crt` is embedded at compile time; see
  `apps/server/certs/README.md` for its source, fingerprint and expiry.
- Checks are defined only in make targets: `check-server` (Rust, without a
  database), `check-client` (Flutter; runs `check-quaky` for packages) and
  `check-db` (database, below). `make
  check` wraps the first two for local use and prek; CI runs all three as
  separate parallel jobs. Never restate those commands in a workflow.
  The `build-client-windows-debug` and `build-client-windows-kernel` targets
  build artifacts; none is a check or part of `make check`. The Windows build
  workflow runs on manual `workflow_dispatch` and calls
  `build-client-windows-debug`; `build-client-windows-kernel` builds the Dart
  kernel on Linux. For a Dart-only change, verify on Windows by replacing
  `kernel_blob.bin` in an installed debug shell with the built kernel, using
  the same Flutter version for both (pass `flutter_version` when dispatching
  the workflow). Dispatch the workflow and install a new debug shell only when
  runner, native, plugin, or asset code changes.
- Dart uses pub workspaces; the root `pubspec.lock` is committed, and
  `check-quaky` verifies it with `flutter pub get --enforce-lockfile` at the
  repository root (`check-client` runs `check-quaky` first). Commit
  Flutter-generated platform shells and `.metadata`; do not edit files that
  Flutter regenerates, such as `generated_plugin_registrant.*` and
  `windows/flutter/ephemeral/`. App-specific changes to runner code under
  `windows/runner/` or `linux/runner/` are allowed; explain the reason in a
  comment. Do not pin a Flutter SDK version in the repository or use FVM.
- Client configuration is compile-time and public only: `config/dev.json` and
  `config/prod.json` are passed with `--dart-define-from-file` and read through
  `AppConfig`. Builds pass the matching config file; tests run through
  `make check-client`, which supplies `config/dev.json`. Never put `sb_secret_`
  values in client config.
- Client dependencies and view models are shared through `provider`; do not use
  global singletons.
- Client logging goes through `AppLogger` in `lib/logging/`; business code must
  not call `print` or `debugPrint` directly (only the logging output
  implementation may use `debugPrint` outside debug mode). Logging is configured
  once in `main()` and is not injected through `provider`; never log credentials,
  query strings, headers, request or response bodies, or other sensitive data.
- Client HTTP requests go through `lib/data/services/network/`'s `ApiClient`;
  do not create `http.Client` instances in business code. Errors surface as
  `ApiException`.
- Client local storage goes through `LocalStorage` in
  `lib/data/services/storage/`; do not use storage plugins directly. Session
  credentials and other secrets belong only in `secure`; `preferences` is not
  encrypted. Never log stored values.
- Write endpoints consume the rate limit through `RateLimited<Write>` in
  `http/extract.rs`, and `POST /cards/{id}/seen` through `RateLimited<Seen>`;
  reads and `GET /me` are not limited. A request counts against the bucket it
  belongs to: `write` is 30 per minute, `seen` 240. Both buckets share one
  `rate_limits` row per user (still keyed by `user_id`): `write` uses
  `window_start`/`count`, `seen` uses `seen_window_start`/`seen_count`. The
  window is one fixed minute, and an over-limit request gets `429` with
  `Retry-After`.
- Database checks are defined only in `make check-db`, which runs clippy and
  tests with the `db-tests` feature against `TEST_DATABASE_URL` (local Postgres
  by default). That feature is
  declared in `apps/server/Cargo.toml` and enabled only by `make check-db`; never pass
  `--all-features` to `make check`.
- CI check jobs live in the single `.github/workflows/ci.yml`; add platforms or
  matrix entries there instead of creating new workflow files. Artifact-build
  workflows are separate and registered here: `.github/workflows/build-windows.yml`
  is dispatched manually and builds the Windows debug shell artifact
  (`gacha-windows-x64-debug`).
- CI dependency updates for third-party actions come from Dependabot
  (`.github/dependabot.yml`); do not bump pinned SHAs by hand.
- `Cargo.lock` is committed. Dependency versions live in the root
  `[workspace.dependencies]`; bump `utoipa` and `utoipa-axum` together. After
  changing dependencies, run `cargo test` to refresh `Cargo.lock` and commit it;
  verify with `cargo test --locked`.

## Security rules

- Client-facing errors carry a stable `code` and a human-readable `message`
  only, never internal details.
- Never log `Authorization`, `Cookie` or request bodies.
- `.env` is git-ignored. Secrets live in server environment variables and are
  never printed at startup.
- Supabase Auth: asymmetric signing keys only. Cache the JWKS for about 10
  minutes, and refetch when it expires or a token names an unknown `kid`, with a
  short cooldown so a broken client cannot force fetches. Fetch with a timeout
  and a size limit, fail closed, require `exp`/`iss`/`aud`/`sub`, and accept
  ES256/RS256 only.
- Every table in the `public` schema enables row level security, revokes its
  grants from `anon` and `authenticated`, and adds no policy for either role, in
  the migration that creates it; `0004` covers the tables that predate this
  rule.

## Rules for new features

- Every endpoint that accepts a request body enforces a size limit, a timeout
  and compression.
- `/readyz` uses the same 2 second timeout as the pool `acquire_timeout`.
- Alert on the `warn` logged when the JWKS fetch fails; whether `/readyz` also
  covers authentication is decided when observability lands.
- Every request to a real endpoint is traced with
  `tower_http::trace::TraceLayer`.
- Every database connection is set up explicitly: pool size and TLS
  verification.
- Every client uses one shared `http.Client` with timeouts.
- The server runs with graceful shutdown wherever it can sit behind a container
  or gateway.
