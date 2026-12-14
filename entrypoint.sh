#!/bin/sh
# Start RustXNG on loopback behind a Caddy basic-auth proxy.
# Required env: BASIC_AUTH_USER, BASIC_AUTH_PASSWORD, MCP_AUTH_TOKEN
# Optional env: PORT (default 10000), RUSTXNG_PROFILE (default standard),
#               PUBLIC_HOST (defaults to RENDER_EXTERNAL_HOSTNAME if set)
set -eu

: "${BASIC_AUTH_USER:?set BASIC_AUTH_USER}"
: "${BASIC_AUTH_PASSWORD:?set BASIC_AUTH_PASSWORD}"
: "${MCP_AUTH_TOKEN:?set MCP_AUTH_TOKEN}"
PORT="${PORT:-10000}"
PROFILE="${RUSTXNG_PROFILE:-standard}"
PUBLIC_HOST="${PUBLIC_HOST:-${RENDER_EXTERNAL_HOSTNAME:-}}"

APP_DIR="${APP_DIR:-/app}"
RUSTXNG_BIN="${RUSTXNG_BIN:-/usr/local/bin/rustxng}"
CADDY_BIN="${CADDY_BIN:-/usr/local/bin/caddy}"
mkdir -p "$APP_DIR"

# RustXNG settings override: MCP over HTTP with its own token (second layer).
{
  echo '[mcp]'
  echo 'http = true'
  printf 'auth_token = "%s"\n' "$MCP_AUTH_TOKEN"
  if [ -n "$PUBLIC_HOST" ]; then
    printf 'allowed_hosts = ["%s"]\n' "$PUBLIC_HOST"
  fi
} > "$APP_DIR/settings.toml"

# Caddyfile: basic auth on every path except /healthz (Render health check)
# and /mcp (Bearer token enforced by RustXNG itself; one Authorization
# header cannot carry both basic auth and the MCP bearer token).
HASH="$("$CADDY_BIN" hash-password --plaintext "$BASIC_AUTH_PASSWORD")"
cat > "$APP_DIR/Caddyfile" <<EOF
{
	admin off
	auto_https off
}
:$PORT {
	@health path /healthz
	handle @health {
		reverse_proxy 127.0.0.1:29483
	}
	@mcp path /mcp
	handle @mcp {
		reverse_proxy 127.0.0.1:29483
	}
	handle {
		basic_auth {
			$BASIC_AUTH_USER $HASH
		}
		reverse_proxy 127.0.0.1:29483
	}
}
EOF

"$RUSTXNG_BIN" --profile "$PROFILE" --config "$APP_DIR/settings.toml" \
  --bind 127.0.0.1 --port 29483 &
RUSTXNG_PID=$!

# Wait for RustXNG to answer before opening the public port.
i=0
until curl -fsS --max-time 2 http://127.0.0.1:29483/healthz >/dev/null 2>&1; do
  i=$((i + 1))
  if [ "$i" -gt 30 ] || ! kill -0 "$RUSTXNG_PID" 2>/dev/null; then
    echo "rustxng failed to start" >&2
    exit 1
  fi
  sleep 1
done

"$CADDY_BIN" run --config "$APP_DIR/Caddyfile" --adapter caddyfile &
CADDY_PID=$!

trap 'kill "$RUSTXNG_PID" "$CADDY_PID" 2>/dev/null || true' INT TERM
# Exit when either process dies so the platform restarts the container.
while kill -0 "$RUSTXNG_PID" 2>/dev/null && kill -0 "$CADDY_PID" 2>/dev/null; do
  sleep 2
done
echo "a child process exited; shutting down" >&2
kill "$RUSTXNG_PID" "$CADDY_PID" 2>/dev/null || true
exit 1
