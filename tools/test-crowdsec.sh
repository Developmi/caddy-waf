#!/usr/bin/env bash
# caddy-waf CrowdSec bouncer tests
# Runs the crowdsec block documented in Caddyfile.example against a real CrowdSec
# Local API, with the test client standing in for a trusted proxy.
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAG="caddy-waf:local"
NAME="caddy-waf-crowdsec-test"
LAPI="$NAME-lapi"
LAPI_IMAGE="crowdsecurity/crowdsec:v1.8.3@sha256:37c8e8120838a18e1e27e1cd175764018143121972f3934ae801129fcc3c3c42"
WHOAMI="$(sed -n 's/^EXAMPLE_APP_IMAGE=//p' "$ROOT/.env.example")"
BASE="http://127.0.0.1:9095"
KEY="test-only-$RANDOM$RANDOM$RANDOM"
TMP="$(mktemp -d)"
FAILED=0

cleanup() {
    docker rm -f "$NAME" "$LAPI" "$NAME-whoami" >/dev/null 2>&1 || true
    docker network rm "$NAME" >/dev/null 2>&1 || true
}
trap 'cleanup; rm -rf "$TMP"' EXIT

expect() { # description, expected, actual
    if [[ "$2" != "$3" ]]; then
        echo "✗ FAIL: $1 (expected '$2', got '$3')"
        FAILED=1
    fi
}

code() { curl -s -o /dev/null --max-time 5 -w '%{http_code}' "$@" || true; }
as() { local ip="$1"; shift; code -H "CF-Connecting-IP: $ip" "$@"; }
cscli() { docker exec "$LAPI" cscli "$@" >/dev/null 2>&1; }

wait_for() { # description, command...
    local what="$1"
    shift
    for _ in $(seq 1 90); do
        "$@" && return 0
        sleep 1
    done
    echo "✗ FAIL: timed out waiting for $what"
    docker logs "$NAME" 2>&1 | tail -20
    FAILED=1
}
answers() { [[ "$(code "$BASE/")" != 000 ]]; }
status_is() { [[ "$(as "$1" "$BASE/")" == "$2" ]]; }

start() { # Caddyfile
    docker rm -f "$NAME" >/dev/null 2>&1 || true
    chmod 644 "$1"
    docker run -d --name "$NAME" --network "$NAME" -p 127.0.0.1:9095:80 \
        -e ACME_EMAIL=test@example.com -e CROWDSEC_LAPI_URL="http://lapi:8080" \
        -e CROWDSEC_API_KEY="$KEY" -v "$1:/etc/caddy/Caddyfile:ro" "$TAG" >/dev/null
    wait_for "Caddy" answers
}

start_lapi() {
    docker run -d --name "$LAPI" --network "$NAME" --network-alias lapi \
        -e BOUNCER_KEY_caddy="$KEY" -e DISABLE_ONLINE_API=true -e NO_HUB=true \
        -e CROWDSEC_BYPASS_DB_VOLUME_CHECK=true "$LAPI_IMAGE" >/dev/null
    wait_for "CrowdSec" cscli lapi status
}

WS=(-H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13'
    -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==')

docker image inspect "$TAG" >/dev/null 2>&1 || docker build -t "$TAG" "$ROOT"
cleanup
docker network create "$NAME" >/dev/null
docker run -d --name "$NAME-whoami" --network "$NAME" --network-alias whoami "$WHOAMI" >/dev/null

# The template snippets with both documented opt-in blocks enabled.
{
    sed -e '/^# Example 1:/,$d' \
        -e '/# >>> trusted proxy/,/# <<< trusted proxy/ { />>>\|<<</!s/# //; }' \
        -e '/# >>> crowdsec/,/# <<< crowdsec/ { />>>\|<<</!s/# //; }' \
        -e 's/SecRuleEngine DetectionOnly/SecRuleEngine On/' \
        "$ROOT/Caddyfile.example" |
        sed -e 's/trusted_proxies static .*/trusted_proxies static private_ranges/' \
            -e 's/^\(\s*\)api_url .*/&\n\1ticker_interval 2s/'
    cat <<'SITE'
:80 {
    crowdsec
    import waf
    import security_headers
    import sensitive_paths

    handle /ws* {
        rewrite * /echo
        reverse_proxy whoami:80
    }
    handle {
        respond "ok" 200
    }
}
SITE
} >"$TMP/Caddyfile"

echo "=== CrowdSec down at start: fail open, then enforce ==="
start "$TMP/Caddyfile"
expect "traffic while CrowdSec is down at start" "200" "$(as 203.0.113.7 "$BASE/")"
start_lapi
cscli decisions add --ip 203.0.113.7 --duration 1h
wait_for "the first pull" status_is 203.0.113.7 403

echo "=== Decisions on the real visitor address ==="
expect "other visitor" "200" "$(as 203.0.113.8 "$BASE/")"
expect "banned visitor under a handle block" "403" "$(as 203.0.113.7 "$BASE/anything")"
expect "banned visitor upgrading to websocket" "403" "$(as 203.0.113.7 "${WS[@]}" "$BASE/ws")"
expect "other visitor upgrading to websocket" "101" "$(as 203.0.113.8 --max-time 2 "${WS[@]}" "$BASE/ws")"
expect "banned address via X-Forwarded-For" "403" "$(code -H 'X-Forwarded-For: 203.0.113.7' "$BASE/")"
expect "ban not evaded by prepending an address" "403" \
    "$(code -H 'X-Forwarded-For: 203.0.113.8, 203.0.113.7' "$BASE/")"
expect "address not framed by prepending it" "200" \
    "$(code -H 'X-Forwarded-For: 203.0.113.7, 203.0.113.8' "$BASE/")"
# Upstream behaviour, documented in the README: the IPv4-mapped form does not match.
# Only a trusted proxy can send it (Cloudflare and direct clients never do).
expect "IPv4-mapped form of a banned address" "200" "$(as ::ffff:203.0.113.7 "$BASE/")"
# Addresses a proxy should never send must not turn into a way past the ban list.
expect "banned address with a port" "403" "$(as 203.0.113.7:443 "$BASE/")"
# The ban comes before the WAF: an attack from a banned address is never inspected.
expect "banned attacker" "403" "$(as 203.0.113.7 "$BASE/?id=1%27%20OR%20%271%27=%271")"
sleep 1
sqli_rule() { docker logs "$NAME" 2>&1 | grep -c '942100' || true; }
expect "WAF does not inspect banned requests" "0" "$(sqli_rule)"
expect "the same attack from another address reaches the WAF" "403" "$(as 203.0.113.8 "$BASE/?id=1%27%20OR%20%271%27=%271")"
sleep 1
expect "and the WAF records it" "yes" "$([[ "$(sqli_rule)" -gt 0 ]] && echo yes || echo no)"
headers="$(curl -s -D - -o /dev/null --max-time 5 -H 'CF-Connecting-IP: 203.0.113.7' "$BASE/" | tr -d '\r')"
expect "security headers on the blocked response" "1" "$(grep -ci '^X-Frame-Options: DENY' <<<"$headers" || true)"
expect "no banner on the blocked response" "0" "$(grep -ciE '^(Server|Via):' <<<"$headers" || true)"

echo "=== IPv6 and ranges ==="
cscli decisions add --ip 2001:db8::7 --duration 1h
cscli decisions add --range 198.51.100.0/24 --duration 1h
cscli decisions add --range 2001:db8:bad::/48 --duration 1h
wait_for "the IPv6 decision" status_is 2001:db8::7 403
expect "IPv6 written in long form" "403" "$(as 2001:0db8:0000::0007 "$BASE/")"
expect "IPv6 neighbour" "200" "$(as 2001:db8::8 "$BASE/")"
wait_for "the IPv6 range" status_is 2001:db8:bad::1 403
expect "IPv4 range" "403" "$(as 198.51.100.20 "$BASE/")"

echo "=== Removal and expiry ==="
cscli decisions delete --ip 203.0.113.7
wait_for "the removed decision" status_is 203.0.113.7 200
cscli decisions add --ip 203.0.113.9 --duration 10s
wait_for "the short decision" status_is 203.0.113.9 403
wait_for "the expiry" status_is 203.0.113.9 200

echo "=== CrowdSec down while running ==="
cscli decisions add --ip 203.0.113.10 --duration 20s
wait_for "the decision" status_is 203.0.113.10 403
docker stop -t 2 "$LAPI" >/dev/null
sleep 25
expect "other visitor with CrowdSec down" "200" "$(as 203.0.113.8 "$BASE/")"
expect "known range still blocked with CrowdSec down" "403" "$(as 198.51.100.20 "$BASE/")"
# Upstream behaviour, documented in the README: nothing expires without the LAPI.
expect "expired decision stays while CrowdSec is down" "403" "$(as 203.0.113.10 "$BASE/")"
# The documented way out of a stale ban: restart Caddy, which starts with an empty list.
docker restart -t 2 "$NAME" >/dev/null
wait_for "Caddy" answers
expect "stale ban lifted by restarting Caddy" "200" "$(as 203.0.113.10 "$BASE/")"
expect "every other ban is lifted too" "200" "$(as 198.51.100.20 "$BASE/")"
docker start "$LAPI" >/dev/null
wait_for "the range after CrowdSec returns" status_is 198.51.100.20 403
wait_for "the expired decision to stay gone" status_is 203.0.113.10 200

echo "=== API key from a file ==="
printf '%s' "$KEY" >"$TMP/key"
chmod 644 "$TMP/key"
sed "s|api_key .*|api_key {file./etc/caddy/crowdsec.key}|" "$TMP/Caddyfile" >"$TMP/file"
chmod 644 "$TMP/file"
docker rm -f "$NAME" >/dev/null
docker run -d --name "$NAME" --network "$NAME" -p 127.0.0.1:9095:80 -e ACME_EMAIL=test@example.com \
    -e CROWDSEC_LAPI_URL="http://lapi:8080" -v "$TMP/file:/etc/caddy/Caddyfile:ro" \
    -v "$TMP/key:/etc/caddy/crowdsec.key:ro" "$TAG" >/dev/null
wait_for "Caddy" answers
wait_for "the range with a key file" status_is 198.51.100.20 403
expect "key absent from the logs" "0" "$(docker logs "$NAME" 2>&1 | grep -c "$KEY" || true)"

if [[ "$FAILED" -ne 0 ]]; then
    echo "✗ CrowdSec tests failed."
    exit 1
fi
echo "✓ CrowdSec bouncer tests passed."
