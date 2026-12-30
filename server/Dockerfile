# syntax=docker/dockerfile:1

FROM rust:1-slim-bookworm AS build
WORKDIR /server
COPY . .
# The tests fly real rounds again, so an image that would refuse them isn't built.
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/server/target \
    cargo test --release --locked \
    && cargo build --release --locked \
    && cp target/release/flappy-server /flappy-server

FROM debian:bookworm-slim
RUN useradd --system --uid 10001 --no-create-home flappy \
    && install -d -o flappy -g flappy -m 700 /data
COPY --from=build /flappy-server /usr/local/bin/flappy-server
USER flappy
WORKDIR /data
ENV FLAPPY_DB=/data/flappy.db FLAPPY_BIND=0.0.0.0:8787
VOLUME /data
EXPOSE 8787
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s CMD ["flappy-server", "health"]
CMD ["flappy-server", "serve"]
