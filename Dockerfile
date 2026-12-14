# RustXNG + Caddy basic-auth proxy, single container for Render.
# RustXNG binds loopback only; Caddy is the sole public entry on $PORT.
#
# Why not the official image: ghcr.io/sahenjp/rustxng stops at 0.31.2
# (checked 2026-12-14; latest == 0.31.2) while binary releases are at
# 0.40.1. We install the pinned release binary and verify its checksum.
FROM debian:bookworm-slim

ARG RUSTXNG_VERSION=0.40.1
ARG RUSTXNG_SHA256=b9e2b579ca768758e711dc31e12861910f697ae03bf916823aba257f62dc91b4

RUN apt-get update \
 && apt-get install --no-install-recommends -y ca-certificates curl poppler-utils \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10001 --create-home app

# Caddy from the official image (pinned tag).
COPY --from=caddy:2.11.9 /usr/bin/caddy /usr/local/bin/caddy

# RustXNG static musl binary, checksum-verified at build time.
RUN curl -fsSL -o /usr/local/bin/rustxng \
      "https://github.com/sahenjp/rustxng/releases/download/v${RUSTXNG_VERSION}/rustxng-v${RUSTXNG_VERSION}-x86_64-unknown-linux-musl" \
 && echo "${RUSTXNG_SHA256}  /usr/local/bin/rustxng" | sha256sum -c - \
 && chmod 755 /usr/local/bin/rustxng \
 && /usr/local/bin/rustxng --version

WORKDIR /app
COPY entrypoint.sh /app/entrypoint.sh
RUN chmod 755 /app/entrypoint.sh && chown -R app:app /app

USER app
# Render injects PORT; 10000 is its default for web services.
ENV PORT=10000
EXPOSE 10000
ENTRYPOINT ["/app/entrypoint.sh"]
