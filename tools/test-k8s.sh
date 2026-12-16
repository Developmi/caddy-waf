#!/usr/bin/env bash
# Ephemeral k3d Kubernetes test runner for caddy-waf.
# Creates a k3s cluster, deploys overlays/ci, runs go-ftw via port-forward,
# and verifies zero-downtime pod deletion (PDB + preStop + probes).
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/tools/bin"
CLUSTER_NAME="${K3D_CLUSTER:-caddy-waf-ci}"
K3S_IMAGE="rancher/k3s:${K3S_VERSION:-v1.37.3-k3s1}"
LB_PORT="${K8S_CHAOS_PORT:-18080}"
PF_PORT=9090

export KUBECONFIG
KUBECONFIG="$(mktemp)"
FTW_CONFIG="$(mktemp)"
PF_PID=""

cat > "$FTW_CONFIG" <<'EOF'
testoverride:
  input:
    dest_addr: "127.0.0.1"
    port: 9090
EOF

cleanup() {
    if [[ -n "$PF_PID" ]] && kill -0 "$PF_PID" 2>/dev/null; then
        kill "$PF_PID" 2>/dev/null || true
        wait "$PF_PID" 2>/dev/null || true
    fi
    "$BIN/k3d" cluster delete "$CLUSTER_NAME" >/dev/null 2>&1 || true
    rm -f "$KUBECONFIG" "$FTW_CONFIG"
}
trap cleanup EXIT

echo "=== Creating ephemeral k3d cluster ($CLUSTER_NAME, $K3S_IMAGE) ==="
"$BIN/k3d" cluster delete "$CLUSTER_NAME" >/dev/null 2>&1 || true
"$BIN/k3d" cluster create "$CLUSTER_NAME" \
    --image "$K3S_IMAGE" \
    --k3s-arg "--disable=traefik@server:0" \
    --port "${LB_PORT}:80@loadbalancer" \
    --wait

echo "=== Deploying overlays/ci ==="
"$BIN/kubectl" kustomize --load-restrictor=LoadRestrictionsNone "$ROOT/deploy/kubernetes/overlays/ci" \
    | "$BIN/kubectl" apply -f -

echo "=== Waiting for rollouts ==="
"$BIN/kubectl" -n caddy-waf rollout status deployment/whoami --timeout=120s
"$BIN/kubectl" -n caddy-waf rollout status deployment/caddy-waf --timeout=180s

echo "=== Verifying PSA restricted namespace & pods ==="
ENFORCE_LABEL="$("$BIN/kubectl" get namespace caddy-waf -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')"
if [[ "$ENFORCE_LABEL" != "restricted" ]]; then
    echo "✗ FAIL: namespace caddy-waf PSA enforce label is '$ENFORCE_LABEL' (expected 'restricted')"
    exit 1
fi
"$BIN/kubectl" -n caddy-waf get pods -o wide

echo "=== Starting port-forward svc/caddy-waf ${PF_PORT}:80 ==="
"$BIN/kubectl" -n caddy-waf port-forward svc/caddy-waf "${PF_PORT}:80" >/tmp/caddy-waf-pf.log 2>&1 &
PF_PID=$!

for _ in $(seq 1 30); do
    if curl -fsS "http://127.0.0.1:${PF_PORT}/" >/dev/null 2>&1; then
        break
    fi
    sleep 1
done
curl -fsS "http://127.0.0.1:${PF_PORT}/" >/dev/null

echo "=== Running go-ftw integration suite against 127.0.0.1:${PF_PORT} ==="
"$BIN/go-ftw" run \
    -d "$ROOT/tests/integration" \
    --config "$FTW_CONFIG" \
    --cloud

kill "$PF_PID" 2>/dev/null || true
wait "$PF_PID" 2>/dev/null || true
PF_PID=""

echo "=== Waiting for LoadBalancer port ${LB_PORT} ==="
for _ in $(seq 1 30); do
    if curl -fsS "http://127.0.0.1:${LB_PORT}/" >/dev/null 2>&1; then
        break
    fi
    sleep 1
done

echo "=== Running minimal chaos check (30s curl loop during pod deletion) ==="
VICTIM_POD="$("$BIN/kubectl" -n caddy-waf get pods -l app.kubernetes.io/name=caddy-waf -o jsonpath='{.items[0].metadata.name}')"
echo "Deleting pod $VICTIM_POD while polling http://127.0.0.1:${LB_PORT}/ for 30s..."
"$BIN/kubectl" -n caddy-waf delete pod "$VICTIM_POD" --wait=false

END_TIME=$((SECONDS + 30))
REQ_COUNT=0
FAIL_COUNT=0
while [[ $SECONDS -lt $END_TIME ]]; do
    CODE="$(curl -s -o /dev/null -w "%{http_code}" --max-time 2 "http://127.0.0.1:${LB_PORT}/" || echo "000")"
    REQ_COUNT=$((REQ_COUNT + 1))
    if [[ "$CODE" != "200" ]]; then
        echo "✗ FAIL: request #$REQ_COUNT returned HTTP $CODE during pod deletion"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
    sleep 0.5
done

echo "Chaos loop complete: $REQ_COUNT requests, $FAIL_COUNT failures."
if [[ "$FAIL_COUNT" -ne 0 ]]; then
    exit 1
fi

"$BIN/kubectl" -n caddy-waf rollout status deployment/caddy-waf --timeout=120s

echo "=== Running upstream failover chaos check (30s curl loop during whoami force-delete) ==="
curl -fsS "http://127.0.0.1:${LB_PORT}/whoami" >/dev/null
WHOAMI_POD="$("$BIN/kubectl" -n caddy-waf get pods -l app.kubernetes.io/name=whoami -o jsonpath='{.items[0].metadata.name}')"
echo "Force-deleting whoami pod $WHOAMI_POD while polling http://127.0.0.1:${LB_PORT}/whoami for 30s..."
"$BIN/kubectl" -n caddy-waf delete pod "$WHOAMI_POD" --grace-period=0 --force --wait=false

END_TIME=$((SECONDS + 30))
UPSTREAM_REQS=0
UPSTREAM_FAILS=0
TIMEOUT_COUNT=0
MAX_LATENCY_MS=0
while [[ $SECONDS -lt $END_TIME ]]; do
    RESULT="$(curl -s -o /dev/null -w "%{http_code} %{time_total}" --max-time 15 "http://127.0.0.1:${LB_PORT}/whoami" || echo "000 15.000")"
    CODE="${RESULT%% *}"
    TIME_S="${RESULT##* }"
    LATENCY_MS="$(awk -v t="$TIME_S" 'BEGIN { printf "%d", t * 1000 }')"
    UPSTREAM_REQS=$((UPSTREAM_REQS + 1))
    if [[ "$LATENCY_MS" -gt "$MAX_LATENCY_MS" ]]; then
        MAX_LATENCY_MS="$LATENCY_MS"
    fi
    if [[ "$LATENCY_MS" -ge 15000 ]]; then
        TIMEOUT_COUNT=$((TIMEOUT_COUNT + 1))
    fi
    if [[ "$CODE" != "200" ]]; then
        echo "✗ FAIL: upstream request #$UPSTREAM_REQS returned HTTP $CODE (${LATENCY_MS}ms)"
        UPSTREAM_FAILS=$((UPSTREAM_FAILS + 1))
    fi
    sleep 0.2
done

echo "Upstream failover loop complete: $UPSTREAM_REQS requests, $UPSTREAM_FAILS non-200s, $TIMEOUT_COUNT timeouts (>=15s), max latency ${MAX_LATENCY_MS}ms."
if [[ "$TIMEOUT_COUNT" -ne 0 ]] || [[ "$MAX_LATENCY_MS" -gt 5000 ]] || [[ "$UPSTREAM_FAILS" -ne 0 ]]; then
    exit 1
fi

"$BIN/kubectl" -n caddy-waf rollout status deployment/whoami --timeout=120s
echo "✓ Kubernetes tests (k3d + PSA restricted + go-ftw + chaos + upstream failover) passed."
