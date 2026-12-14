#!/bin/sh
# Verification gates for the RustXNG + Caddy deployment.
# Usage: BASE=https://your-service.onrender.com BASIC_AUTH_USER=.. \
#        BASIC_AUTH_PASSWORD=.. MCP_AUTH_TOKEN=.. ./verify.sh
set -u
BASE="${BASE:?set BASE}"
FAIL=0
check() { # name expected_code actual_code
  if [ "$2" = "$3" ]; then echo "ok   $1 -> $3"; else echo "FAIL $1 -> $3 (want $2)"; FAIL=1; fi
}
code() { curl -s -o /dev/null -w '%{http_code}' --max-time 30 "$@"; }

# Unauthenticated: everything except /healthz must be rejected.
for p in / /search?q=test\&format=json /scrape?url=https://example.com /crawl?url=https://example.com /stats /metrics /config; do
  check "unauth $p" 401 "$(code "$BASE$p")"
done
check "unauth /healthz" 200 "$(code "$BASE/healthz")"

AUTH="-u $BASIC_AUTH_USER:$BASIC_AUTH_PASSWORD"
check "auth /readyz" 200 "$(code $AUTH "$BASE/readyz")"

# Real search must return non-empty JSON results.
BODY="$(curl -s --max-time 60 $AUTH "$BASE/search?q=rust+programming&format=json&max_results=5")"
N="$(printf '%s' "$BODY" | python3 -c 'import json,sys; print(len(json.load(sys.stdin).get("results",[])))' 2>/dev/null || echo 0)"
if [ "$N" -gt 0 ] 2>/dev/null; then echo "ok   auth search results=$N"; else echo "FAIL auth search results=$N"; FAIL=1; fi

# MCP: no token rejected, with token initialize succeeds.
MCP_BODY='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"verify","version":"1"}}}'
MCP_HDR='-H Content-Type:application/json -H Accept:application/json,text/event-stream'
check "mcp no token" 401 "$(code $MCP_HDR -X POST -d "$MCP_BODY" "$BASE/mcp")"
MCP_CODE="$(code $MCP_HDR -H "Authorization: Bearer $MCP_AUTH_TOKEN" -X POST -d "$MCP_BODY" "$BASE/mcp")"
if [ "$MCP_CODE" = 200 ]; then echo "ok   mcp with token -> 200"; else echo "FAIL mcp with token -> $MCP_CODE"; FAIL=1; fi

[ "$FAIL" = 0 ] && echo "ALL GATES PASS" || echo "SOME GATES FAILED"
exit "$FAIL"
