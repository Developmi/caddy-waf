# OWASP CRS Tuning Guide for Caddy with Coraza WAF

A practical guide to configuring, tuning, and operating the OWASP Core Rule Set (CRS) v4.31.0 with Coraza WAF v3.8.1 on Caddy.

---

## 1. Understanding Paranoia Levels

CRS 4.x organizes rules into **four paranoia levels (PL1–PL4)**. Each level adds more rules - more security, but also more potential false positives.

| Level | Profile | False Positives | Use Case |
|-------|---------|----------------|----------|
| **PL1** (default) | Core rules, safe for most sites | Minimal | Public-facing sites, APIs, blogs |
| **PL2** | Real user data protection | Moderate | E-commerce, SaaS platforms |
| **PL3** | Additional rules for sensitive data | High | Financial, health, sensitive data |
| **PL4** | Maximum paranoia | Very high | Defense-in-depth, compliance mandates |

### Blocking vs. Executing Paranoia Level

CRS 4.x introduces **two separate settings**:
- `tx.blocking_paranoia_level` - rules that **count toward the anomaly score** and can block
- `tx.executing_paranoia_level` - rules that **run but don't add to the anomaly score** (observe only)

This lets you **test a higher paranoia level before enforcing it**:

```caddyfile
directives `
    # Execute PL2 rules but only block at PL1 level
    SecAction "id:900000,phase:1,pass,nolog,t:none,\
      setvar:tx.blocking_paranoia_level=1,\
      setvar:tx.executing_paranoia_level=2"
`
```

> In CRS 4.x, `tx.executing_paranoia_level` is also known as `tx.detection_paranoia_level`. Both names work. The coraza.conf-recommended ships with both defaulting to 1.

---

## 2. Recommended Adoption Flow

### Phase 1 - Observation (Days 1–14)

Run in **DetectionOnly** mode at PL1. No traffic is blocked.

```caddyfile
SecRuleEngine DetectionOnly

# CRS at default paranoia (PL1)
SecAction "id:900000,phase:1,pass,nolog,t:none,\
  setvar:tx.blocking_paranoia_level=1"
```

### Phase 2 - Graduated Paranoia (Days 15–28)

Set `executing_paranoia_level=2` while keeping `blocking_paranoia_level=1`. PL2 rules run but don't block - you collect data on what would be blocked.

```caddyfile
SecRuleEngine DetectionOnly

SecAction "id:900000,phase:1,pass,nolog,t:none,\
  setvar:tx.blocking_paranoia_level=1,\
  setvar:tx.executing_paranoia_level=2"
```

**Check logs weekly.** Create rule exclusions for any false positives you find. See [section 4](#4-common-exceptions-by-application-type).

### Phase 3 - Enforcement with PL2 (Days 29+)

Once PL2 false positives are tuned:

```caddyfile
SecRuleEngine On

SecAction "id:900000,phase:1,pass,nolog,t:none,\
  setvar:tx.blocking_paranoia_level=2,\
  setvar:tx.executing_paranoia_level=2"

# Anomaly threshold - 5 is the CRS recommended default
setvar:tx.inbound_anomaly_score_threshold=5
```

Repeat the same pattern (observe → tune → enable) for PL3 and PL4 if your risk profile requires it.

---

## 3. Anomaly Scoring Configuration

CRS uses an **anomaly scoring** model. Each matched rule adds a score; if the inbound score exceeds the threshold, the request is blocked.

### Default Thresholds

```caddyfile
# Standard values from coraza.conf-recommended
SecAction "id:900000,phase:1,pass,nolog,t:none,\
  setvar:tx.inbound_anomaly_score_threshold=5,\
  setvar:tx.outbound_anomaly_score_threshold=4"
```

### Tuning the Threshold

| Threshold | Effect |
|-----------|--------|
| **5** (default) | Blocks after ~1 CRITICAL or ~2 HIGH matches. Recommended by CRS project. |
| **10** | Allows more anomalous traffic through. Use only if you have extreme false positive rates. |
| **3** | More aggressive blocking. May catch evasion attempts that barely trigger rules. |

> A threshold of **5** is the CRS-recommended default and works for most deployments. Only change it after data from your observation window.

---

## 4. Common Exceptions by Application Type

### REST/JSON APIs

APIs often trigger false positives on JSON payloads with special characters.

```caddyfile
directives `
    # Paranoia level 1 - safe baseline
    SecAction "id:900000,phase:1,pass,nolog,t:none,\
      setvar:tx.blocking_paranoia_level=1"

    # Disable specific rules that conflict with JSON payloads
    SecRuleRemoveById 932100    # Remote Command Execution
    SecRuleRemoveById 933100    # PHP Injection
    SecRuleRemoveById 942100    # SQL Injection

    # Increase limits for API payloads
    SecRequestBodyLimit 134217728        # 128 MB
    SecRequestBodyNoFilesLimit 131072    # 128 KB
    SecPcreMatchLimit 100000
    SecPcreMatchLimitRecursion 100000
`
```

### GraphQL

GraphQL queries use special characters and long query strings that trigger false positives.

```caddyfile
directives `
    SecAction "id:900000,phase:1,pass,nolog,t:none,\
      setvar:tx.blocking_paranoia_level=1"

    # Common GraphQL false positive rules
    SecRuleRemoveById 932100    # Remote Command Execution
    SecRuleRemoveById 933100    # PHP Injection
    SecRuleRemoveById 942100    # SQL Injection
    SecRuleRemoveById 942200    # SQL Comment Injection

    # Limit paranoia for GraphQL introspection queries
    SecRuleUpdateTargetById 932100 !REQUEST_BODY
    SecRuleUpdateTargetById 933100 !REQUEST_BODY
`
```

### Traditional Web Applications

For standard web apps with user-generated content:

```caddyfile
directives `
    SecAction "id:900000,phase:1,pass,nolog,t:none,\
      setvar:tx.blocking_paranoia_level=1"

    # Parameter-specific exclusions (adjust for your app)
    SecRuleRemoveTargetById 942100 "ARGS:search_term"
    SecRuleRemoveTargetById 941100 "ARGS:comment"
    SecRuleRemoveTargetById 941100 "ARGS:message"

    # Increase PCRE limits for complex pages
    SecPcreMatchLimit 250000
    SecPcreMatchLimitRecursion 250000
`
```

> **Tip:** Use the rule exclusion packages shipped with CRS for popular platforms (WordPress, Drupal, Nextcloud, etc.). Mount `owasp-crs/plugins/` and enable them in `crs-setup.conf`.

### File Upload Endpoints

File uploads frequently trigger CRS rules. Narrow exclusions to specific parameters:

```caddyfile
directives `
    # Only exclude ARGS:file_content, not the whole rule
    SecRuleRemoveTargetById 933210 "ARGS:file_content"
    SecRuleRemoveTargetById 934100 "ARGS:file_content"
`
```

---

## 5. Performance and Limits

### Recommended Production Limits

```caddyfile
directives `
    # Body limits
    SecRequestBodyLimit 134217728          # 128 MB
    SecRequestBodyNoFilesLimit 131072      # 128 KB

    # PCRE performance
    SecPcreMatchLimit 100000
    SecPcreMatchLimitRecursion 100000

    # Collection timeout
    SecCollectionTimeout 600

    # Anomaly threshold (CRS-recommended default)
    SecAction "id:900000,phase:1,pass,nolog,t:none,\
      setvar:tx.inbound_anomaly_score_threshold=5,\
      setvar:tx.outbound_anomaly_score_threshold=4,\
      setvar:tx.blocking_paranoia_level=1,\
      setvar:tx.executing_paranoia_level=1"
`
```

### Response body inspection cost

`SecResponseBodyAccess` instructs Coraza to buffer and inspect upstream HTTP response bodies against OWASP CRS outbound rules. The image ships with `SecResponseBodyAccess On` (inherited from Coraza v3.8.1 `coraza.conf-recommended`), and this default is kept intentionally to provide defense in depth against information disclosure.

#### Measurement environment

- **Image & deployment**: `ghcr.io/developmi/caddy-waf:v3.8.0@sha256:43bbf8f9e5251ddc53197ff09e596042b2d20d313436ccc371c6cce920d7e9e0`, deployed with `deploy/kubernetes/base` (commit `3030920`) on `k3s v1.37.3+k3s1`.
- **Pod & WAF settings**: 1 CPU / 512 MiB pod limit (`GOMAXPROCS=1`, inherited by Go 1.27.5 from the cgroup quota); CRS 4.31.0 at paranoia level 1, `SecRuleEngine On`, `SecResponseBodyLimit 524288` (`ProcessPartial`), and `SecResponseBodyMimeType text/plain text/html text/xml` (image defaults).
- **Node & backend**: 2 vCPU / 2.5 GiB KVM VM on a 12-thread AMD host; backend is 2 replicas of a real FastAPI application (SOS Animales).
- **Load profile**: `k6` (`constant-arrival-rate`) from the host across 4 fixed threads, with a traffic mix of 50% `GET /` (27,529-byte HTML), 30% a list endpoint (1,005 bytes), and 20% a second list endpoint (1,319 bytes).
- **Run methodology**: 1 min warmup + 5 min measured, median of 3 runs per cell, fixed arrival rate of 10, 20 and 30 RPS. Pod CPU was read from kubelet (cAdvisor), not from Caddy.
- **Lab 1 artifacts**: [Lab 1](https://github.com/Developmi/platform-labs/tree/main/labs/01-k3s-hardened) · [summary.json](https://github.com/Developmi/platform-labs/blob/main/labs/01-k3s-hardened/results/2026-12-16/summary.json) · [raw data release](https://github.com/Developmi/platform-labs/releases/tag/lab-01-2026-12-16)

| Variant | WAF CPU-ms per request | p50 (ms) | p95 (ms) | p99 (ms) |
| --- | --- | --- | --- | --- |
| Direct to app (no WAF) | — | 3.89 | 5.02 | 6.08 |
| `DetectionOnly` | 20.85 | 39.10 | 46.08 | 55.71 |
| `SecRuleEngine On` (image default) | 21.71 | 38.79 | 46.27 | 56.11 |
| `On` + `SecResponseBodyAccess Off` | 1.70 | 5.01 | 6.55 | 9.01 |

- Across 10/20/30 RPS, `On` costs 20.60–21.71 CPU-ms/req and `On` + `SecResponseBodyAccess Off` costs 1.60–1.86 (~92 % less).
- With `SecResponseBodyAccess Off`, one WAF pod sustained 200 RPS at 1.29 CPU-ms/req, p95 7.04 ms (direct to app: 4.27 ms), 0 % CPU throttling.
- With the default, one pod with 1 CPU reaches its knee near 30 RPS on this traffic mix (p95 77.34 ms at 30 RPS).

What these numbers show (and what they do not):

- On this traffic mix, response body inspection accounts for the vast majority of WAF CPU cost (21.71 vs. 1.70 CPU-ms per request at 20 RPS).
- `DetectionOnly` is **not** cheap: it evaluates the same rules and only skips blocking.
- Cost depends on response size and MIME type. A small JSON API does not pay the same cost as a 27 KB HTML page, because `application/json` is not in the default `SecResponseBodyMimeType`.
- Do not treat these latencies as universal across hardware or conclude that Coraza is slow in general. The portable metric is CPU-ms per request for this environment and traffic mix.

#### What you lose if you turn it off

Disabling response body inspection stops evaluating CRS outbound rules (families 950–959): SQL error leaks, PHP/Java/IIS stack traces, directory listings, web shells in responses, and `outbound_anomaly_score`. Inbound rules (SQLi, XSS, RCE, etc.) remain active.

#### How to turn it off for one site

Place `SecResponseBodyAccess Off` **after** `Include /etc/caddy/coraza.conf` inside that site's `coraza_waf` block (if placed before, the `Include` resets it to `On`). Based on the `(waf)` snippet in `Caddyfile.example`:

```caddyfile
static.example.com {
    coraza_waf {
        directives `
            # 1. Base Coraza configuration
            Include /etc/caddy/coraza.conf

            # 2. OWASP CRS setup configuration
            Include /etc/caddy/owasp-crs/crs-setup.conf

            # 3. OWASP CRS protection rules
            Include /etc/caddy/owasp-crs/rules/*.conf

            # 4. WAF Engine Mode & per-site response body opt-out
            # SecResponseBodyAccess Off MUST come after Include /etc/caddy/coraza.conf
            SecRuleEngine On
            SecResponseBodyAccess Off

            # 5. Audit logging configuration
            SecAuditEngine RelevantOnly
            SecAuditLog /dev/stdout
            SecAuditLogFormat JSON
            SecAuditLogParts ABCDEFGHIJKZ
        `
    }

    reverse_proxy backend:8080
}
```

#### Middle ground

If you do not want to disable response inspection globally for a site, you have two middle-ground options: (1) keep `SecResponseBodyAccess On` and remove `text/html` from `SecResponseBodyMimeType` on sites serving large, trusted HTML; or (2) turn it off on routes serving large HTML or files and keep it on routes whose errors may leak information (for example, backend error pages), noting that JSON is only inspected if `application/json` is added to `SecResponseBodyMimeType`. Note that these middle-ground options have not been measured here.

Measure on your own traffic: CPU-ms per request = pod CPU (mCPU) / achieved RPS

### Upstream failover

By default, Caddy's `reverse_proxy` has no `response_header_timeout`, disables retries (`lb_try_duration` defaults to `0`), disables passive health checks (`fail_duration` defaults to `0`), and uses a `3s` `dial_timeout`. If an upstream host or node disappears silently (no TCP RST), a request routed to it can hang until a downstream or client timeout expires.

#### Lab 1 finding (experiment 3b)

In [platform-labs Lab 1](https://github.com/Developmi/platform-labs/tree/main/labs/01-k3s-hardened) (experiment 3b, abrupt node shutdown via `virsh destroy` for 120 s under 20 RPS through `caddy-waf`, exact figures in the lab's `summary.json`):

- Endpoints on the dead node remained `ready: true` for ~47–50 s until Kubernetes marked the node `NotReady`.
- A request routed by `caddy-waf` to the pod on the dead node hung for 60 s until the client timeout expired.
- Remaining requests succeeded only because Caddy's keep-alive connection pool was pinned to the pod on the surviving local node.

#### Recommended `(upstream_resilience)` snippet

`Caddyfile.example` provides an `(upstream_resilience)` snippet that can be imported inside `reverse_proxy` blocks:

```caddyfile
(upstream_resilience) {
    lb_try_duration 5s
    lb_try_interval 250ms
    fail_duration 30s
    max_fails 1

    transport http {
        dial_timeout 2s
        response_header_timeout 30s
    }
}
```

- `dial_timeout 2s` (default `3s`) bounds TCP connection establishment to an unreachable host.
- `response_header_timeout 30s` (default: no timeout) bounds how long Caddy waits for response headers after sending the request, well below typical 60 s client/LB timeouts. Raise or override it on routes that legitimately take longer (for example, large report exports or streaming).
- `lb_try_duration 5s` (default `0`) and `lb_try_interval 250ms` (default `250ms`) retry failed attempts across healthy backends for up to 5 s.
- `fail_duration 30s` (default `0`, off) and `max_fails 1` (default `1`) enable passive health checks so a failing upstream is ejected for 30 s. `unhealthy_latency` is intentionally omitted from the shared snippet so occasional slow responses do not eject healthy backends; add it per route only when you have a strict latency SLA.

#### Kubernetes: ClusterIP Service vs. headless `dynamic a`

When `reverse_proxy` points to a standard Kubernetes `ClusterIP` Service (a single DNS name / virtual IP), Caddy sees one logical upstream. Passive health checks then mark the **entire Service** unhealthy on failure rather than an individual pod.

For pod-level load balancing and ejection in Kubernetes, expose the backend through a headless Service (`clusterIP: None`) and resolve pod IPs with `dynamic a`:

```caddyfile
reverse_proxy {
    dynamic a backend.default.svc.cluster.local 8080 {
        refresh 10s
    }
    import upstream_resilience
}
```

`refresh` defaults to `1m` in Caddy; lowering it (for example, `10s`) speeds up convergence when pods are added or removed, subject to CoreDNS caching. Note that Caddy does not run active health checks against dynamic upstreams, and passive health checks work best when the upstream list is relatively stable.

#### What it does not protect

- **Non-idempotent requests after connection establishment**: `lb_retry_match` defaults to `GET` only. If the TCP dial fails, Caddy always retries because no request was sent; if the connection succeeded and the round-trip failed, Caddy does **not** retry `POST`, `PUT`, `DELETE`, or `PATCH` requests (to avoid duplicating mutations). Use `lb_retry_match { method GET HEAD }` if you also want `HEAD` retried on round-trip failure.
- **Endpoints with legitimately slow first-byte latency**: a route that takes longer than `response_header_timeout` to emit headers will receive `504 Gateway Timeout` unless that route overrides `response_header_timeout`.

### Notes

- Each higher paranoia level loads additional CRS rules, so rule-processing cost grows with the level. Measure on your own traffic before raising it, and only enable PL3–PL4 if your security requirements justify it.
- The image ships the `coraza.conf-recommended` from Coraza v3.8.1 (SHA256-verified at build time). Mounting a custom `coraza.conf` is unnecessary unless you need non-standard tuning.

---

## 6. Monitoring and Alerts

### Caddy Metrics (admin /metrics)

The metrics listener of `Caddyfile.example` (`:2020/metrics`) exposes Prometheus metrics. With the
observability stack enabled, scrape this endpoint with either backend:

- `caddy_http_requests_total` - Total requests (labels: server, handler, method)
- `caddy_http_request_duration_seconds` - Request latency histogram (labels include `code`)
- `caddy_http_requests_in_flight` - Concurrent requests gauge
- `caddy_reverse_proxy_upstreams_healthy` - Backend upstream health (0/1)
- `caddy_config_last_reload_successful` - Config reload status

> **Note:** coraza-caddy (up to v2.6.1) does not export `coraza_waf_*` metrics
> (upstream limitation tracked in [coraza-caddy#82](https://github.com/corazawaf/coraza-caddy/issues/82)).
> WAF rule IDs and decisions are in the JSON audit log on stdout.

See [README.md: Observability](README.md#-observability-metrics--dashboards)
for the dual-backend (VictoriaMetrics + Prometheus) setup with Grafana.

### Log Configuration for SIEM

```caddyfile
log {
    output stdout
    level "info"
    format json {
        time_format "iso8601"
    }
}

coraza_waf {
    directives `
        SecAuditEngine RelevantOnly
        SecAuditLog /dev/stdout
        SecAuditLogFormat JSON
        SecAuditLogParts ABCDEFGHIJKZ
    `
}
```

### Key Metrics to Watch

| Rule ID | Description | Action on Spike |
|---------|-------------|----------------|
| 920270 | Invalid character in request | Check frontend encoding |
| 942100 | SQL Injection detected | Investigate - rarely false positive |
| 932100 | Remote Command Execution | Review file upload flows |
| 941100 | XSS Attack detected | Validate sanitization |
| 942200 | SQL Comment Injection | Check API query parameters |

---

## 7. Updating CRS Rules Without Rebuilding

### Method A - Volume Mount

Mount updated CRS rules as a volume. The container uses the mounted rules instead of the baked-in ones:

```yaml
volumes:
  - ./owasp-crs:/etc/caddy/owasp-crs:ro
```

### Method B - Init Script

Add an init container or sidecar that downloads and verifies the rules:

```bash
#!/bin/sh
set -euo pipefail

CRS_VERSION="v4.31.0"
CRS_SHA256="ee97340420db67e0c090240dd1ece46a1e0636e959c0d4747491c971538da886"

wget -q -O /tmp/coreruleset.tar.gz \
  "https://github.com/coreruleset/coreruleset/archive/refs/tags/${CRS_VERSION}.tar.gz"

echo "${CRS_SHA256}  /tmp/coreruleset.tar.gz" | sha256sum -c -

tar xzf /tmp/coreruleset.tar.gz -C /etc/caddy/owasp-crs --strip-components=1
rm -f /tmp/coreruleset.tar.gz
```

> **Always verify the SHA256 checksum** from the [official CRS releases](https://github.com/coreruleset/coreruleset/releases) before applying.

---

## 8. Troubleshooting

### Common False Positive Patterns

1. **Legitimate User-Agents getting blocked** - Add exceptions in `crs-setup.conf`
2. **Parameters with Base64/JSON content** - Use `SecRuleRemoveTargetById` scoped to the specific parameter
3. **APIs with GraphQL introspection** - Create targeted exclusions for the introspection endpoint
4. **File uploads with binary content** - Remove `933210` and `934100` only for upload routes

### Temporary Debug Mode

```caddyfile
coraza_waf {
    directives `
        SecDebugLog /dev/stdout
        SecDebugLogLevel 3

        # CRS test mode - run all rules including PL4
        SecAction "id:900000,phase:1,pass,nolog,t:none,\
          setvar:tx.blocking_paranoia_level=4,\
          setvar:tx.executing_paranoia_level=4"
    `
}
```

> ⚠️ Never run with `SecDebugLogLevel 3` or `paranoia_level=4` in production. Use only for targeted debugging on staging.

### Quick Reference - CRS Rule Categories

| Prefix | Category | Common False Positives |
|--------|----------|----------------------|
| 93xxx | RCE, PHP Injection | File uploads, CLI tools |
| 94xxx | SQL Injection | Search params, JSON payloads |
| 95xxx | Data Leakage | Debug endpoints |
| 96xxx | Scanner Detection | Monitoring tools |
| 92xxx | Protocol/Encoding | External health checks |

---

## 9. References

- [OWASP CRS Documentation](https://coreruleset.org/docs/)
- [CRS Paranoia Levels](https://coreruleset.org/docs/2-how-crs-works/2-2-paranoia_levels)
- [Coraza WAF Configuration](https://coraza.io/docs/)
- [Coraza with Caddy](https://github.com/corazawaf/coraza-caddy)
- [CRS Releases & Checksums](https://github.com/coreruleset/coreruleset/releases)
- [Coraza conf-recommended (v3.8.1)](https://github.com/corazawaf/coraza/blob/v3.8.1/coraza.conf-recommended)
