# Kubernetes Deployment (Kustomize)

Minimal, hardened Kustomize manifests for running `caddy-waf` on Kubernetes under Pod Security Admission (`restricted`).

## What Is Included

`deploy/kubernetes/base/` provides:

- `namespace.yaml`: `caddy-waf` namespace with `pod-security.kubernetes.io/{enforce,audit,warn}: restricted`.
- `serviceaccount.yaml`: dedicated `caddy-waf` ServiceAccount with `automountServiceAccountToken: false`.
- `deployment.yaml`: 2-replica `Deployment` pinned to `ghcr.io/developmi/caddy-waf:v3.9.0` by digest, `RollingUpdate` (`maxUnavailable: 0`, `maxSurge: 1`), `topologySpreadConstraints` across `kubernetes.io/hostname` (`ScheduleAnyway`), UID/GID/fsGroup `1337`, `readOnlyRootFilesystem: true`, `allowPrivilegeEscalation: false`, `capabilities: drop [ALL], add [NET_BIND_SERVICE]`, `RuntimeDefault` seccomp profile, memory-backed `/tmp` (`64Mi`), `emptyDir` for `/data` and `/config`, `preStop` sleep (`5s`) with `terminationGracePeriodSeconds: 30`, and `:2019/metrics` startup/liveness probes + `:80` `tcpSocket` readiness probe.
- `service.yaml`: `LoadBalancer` Service exposing `80/TCP`, `443/TCP`, and `443/UDP` with `externalTrafficPolicy: Local`.
- `service-metrics.yaml`: internal `ClusterIP` Service exposing `2020/TCP` (metrics only; the admin API stays on loopback) for Prometheus/VictoriaMetrics scraping.
- `pdb.yaml`: `PodDisruptionBudget` with `minAvailable: 1` and `unhealthyPodEvictionPolicy: AlwaysAllow`.
- `networkpolicy.yaml`: default-deny ingress/egress, ingress to `80/443`, ingress to `2020` only from pods labeled `app.kubernetes.io/component: monitoring`, DNS egress to `kube-system`, and backend egress to pods labeled `app.kubernetes.io/part-of: caddy-waf-backend`.
- `kustomization.yaml`: `configMapGenerator` referencing `../../../Caddyfile.example` (single source of truth; zero duplicate Caddyfile copies).

## How to Apply

Because `base/kustomization.yaml` references `../../../Caddyfile.example` outside the `deploy/kubernetes/base/` directory, Kustomize requires `--load-restrictor=LoadRestrictionsNone` (standard `kubectl apply -k` enforces `LoadRestrictionsRootOnly` and rejects parent paths):

```bash
kubectl kustomize --load-restrictor=LoadRestrictionsNone deploy/kubernetes/base | kubectl apply -f -
```

Wait for the rollout:

```bash
kubectl -n caddy-waf rollout status deployment/caddy-waf
```

### Customizing the Caddyfile

The base ships `Caddyfile.example` as a template (it only reads `ACME_EMAIL`; sites and upstreams are defined inside the Caddyfile). For a real deployment, replace the ConfigMap from your overlay with `configMapGenerator` and `behavior: replace`, just as `overlays/ci` does:

```yaml
configMapGenerator:
  - name: caddyfile
    behavior: replace
    files:
      - Caddyfile=Caddyfile.prod
```

### Resource Requests & Probes

- **Requests (`100m` CPU, `128Mi` memory)**: Provides sufficient startup headroom for Coraza WAF + OWASP CRS rule compilation without starving multi-replica scheduling on small single-node or 3-node lab clusters, while keeping Compose-equivalent `limits` (`1` CPU, `512Mi` memory).
- **Readiness probe (`tcpSocket` on port `80`)**: Verifies that Caddy's HTTP traffic listener is bound and accepting connections without depending on upstream backend availability or triggering CRS rules (unlike `httpGet` on `/`) and without spawning `curl` inside the container.
- **NetworkPolicy & kubelet probes**: Kubelet health probes originate from the host/node network; on k3s (`kube-router`) and standard CNIs, kubelet probes continue to succeed with `default-deny-all` applied (verified in CI).
- **Backend egress**: Update the `podSelector` in `base/networkpolicy.yaml` (`app.kubernetes.io/part-of: caddy-waf-backend`) if your upstream pods use a different label.

## Limits

1. **Client source IP (`externalTrafficPolicy: Local`)**: `rate_limiting` (`key {client_ip}`) and OWASP CRS IP rules rely on the real client IP. Using `externalTrafficPolicy: Cluster` SNATs traffic to the node IP, collapsing all clients into a single rate-limit bucket and causing false-positive blocks. `externalTrafficPolicy: Local` preserves the client IP on ServiceLB/klipper and cloud load balancers; not verifiable in k3d CI (verified on k3s ServiceLB in [platform-labs Lab 1](https://github.com/Developmi/platform-labs/tree/main/labs/01-k3s-hardened): caddy-waf logged `client_ip` = the load generator's address), with the consequence that only nodes hosting a `caddy-waf` replica receive traffic (mitigated by `topologySpreadConstraints` across `kubernetes.io/hostname`).
2. **Per-replica state & TLS**: Rate-limit counters and ACME certificates live in each pod's local memory / `emptyDir` (`/data`). With 2 replicas, the effective rate limit is doubled per client and each pod would independently request ACME certificates. Shared ACME storage is out of scope for this base manifest; for TLS, use `tls internal` in your Caddyfile or mount a TLS certificate `Secret` into `/etc/caddy/` via an overlay.
3. **ACME blocked by egress policy**: `default-deny-all` blocks outbound `443/TCP`, so the base cannot reach Let's Encrypt / ACME servers even if a real domain is configured. To enable ACME from an overlay, add an egress rule allowing `443/TCP` (for example to `0.0.0.0/0` minus private RFC1918 CIDRs):

   ```yaml
   - to:
       - ipBlock:
           cidr: 0.0.0.0/0
           except: ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"]
     ports:
       - port: 443
         protocol: TCP
   ```
4. **Failure trade-off (measured)**: on an abrupt `kill -9` of the WAF pod on the ingress node under 20 RPS, `Local` failed 14 requests (median of 3) and `Cluster` 3, with ~4–5 s to a new Ready pod; graceful deletes failed 0 in both. See Lab 1 chaos results.

## Out of Scope

- Helm charts
- HorizontalPodAutoscaler (HPA)
- Third-party Ingress controllers (Caddy WAF **is** the ingress gateway)
- `cert-manager` or shared distributed ACME storage
