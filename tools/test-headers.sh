#!/usr/bin/env bash
# caddy-waf header, client address and guard tests
# Runs the shipped Caddyfile snippets against the real image: guards must survive
# handle blocks and websockets, security headers must be on every response, and
# client_ip must only come from headers sent by a trusted proxy.
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAG="caddy-waf:local"
NAME="caddy-waf-headers-test"
WHOAMI="$(sed -n 's/^EXAMPLE_APP_IMAGE=//p' "$ROOT/.env.example")"
BASE="http://127.0.0.1:9095"
TMP="$(mktemp -d)"
FAILED=0

cleanup() {
    docker rm -f "$NAME" "$NAME-whoami" >/dev/null 2>&1 || true
    docker network rm "$NAME" >/dev/null 2>&1 || true
    rm -rf "$TMP"
}
trap cleanup EXIT

expect() { # description, expected, actual
    if [[ "$2" != "$3" ]]; then
        echo "✗ FAIL: $1 (expected '$2', got '$3')"
        FAILED=1
    fi
}

start() { # Caddyfile
    docker rm -f "$NAME" >/dev/null 2>&1 || true
    chmod 644 "$1"
    docker run -d --name "$NAME" --network "$NAME" -p 127.0.0.1:9095:80 -e ACME_EMAIL=test@example.com \
        -v "$1:/etc/caddy/Caddyfile:ro" "$TAG" >/dev/null
    for _ in $(seq 1 60); do
        curl -s -o /dev/null --max-time 1 "$BASE/" && return 0
        sleep 1
    done
    docker logs "$NAME"
    exit 1
}

code() { curl -s -o /dev/null --max-time 5 -w '%{http_code}' "$@"; }
body() { curl -s --max-time 5 "$@"; }

# Status plus the header contract every response must meet.
secure() { # description, status, curl args...
    local what="$1" status="$2" headers h
    shift 2
    headers="$(curl -s -D - -o /dev/null --max-time 3 "$@" | tr -d '\r' || true)"
    expect "$what: status" "$status" "$(awk 'NR==1 {print $2}' <<<"$headers")"
    expect "$what: banners" "" "$(grep -iE '^(Server|Via|X-Powered-By|X-AspNet-Version):' <<<"$headers" | tr '\n' ' ' || true)"
    for h in "Strict-Transport-Security:" "X-Content-Type-Options: nosniff" "X-Frame-Options: DENY" \
        "Referrer-Policy: strict-origin-when-cross-origin" "Permissions-Policy:" \
        "X-Permitted-Cross-Domain-Policies: none" "Content-Security-Policy:"; do
        grep -qi "^$h" <<<"$headers" || expect "$what: $h" "present" "missing"
    done
}

WS=(-H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13'
    -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==')

docker image inspect "$TAG" >/dev/null 2>&1 || docker build -t "$TAG" "$ROOT"
cleanup
mkdir -p "$TMP"
docker network create "$NAME" >/dev/null
docker run -d --name "$NAME-whoami" --network "$NAME" --network-alias whoami "$WHOAMI" >/dev/null

echo "=== Kubernetes CI overlay: guards next to handle blocks ==="
# WAF off so that only the Caddy guard can answer.
sed 's/SecRuleEngine On/SecRuleEngine Off/' "$ROOT/deploy/kubernetes/overlays/ci/Caddyfile.ci" >"$TMP/ci"
start "$TMP/ci"
secure "ci guard" 403 "$BASE/.env"
secure "ci guard under handle" 403 "$BASE/whoami/backup.sql"

# Compose and the Kubernetes base run the template as it is: every example site
# must start with ACME_EMAIL empty and keep its guard, and the probes and the
# scraper must find /metrics on the ports the manifests declare.
echo "=== Unmodified Caddyfile.example ==="
sed '0,/^{/s//{\n    local_certs/' "$ROOT/Caddyfile.example" >"$TMP/asis"
chmod 644 "$TMP/asis"
docker rm -f "$NAME" >/dev/null 2>&1 || true
docker run -d --name "$NAME" --network "$NAME" -e ACME_EMAIL= \
    -e SITE_ADDRESS=app.test.local -e BACKEND_UPSTREAM=whoami:80 \
    -v "$TMP/asis:/etc/caddy/Caddyfile:ro" "$TAG" >/dev/null
sleep 5
expect "starts with ACME_EMAIL empty" "true" "$(docker inspect -f '{{.State.Running}}' "$NAME")"
K8S="$ROOT/deploy/kubernetes/base"
port="$(sed -n '/name: metrics$/{n;s/.*containerPort: //p}' "$K8S/deployment.yaml")"
expect "metrics port of the Kubernetes Service" "1" "$(grep -c "port: $port$" "$K8S/service-metrics.yaml" || true)"
expect "metrics port of the NetworkPolicy" "1" "$(grep -c "port: $port$" "$K8S/networkpolicy.yaml" || true)"
inside() { docker run --rm --network "$NAME" --entrypoint curl "$TAG" -s -o /dev/null --max-time 5 -w '%{http_code}' "$@" || true; }
expect "probe and scrape on the declared metrics port" "200" "$(inside "http://$NAME:$port/metrics")"
ip="$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$NAME")"
for site in app.test.local static.example.com api.example.com assets.example.com app.example.com ws.example.com; do
    expect "$site guard" "403" "$(inside -k --resolve "$site:443:$ip" "https://$site/.env")"
done

# The first example is driven by SITE_ADDRESS and BACKEND_UPSTREAM, like .env.example.
expect "SITE_ADDRESS and BACKEND_UPSTREAM reach the upstream" "yes" \
    "$(docker run --rm --network "$NAME" --entrypoint curl "$TAG" -sk --max-time 5 \
        --resolve "app.test.local:443:$ip" https://app.test.local/ | grep -q '^Hostname:' && echo yes || echo no)"

# The dashboard must count site traffic, not the scraper's.
expect "scrape traffic has its own server name" "yes" \
    "$(docker run --rm --network "$NAME" --entrypoint curl "$TAG" -s --max-time 5 "http://$NAME:$port/metrics" |
        grep -c '^caddy_http_.*server="metrics"' >/dev/null && echo yes || echo no)"
expect "dashboard panels tied to a generated server name" "0" \
    "$(grep -cF 'server=\"srv' "$ROOT/grafana/dashboards/caddy-waf.json" || true)"

# Authenticated Origin Pulls: the documented snippet must refuse a client that
# shows no certificate signed by the pull CA, and accept one that does.
echo "=== origin_pull_auth snippet ==="
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/ca.key" -out "$TMP/ca.pem" -days 2 -subj /CN=TestPullCA 2>/dev/null
openssl req -newkey rsa:2048 -nodes -keyout "$TMP/cl.key" -out "$TMP/cl.csr" -subj /CN=client 2>/dev/null
openssl x509 -req -in "$TMP/cl.csr" -CA "$TMP/ca.pem" -CAkey "$TMP/ca.key" -CAcreateserial -out "$TMP/cl.pem" -days 2 2>/dev/null
{
    cat "$TMP/asis"
    printf '\npull.test.local {\n    tls {\n        import origin_pull_auth\n    }\n    respond "pulled" 200\n}\n'
} >"$TMP/pull"
chmod 644 "$TMP/pull" "$TMP/ca.pem" "$TMP/cl.pem" "$TMP/cl.key"
docker rm -f "$NAME" >/dev/null 2>&1 || true
docker run -d --name "$NAME" --network "$NAME" -e ACME_EMAIL= \
    -v "$TMP/pull:/etc/caddy/Caddyfile:ro" -v "$TMP/ca.pem:/etc/caddy/cloudflare-origin-pull-ca.pem:ro" "$TAG" >/dev/null
sleep 5
ip="$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$NAME")"
pull() { docker run --rm --user 0 --network "$NAME" -v "$TMP:/t:ro" --entrypoint curl "$TAG" -sk --max-time 5 \
    --resolve "pull.test.local:443:$ip" "$@" https://pull.test.local/; }
expect "origin pull without a client certificate" "" "$(pull || true)"
expect "origin pull with a client certificate" "pulled" "$(pull --cert /t/cl.pem --key /t/cl.key || true)"

for template in Caddyfile.example deploy/systemd/Caddyfile.systemd; do
    echo "=== $template ==="
    {
        sed -e '/^# Example 1:/,$d' -e 's/SecRuleEngine DetectionOnly/SecRuleEngine On/' \
            -e 's/events 100$/events 20/' "$ROOT/$template"
        cat <<'SITE'
:8099 {
    header Server "upstream/1.0"
    header X-Powered-By "upstream"
    respond "upstream" 200
}

:80 {
    import waf
    import security_headers
    import rate_limiting
    import sensitive_paths
    log

    # A status-specific handle_errors replaces the snippet's: documented pattern.
    handle_errors 403 {
        import security_header_fields
        respond "custom" {err.status_code}
    }
    handle /ws* {
        rewrite * /echo
        reverse_proxy whoami:80
    }
    handle /upstream {
        reverse_proxy 127.0.0.1:8099
    }
    handle /down {
        reverse_proxy 127.0.0.1:1
    }
    handle {
        respond "ip={client_ip}" 200
    }
}
SITE
    } >"$TMP/direct"

    start "$TMP/direct"
    secure "200" 200 "$BASE/"
    secure "proxied upstream" 200 "$BASE/upstream"
    secure "sensitive path" 403 "$BASE/backup.sql"
    secure "sensitive path under a websocket handle" 403 "${WS[@]}" "$BASE/ws/backup.sql"
    secure "WAF block" 403 "$BASE/?id=1%27%20OR%20%271%27=%271"
    secure "upstream down" 502 "$BASE/down"
    secure "websocket upgrade" 101 "${WS[@]}" "$BASE/ws"
    peer="$(body "$BASE/")"
    expect "spoofed X-Forwarded-For" "$peer" "$(body -H 'X-Forwarded-For: 203.0.113.7' "$BASE/")"
    expect "spoofed CF-Connecting-IP" "$peer" "$(body -H 'CF-Connecting-IP: 2001:db8::1' "$BASE/")"
    for i in $(seq 1 30); do code -H "X-Forwarded-For: 203.0.113.$i" "$BASE/" >/dev/null; done
    secure "rate limit despite rotating spoofed headers" 429 -H 'X-Forwarded-For: 203.0.113.200' "$BASE/"

    # The backend shares this network: it must not reach the Admin API.
    admin="$(docker run --rm --network "$NAME" --entrypoint curl "$TAG" -s -o /dev/null --max-time 3 \
        -w '%{http_code}' "http://$NAME:2019/config/" || true)"
    expect "Admin API from the backend network" "000" "$admin"
    if [[ "$template" == Caddyfile.example ]]; then
        expect "metrics for the scraper" "yes" \
            "$(docker run --rm --network "$NAME" --entrypoint curl "$TAG" -s --max-time 3 \
                "http://$NAME:2020/metrics" | grep -c '^caddy_' >/dev/null && echo yes || echo no)"
    fi

    # WAF off so that only the Caddy guard can answer.
    sed -e 's/SecRuleEngine On/SecRuleEngine Off/' -e 's/events 20$/events 200/' "$TMP/direct" >"$TMP/guard"
    start "$TMP/guard"
    for path in /.env /app/.env /a/.git/config /app.conf /app.conf/ /dump.sql/ /site.bak%3f /app.conf%3b \
        /dump.sql%23 /app.conf%5c /a/.env.local /a/.aws/credentials /.gitignore \
        /app/.git /a/.env~ /a/.env_backup /a/.env-prod; do
        expect "guard $path" "403" "$(code "$BASE$path")"
    done
    # Viewing repository files (Gitea and similar) must keep working.
    for path in / /app.conf.js /bakery /config /repo/src/.gitignore /repo/src/.github/ci.yml; do
        expect "guard lets $path through" "200" "$(code "$BASE$path")"
    done

    # Same template with its documented trusted proxy block enabled; the test
    # client stands in for the proxy, so the private ranges are the trusted ones.
    sed -e '/# >>> trusted proxy/,/# <<< trusted proxy/ { />>>\|<<</!s/# //; }' \
        -e 's/trusted_proxies static .*/trusted_proxies static private_ranges/' \
        "$TMP/direct" >"$TMP/proxied"
    start "$TMP/proxied"
    expect "no forwarding header" "$peer" "$(body "$BASE/")"
    expect "X-Forwarded-For" "ip=203.0.113.7" "$(body -H 'X-Forwarded-For: 203.0.113.7' "$BASE/")"
    expect "forged left value in X-Forwarded-For" "ip=203.0.113.7" \
        "$(body -H 'X-Forwarded-For: 198.51.100.1, 203.0.113.7' "$BASE/")"
    expect "IPv6 CF-Connecting-IP wins" "ip=2001:db8::1" \
        "$(body -H 'CF-Connecting-IP: 2001:db8::1' -H 'X-Forwarded-For: 203.0.113.7' "$BASE/")"
    code -H 'CF-Connecting-IP: 203.0.113.99' "$BASE/?id=1%27%20OR%20%271%27=%271" >/dev/null
    sleep 1
    # Captured first: grep -q on a pipe exits at the match and, under pipefail,
    # the writer's SIGPIPE turns that match into a failure.
    logs="$(docker logs "$NAME" 2>&1)"
    expect "WAF log records the client address" "yes" \
        "$(grep -q '"client_ip":"203.0.113.99"' <<<"$logs" && echo yes || echo no)"
    for _ in $(seq 1 20); do code -H 'CF-Connecting-IP: 203.0.113.50' "$BASE/" >/dev/null; done
    expect "busy client is limited" "429" "$(code -H 'CF-Connecting-IP: 203.0.113.50' "$BASE/")"
    expect "another client behind the same proxy is not" "200" \
        "$(code -H 'CF-Connecting-IP: 203.0.113.51' "$BASE/")"

    # Virtual patch and exclusion blocks of the (waf) snippet, uncommented.
    sed -e '/# >>> virtual patch/,/# <<< virtual patch/ { />>>\|<<</!s/# //; }' \
        -e '/# >>> exclusion/,/# <<< exclusion/ { />>>\|<<</!s/# //; }' "$TMP/direct" >"$TMP/rules"
    start "$TMP/rules"
    expect "virtual patch blocks its path" "403" "$(code "$BASE/admin/export")"
    expect "virtual patch leaves other paths" "200" "$(code "$BASE/")"
    payload='a=x&b=;%20cmd%20/c%20dir'
    code "$BASE/x?$payload" >/dev/null
    code "$BASE/webhooks/x?$payload" >/dev/null
    sleep 1
    logs="$(docker logs "$NAME" 2>&1)"
    expect "rule 932370 fires outside the exclusion" "1" \
        "$(grep -v '/webhooks/' <<<"$logs" | grep '/x?a=x' | grep -c '"id":932370' || true)"
    expect "the excluded request is still audited" "1" \
        "$(grep '/webhooks/x?a=x' <<<"$logs" | grep -c '"id":932380' || true)"
    expect "rule 932370 is removed under /webhooks/" "0" \
        "$(grep '/webhooks/x?a=x' <<<"$logs" | grep -c '"id":932370' || true)"
done

if [[ "$FAILED" -ne 0 ]]; then
    echo "✗ Header tests failed."
    exit 1
fi
echo "✓ Header, client address and guard tests passed."
