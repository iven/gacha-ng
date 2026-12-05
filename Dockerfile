FROM rust:1.97.0-bookworm AS build
ENV RUSTUP_TOOLCHAIN=1.97.0
WORKDIR /app
COPY . .
RUN cargo build --release --locked -p gacha-server

FROM gcr.io/distroless/cc-debian12:nonroot@sha256:9dac0a79194e45a7da0158a9c6da57b217585af0786db3845d1f0ec1a0dd182f
COPY --from=build /app/target/release/gacha-server /usr/local/bin/server
ENTRYPOINT ["/usr/local/bin/server"]
