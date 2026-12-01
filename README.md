<div align="center">

<img src="assets/caddy-waf.png" alt="Caddy WAF logo" width="120"/>

# Caddy WAF | Developmi

_Hardened Caddy web server distribution with Coraza WAF and OWASP CRS v4 - tested with 122 integration cases, signed supply chain (Cosign/SLSA), and safe DetectionOnly staged rollout._

[![Version](https://img.shields.io/github/v/tag/Developmi/caddy-waf?style=for-the-badge&label=Version)](https://github.com/Developmi/caddy-waf/tags)
[![Tech](https://img.shields.io/badge/Caddy_v2.11.9_|_Coraza_v2.6.2-green?style=for-the-badge&logo=caddy&logoColor=white)](https://caddyserver.com)
[![Docker](https://img.shields.io/badge/Docker_|_READY-2496ED?style=for-the-badge&logo=docker&logoColor=white)](https://github.com/Developmi/caddy-waf/pkgs/container/caddy-waf)
[![CI](https://img.shields.io/github/actions/workflow/status/Developmi/caddy-waf/test-waf.yml?branch=main&style=for-the-badge&label=CI)](https://github.com/Developmi/caddy-waf/actions/workflows/test-waf.yml)
[![Supply Chain](https://img.shields.io/badge/Supply_Chain-Cosign_|_Trivy-4A90D9?style=for-the-badge)](https://github.com/Developmi/caddy-waf/actions)
[![Status](https://img.shields.io/badge/Status-Production_Active-brightgreen?style=for-the-badge)](https://github.com/Developmi/caddy-waf/pkgs/container/caddy-waf)
[![License](https://img.shields.io/github/license/Developmi/caddy-waf?style=for-the-badge)](LICENSE)
[![OpenSSF Best Practices](https://img.shields.io/cii/level/15124?style=for-the-badge&label=OPENSSF%20BEST%20PRACTICES)](https://www.bestpractices.dev/projects/15124)

> Curated by [Miguel Lozano](https://developmi.com) • [GitHub](https://github.com/developmi) • [Container Registry](https://github.com/developmi/caddy-waf/pkgs/container/caddy-waf)

</div>

---

## Table of contents

- [Overview](#-overview)
- [Quick Start](#-quick-start)
- [Architecture](#-architecture)
- [Configuration Guide](#-configuration-guide)
- [Docker Deployment](#-docker-deployment)
- [Testing & Validation](#-testing--validation)
- [Monitoring & Observability](#-monitoring--observability)
- [Operations Documentation](#-operations-documentation)
- [Security](#-security)
- [Changelog](#-changelog)
- [Contributing](#-contributing)
- [License](#-license)
- [Contact & Support](#-contact--support)

---

## 🎯 Overview

**Problem:** Deploying a web application firewall typically requires weeks of tuning, dedicated appliances, and specialized security expertise. Most WAF solutions block legitimate traffic on day one, disrupting your users and forcing you to disable protections you just deployed.

**This project solves that.** It packages Caddy - the web server with automatic TLS - with Coraza WAF and the OWASP Core Rule Set into a single hardened container. The WAF defaults to **DetectionOnly mode**, giving you a safe observation window before enforcement. It comes preconfigured with OWASP CRS v4.31.0 covering SQL injection, XSS, command injection, and OWASP Top 10 vectors across 14 rule families - allowing you to baseline legitimate application traffic and tune exclusions during observation before enforcing active blocking.

Starting from v3.0.0, the image ships with an updated Caddy core (currently 2.11.9, see the Dockerfile), official upstream rate limiting and DNS plugins, and native security header support - giving the project full control over maintenance cadence, security patches, and feature development.

> [!NOTE]
> **Independent Distribution:** This repository (`developmi/caddy-waf`) is an independent open-source distribution engineered around OWASP Coraza WAF, OWASP CRS v4, and automated container hardening. It is unaffiliated with and distinct from other community projects with similar naming (such as `fabriziosalmi/caddy-waf`).

### ✨ Features

#### 🔒 Security First
- **Non-root execution**: Runs as `caddy` user (UID 1337) - no root privileges
- **Supply chain security**: Pinned versions, SHA256 verification of OWASP CRS rules, Cosign-signed images, SBOM attestations
- **Multi-stage builds**: Builder stage separated from the runtime image; only the compiled binary and configuration are copied
- **Health monitoring**: Process verification healthcheck at both image and compose level
- **Structured logging**: JSON logs for SIEM integration

#### 🛡️ WAF Capabilities
- **Coraza WAF v3.8.1 (via coraza-caddy v2.6.2)**: Web application firewall engine (Go)
- **OWASP CRS v4.31.0**: Core Rule Set covering SQLi, XSS, RCE, and protocol violations across 14 rule families
- **DetectionOnly by default**: Mitigates false-positive operational risk during initial rollout
- **Audit logging**: JSON audit logs to stdout for easy monitoring
- **Rate limiting**: Built-in and active rate limiting via `mholt/caddy-ratelimit` with reusable snippet and burst test verification
- **Security headers & CSP**: Automated security header injection (HSTS, nosniff, DENY, Permissions-Policy, and Content Security Policy)

#### 🚀 Deployment
- **Alpine base**: Official `caddy` Alpine image pinned by digest
- **TLS by default**: Automatic Let's Encrypt integration
- **Multi-architecture**: Supports linux/amd64 and linux/arm64
- **Container runtimes**: Docker Compose and standalone Docker today; Kubernetes manifests are planned (see [ROADMAP.md](ROADMAP.md))
- **Bare-metal ready**: Systemd service file included for non-containerized deployments

---

## ⚡ Quick Start

### Prerequisites

- Docker 24.x+ and Docker Compose v2.x+

### 1. Pull the Image
```bash
docker pull ghcr.io/developmi/caddy-waf:v3.7.1
```

### 2. Create Environment File
```bash
cp .env.example .env
# Edit .env with your domain/backend/image values
```

### 3. Create Runtime Caddyfile From Template
```bash
cp Caddyfile.example Caddyfile
# Edit Caddyfile for your domain and upstreams
```

### 4. Build Your Custom Image (Recommended for your own distribution)
```bash
docker build -t your-registry/your-caddy-waf:custom \
  --build-arg CORAZA_CADDY_REF=v2.6.2 \
  --build-arg CADDY_RATELIMIT_REF=5625512 \
  --build-arg CADDY_DNS_CLOUDFLARE_REF=v0.2.4 \
  .
```

Then set `CADDY_WAF_IMAGE=your-registry/your-caddy-waf:custom` in `.env`.

### 5. Basic Caddyfile Configuration
```caddyfile
{
    order coraza_waf first
}

yourdomain.com {
    respond "Caddy with Coraza WAF is running" 200
}
```

### 6. Start the Container
```bash
docker compose up -d
```

---

## 🏗️ Architecture

```
caddy-waf/
├── assets/                   # Brand assets (logo)
├── deploy/
│   └── systemd/              # Systemd service unit for bare-metal
├── docs/                     # Operations docs (deployment, IR, compliance)
├── .github/workflows/        # CI/CD (build, scan, sign, push)
├── metrics/                  # Backend-agnostic Prometheus scrape config
├── grafana/                  # Provisioned datasources + dashboards
├── Dockerfile                # Multi-stage build with pinned plugins
├── docker-compose.yml        # Production-grade compose with security hardening
├── Caddyfile                 # Runtime configuration - untracked, generated from Caddyfile.example (WAF + TLS + reverse proxy)
├── Caddyfile.example         # Templated configuration with 5 deployment examples
├── .env.example              # Environment variable template (3 groups)
├── TUNING.md                 # WAF tuning guide per application type
├── ROADMAP.md                # Planned enhancements and compliance roadmap
├── CHANGELOG.md              # Version history (Keep a Changelog)
├── CONTRIBUTING.md           # Contribution guidelines
├── SECURITY.md               # Vulnerability disclosure policy
└── LICENSE                   # MIT License
```

### Data flow

```mermaid
flowchart LR
    Client[Client] -->|HTTPS :443| Caddy[Caddy v2.11.9]
    Caddy -->|WAF layer| Coraza[Coraza WAF v2.6.2]
    Coraza -->|OWASP CRS v4.31.0| Rules[CRS v4 Rules]
    Coraza -->|Decision| Action{Allow?}
    Action -->|Yes| Backend[Upstream Backend]
    Action -->|No| Block[Block + Audit Log]
    Block -->|JSON| SIEM[SIEM / Log Aggregator]
    Caddy -->|Auto TLS| LE[Let's Encrypt]
```

---

## 📖 Configuration Guide

### WAF Modes
The WAF operates in three modes (configured in Caddyfile):

1. **DetectionOnly** (Default): Logs attacks without blocking - perfect for initial deployment
2. **On**: Active protection - blocks malicious requests
3. **Off**: Disables WAF completely

> **Recommended rollout:** Keep `SecRuleEngine DetectionOnly` for a 7–14 day observation window. Review audit logs, tune CRS exclusions, then switch to `SecRuleEngine On` only after establishing a stable false-positive baseline.

### Example Caddyfile with WAF
```caddyfile
{
    email admin@example.com
    order coraza_waf first

    # JSON logging for observability
    log {
        output stdout
        format json
    }
}

(waf) {
    coraza_waf {
        directives `
            Include /etc/caddy/coraza.conf
            Include /etc/caddy/owasp-crs/crs-setup.conf
            Include /etc/caddy/owasp-crs/rules/*.conf

            # Start with DetectionOnly, change to On after tuning
            SecRuleEngine DetectionOnly

            # Audit logging
            SecAuditEngine RelevantOnly
            SecAuditLog /dev/stdout
            SecAuditLogFormat JSON
        `
    }
}

# Your site configuration
example.com {
    import waf
    reverse_proxy backend:8080
}
```

### Advanced Configuration
For detailed WAF tuning, rule exceptions, and performance optimization, see the complete [TUNING GUIDE](TUNING.md).

Project roadmap and planned security integrations are tracked in [ROADMAP.md](ROADMAP.md).

### Using Custom OWASP CRS Rules
Mount your custom rules directory:
```yaml
volumes:
  - ./custom-crs:/etc/caddy/owasp-crs
```

### Environment Variables
| Variable | Default | Description |
|----------|---------|-------------|
| `CADDY_WAF_IMAGE` | `ghcr.io/developmi/caddy-waf:v3.7.1` | Caddy WAF image reference |
| `EXAMPLE_APP_IMAGE` | `traefik/whoami:v1.12.0@sha256:c4717a8d1f0134a7444e24f881160e033991f23027c6c5a9a3f8fd22e70d1d44` | Demo backend image |
| `SITE_ADDRESS` | `localhost` | Site address/server name used by Caddy |
| `BACKEND_UPSTREAM` | `example-app:80` | Reverse proxy backend upstream |
| `ACME_EMAIL` | (empty) | Email for Let's Encrypt certificates |
| `GRAFANA_ADMIN_PASSWORD` | (none) | Required only for the observability profiles; Grafana will not start without it |

### Plugins Included
- `github.com/corazawaf/coraza-caddy/v2@v2.6.2` - Coraza WAF integration
- `github.com/mholt/caddy-ratelimit@v0.1.0` - Rate limiting (DDoS protection)

> **Note:** `caddy-ratelimit` development is active but releases are not tagged beyond `v0.1.0`. This image pins the module by commit SHA (`5625512`) to include post-tag fixes. See [Dockerfile](./Dockerfile) for the pinned reference.

- `github.com/caddy-dns/cloudflare@v0.2.4` - Cloudflare DNS for ACME challenges

> **Security headers** are handled via Caddy's native `header` directive - no external plugin needed.

---

## 🐳 Docker Deployment

### Default compose stack
```bash
# Start with example backend
cp .env.example .env
cp Caddyfile.example Caddyfile
docker compose up -d
```

### Build from source
```bash
docker build \
  --build-arg CORAZA_CADDY_REF=v2.6.2 \
  --build-arg CADDY_RATELIMIT_REF=5625512 \
  --build-arg CADDY_DNS_CLOUDFLARE_REF=v0.2.4 \
  -t caddy-waf:custom .
```

### Systemd deployment (bare-metal)
The unit runs on the **host network namespace**, so it uses the zero-trust
config `deploy/systemd/Caddyfile.systemd` - the admin API is bound to loopback
only (`admin localhost:2019`). Never use `0.0.0.0:2019` on a host network: the
admin API accepts config POSTs.

**Prerequisite:** caddy binary with Coraza and `/etc/caddy/coraza.conf` + `/etc/caddy/owasp-crs` installed on the host (see pre-flight checklist in `docs/deployment-checklist.md`).

```bash
sudo cp deploy/systemd/caddy-waf.service /etc/systemd/system/
sudo useradd -r -s /usr/sbin/nologin caddy-waf
sudo install -D -o caddy-waf -g caddy-waf -m 0640 deploy/systemd/Caddyfile.systemd /etc/caddy/Caddyfile
sudo -u caddy-waf caddy validate --config /etc/caddy/Caddyfile
sudo systemctl daemon-reload
sudo systemctl enable --now caddy-waf
```

### Supply chain verification

Verify the image signature before pulling in production:

```bash
cosign verify \
  --certificate-identity "https://github.com/developmi/caddy-waf/.github/workflows/docker-build-scan-sign.yml@refs/heads/main" \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  ghcr.io/developmi/caddy-waf@sha256:<digest>
```

> **Tip:** Use immutable image digests (`@sha256:...`) instead of version tags in production for deterministic deployments.

---

## 🧪 Testing & Validation

### Verify Installation
```bash
# Check container health
docker ps --filter "name=caddy-waf"

# View logs
docker logs caddy-waf

# Test WAF is working
curl -I https://yourdomain.com
```

### Security Scanning
```bash
# Scan image with Trivy
docker run --rm aquasec/trivy image ghcr.io/developmi/caddy-waf:v3.7.1

# Scan with Docker Scout
docker scout quickview ghcr.io/developmi/caddy-waf:v3.7.1
```

### Integration Tests (go-ftw & Perimeter Hardening)

The WAF and perimeter defenses are rigorously verified using the [go-ftw](https://github.com/coreruleset/go-ftw) framework and automated HTTP assertion gates across **122 automated integration tests** structured under Screaming Architecture:

```bash
# General test suite (runs all linters + 122 WAF tests + live security headers + bare-boot regression)
make test

# Granular suites (run in milliseconds for fast feedback loops)
make test-waf        # Runs all 122 integration tests + live security header verification
make test-baseline   # Runs 00-baseline (12 tests: clean traffic + false-positive resilience)
make test-evasion    # Runs 01-evasion (6 tests: double-encoding, fullwidth, bypass vectors)
make test-hardening  # Runs 02-hardening (10 tests: .env, .git, .aws, Docker, .sql, .bak + headers)
make test-crs        # Runs crs/ (94 tests across all 14 OWASP CRS v4.31.0 rule families)
make test-suite SUITE=crs/942-attack-sqli  # Target any specific family or subdirectory
make test-boot       # Runs bare-boot regression gate (proves baked container boots as UID 1337)
```

#### Pre-push and release gates

```bash
make check                          # lint + check-exceptions + check-dockerignore (no containers started)
make check-exceptions               # validates .trivyignore.yaml: justification, owner, URL, expiry <= 90 days
make check-dockerignore             # validates .dockerignore secret and context exclusions
make release-ready IMAGE=<image>    # doctor + check + test-security against the given image (default caddy-waf:local)
make check-upstream                 # read-only gh api report of PINNED vs LATEST (Caddy, CRS, coraza-caddy, cloudflare, ratelimit, go-jose v4, x/net replaces); STRICT=1 exits non-zero on drift
```

> [!NOTE]
> **Upgrade note (volume ownership):** `/data` and `/config` are now writable by UID 1337 so ACME state persists. Existing `caddy_data` / `caddy_config` volumes created by older images keep root ownership; recreate them or run `chown -R 1337:1337` on them.

On a `v*` tag, `docker-build-scan-sign.yml` publishes in this order: push the multi-arch image by digest only (no tag), Trivy gate (CRITICAL/HIGH) on the pushed digest, SBOM, Cosign sign, attestation and SLSA provenance, `cosign verify` and `verify-attestation`, and only then the release tag is applied to that verified digest.

#### Suite Coverage Matrix (122 Tests)

| Suite Domain | Tests | Focus & Attack Vectors Covered |
|---|:---:|---|
| **`00-baseline`** | 12 | Container health, clean GET/POST, and false-positive immunity against complex JSON, GraphQL, UTF-8 Spanish accents, Markdown, JWT Bearer tokens, and UUIDs. |
| **`01-evasion`** | 6 | Anti-evasion against double URL encoding, fullwidth unicode scripts, header-based payload splitting, and body obfuscation. |
| **`02-hardening`** | 10 | Perimeter defense-in-depth: native blocking of `.env`, `.git`, `.aws/credentials`, `.docker/config.json`, `.htpasswd`, `.sql` dumps, `.bak`, and `.conf` (active even in `DetectionOnly` mode). Automated verification of `Server` and `X-Powered-By` banner suppression + required security headers (`Permissions-Policy`, HSTS, CSP/Cross-Domain). |
| **`crs/911-method`** | 4 | HTTP method enforcement (blocks TRACE, CONNECT, WebDAV arbitrary methods). |
| **`crs/913-scanner`** | 6 | Security scanner detection (Nikto, sqlmap, Havij, Acunetix, Arachni). |
| **`crs/920-protocol`** | 6 | HTTP protocol enforcement (missing Host, missing Accept, Range anomalies, URL limits). |
| **`crs/921-attack-proto`** | 4 | Protocol-level attacks (HTTP Request Smuggling, response splitting, CRLF). |
| **`crs/922-multipart`** | 4 | Multipart form/file upload validation (boundary evasion, header corruption). |
| **`crs/930-attack-lfi`** | 8 | Local File Inclusion (dot-dot-slash traversal, absolute path probes, OS files). |
| **`crs/931-attack-rfi`** | 4 | Remote File Inclusion (PHP wrappers, data://, SMB UNC paths, off-site inclusions). |
| **`crs/932-attack-rce`** | 10 | Remote Code Execution & Unix/Windows shell injection (pipes, command chaining, backticks). |
| **`crs/933-attack-php`** | 6 | PHP injection attacks (php://input, `system()`, `eval()`, open tags). |
| **`crs/934-attack-generic`** | 10 | Application generic attacks: Cloud metadata SSRF (AWS IMDSv1, GCP, Kube API), Prototype Pollution (`__proto__`, `constructor.prototype`), SSTI (`{{...}}`), and Node.js/JS execution (`require('child_process')`, `eval()`, `fs.readFileSync()`, ReDoS). |
| **`crs/941-attack-xss`** | 10 | Cross-Site Scripting (HTML tags, SVG vectors, event handlers, JavaScript URIs). |
| **`crs/942-attack-sqli`** | 12 | SQL Injection (tautologies, UNION SELECT, blind boolean/sleep, comment syntax, MSSQL xp_cmdshell). |
| **`crs/943-session-fix`** | 4 | Session fixation (session ID in URL parameters, Set-Cookie manipulation). |
| **`crs/944-attack-java`** | 6 | Java attacks (Log4Shell JNDI injection, Remote Method Invocation, serialized payloads). |

---

## 📈 Monitoring & Observability

### Log Structure
```json
{
  "level": "info",
  "ts": 1678901234.567,
  "logger": "http.log.access",
  "msg": "handled request",
  "request": {
    "method": "GET",
    "uri": "/test",
    "proto": "HTTP/2",
    "remote_ip": "192.168.1.100"
  },
  "waf_action": "detected",
  "waf_rule_id": "941100"
}
```

### WAF Metrics to Monitor
The Caddy admin endpoint (`:2019/metrics`) exposes real Prometheus metrics:

- `caddy_http_requests_total` - Total requests (labels: server, handler, method)
- `caddy_http_request_duration_seconds` - Request latency histogram (labels include `code`)
- `caddy_http_requests_in_flight` - Concurrent requests gauge
- `caddy_reverse_proxy_upstreams_healthy` - Backend upstream health (0/1)
- `caddy_config_last_reload_successful` - Config reload status

> **Note:** coraza-caddy (up to v2.6.1) does not export `coraza_waf_*` metrics
> (upstream limitation tracked in [coraza-caddy#82](https://github.com/corazawaf/coraza-caddy/issues/82)).
> WAF rule IDs and decisions are available in the JSON audit log on stdout, not on `/metrics`.

---

## 📊 Observability (metrics + dashboards)

Dual-backend observability: the same `metrics/prometheus.yml` scrape config
works with **both** VictoriaMetrics and Prometheus (identical Prometheus
exposition format), so Caddy's `/metrics` output needs no changes. Pick one
profile:

```bash
# VictoriaMetrics + Grafana (Grafana on http://localhost:3000)
docker compose --profile observability-vm up -d

# Prometheus + Grafana (Grafana on http://localhost:3001)
docker compose --profile observability-prom up -d
```

Profile services are **not** started by plain `docker compose up` - default
behavior is unchanged. Grafana is bound to loopback only (127.0.0.1), with
anonymous read access so the dashboard opens without login
(admin UI user: `GRAFANA_ADMIN_USER`, default `admin`). `GRAFANA_ADMIN_PASSWORD`
is **required** for the observability profiles: Grafana refuses to start without it (no default password).

### How it works

- `metrics/prometheus.yml` - single canonical scrape config, mounted read-only:
  VictoriaMetrics consumes it via `-promscrape.config`, Prometheus via
  `--config.file`. Targets the internal `caddy-waf:2019`.
- Caddyfile.example exposes the admin endpoint (`/metrics`) on `0.0.0.0:2019` and
  enables `caddy_http_*` metric collection.
- Each profile provisions its own Grafana datasource (VictoriaMetrics or
  Prometheus) pointing at the backend, and loads the same dashboard
  (`grafana/dashboards/caddy-waf.json`): request rate, status codes, p95
  latency, in-flight requests, backend health, throughput, request errors, plus
  a WAF mode note.

### Security

Port `2019` (Caddy admin API) is **never published to the host** - the admin
API can accept config POSTs, so it stays strictly inside the internal Docker
network. Scraping happens over the `caddy-network` bridge only. Backends
(VictoriaMetrics:8428, Prometheus:9090) are also internal-only.

### Tear down

```bash
docker compose --profile observability-vm down -v
docker compose --profile observability-prom down -v
```

See [TUNING.md](TUNING.md#6-monitoring-and-alerts) for metric details.

---

## 🧭 Operations Documentation

Operational runbooks live in [`docs/`](docs/):

| Document | Purpose |
|----------|---------|
| [Deployment checklist](docs/deployment-checklist.md) | Step-by-step deploy, verify, and rollback for Docker Compose and systemd (bare-metal) |
| [Incident response](docs/incident-response.md) | Runbook for WAF false positives and generic incidents, with severity table |
| [SOC 2 mappings](docs/soc2-mappings.md) | Trust Services Criteria mapped to implemented controls, with file:line evidence and honest gaps |
| [SLSA compliance](docs/slsa-compliance.md) | Supply-chain level assessment of the build pipeline (current: L2, partial L3) |

---

## 🔒 Security

This project follows a coordinated disclosure policy.
If you discover a vulnerability, **do not open a public issue**.
See [SECURITY.md](./SECURITY.md) for:
- Supported versions
- Reporting instructions (GitHub Advisory + email)
- Response timelines (48h acknowledgment, 30-day fix target)
- Supply chain verification (Cosign + Trivy)

### Supported versions

| Version | Supported |
|---------|-----------|
| 3.7.x   | ✅ Yes (current) |
| 3.6.x   | ❌ No     |
| 3.5.x   | ❌ No     |
| 2.0.x   | ❌ No     |
| 1.0.x   | ❌ No     |

---

## 📋 Security Advisory

Security advisories and resolved CVEs are documented in [SECURITY.md](./SECURITY.md#resolved-cves).

---

## 📋 Changelog

See [CHANGELOG.md](./CHANGELOG.md) for the full version history.
The project follows [Keep a Changelog](https://keepachangelog.com/) and [Semantic Versioning](https://semver.org/).

| Version | Date | Highlights |
|---------|------|------------|
| [3.7.1](./CHANGELOG.md#371---2026-11-28) | 2026-11-28 | OWASP CRS v4.31.0, Caddy 2.11.9 runtime digest refresh, go-ftw v2.7.0, observability stack bumps |
| [3.7.0](./CHANGELOG.md#370---2026-11-16) | 2026-11-16 | Upgraded Caddy core to v2.11.9 (7 GHSAs mitigated), go-jose/v4 to v4.1.9, Go toolchain to 1.27.4 |
| [3.6.4](./CHANGELOG.md#364---2026-11-07) | 2026-11-07 | Upstream golang.org/x/net to v0.62.0 (mitigating CVE-2026-78661) |
| [3.6.3](./CHANGELOG.md#363---2026-11-04) | 2026-11-04 | Upstream go-jose/v4 to v4.1.8 (5 security advisories mitigated, ML-DSA support) |
| [3.6.2](./CHANGELOG.md#362---2026-10-28) | 2026-10-28 | Mitigated CVE-2026-116587 (go-jose v4.1.6), Go 1.27.3 toolchain, Trivy 0.76.1, go-ftw 2.6.2 |
| [3.6.1](./CHANGELOG.md#361---2026-10-11) | 2026-10-11 | Coraza WAF v3.8.1 (coraza-caddy v2.6.2, 6 GHSA advisories resolved), container kernel hardening asserts (`make test-kernel`) |
| [3.6.0](./CHANGELOG.md#360---2026-10-05) | 2026-10-05 | Caddy 2.11.7, OWASP CRS 4.30.0, OpenSSF Best Practices passing badge, CSP baseline, active rate limiting |
| [3.5.5](./CHANGELOG.md#355---2026-09-23) | 2026-09-23 | 122-test integration matrix (12 CRS families), granular test runners, native Caddy perimeter hardening & banner suppression, CI test gate |
| [3.5.4](./CHANGELOG.md#354---2026-09-21) | 2026-09-21 | Coraza WAF 2.6.1, grpc v1.83.2, CVE-2026-84304 & CVE-2026-84445 resolved, empty .trivyignore |
| [3.5.2](./CHANGELOG.md#352---2026-09-09) | 2026-09-09 | coraza-caddy v2.6.0 (WebSocket+WAF fixes, grpc v1.82.1), digest-pinned base, CI/CD hardening |
| [3.4.0](./CHANGELOG.md#340---2026-08-24) | 2026-08-24 | OWASP CRS 4.29.0, Trivy v0.74.0, 20-case integration suite (OWASP Top 10 2025), Actions bumps |
| [3.3.2](./CHANGELOG.md#332---2026-08-14) | 2026-08-14 | WAF default active (DetectionOnly), dual-arch scanning, boot regression gate, systemd variant tracked |
| [3.3.1](./CHANGELOG.md#331---2026-08-11) | 2026-08-11 | HEALTHCHECK via admin /metrics (curl), resource limits (512m/1 CPU), JSON-file log rotation, version alignment |
| [3.3.0](./CHANGELOG.md#330---2026-08-11) | 2026-08-11 | Tool bumps (hadolint 2.15.1, go-ftw 2.5.0, Trivy v0.73.0), full apk upgrade, HEALTHCHECK JSON, version alignment |
| [3.0.0](./CHANGELOG.md#300---2026-07-01) | 2026-07-01 | Caddy 2.11.4 upgrade, Official upstream plugins, CVE fixes, security headers plugin |
| [2.0.0](./CHANGELOG.md#200---2026-03-14) | 2026-03-14 | Security hardening, systemd, OCI labels, CI updates |
| [1.0.0](./CHANGELOG.md#100---2026-02-09) | 2026-02-09 | Initial release with Coraza WAF + OWASP CRS |

---

## 🤝 Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](./CONTRIBUTING.md) before opening a pull request.
This project follows [Conventional Commits](https://www.conventionalcommits.org/) and the Developmi engineering standard.

### Quick links
- **Report a bug or request a feature:** [GitHub Issues](https://github.com/developmi/caddy-waf/issues)
- **Advanced configuration:** [TUNING.md](TUNING.md)
- **Roadmap:** [ROADMAP.md](ROADMAP.md)

### Consulting & Engineering Support
Developmi is an independent security engineering practice by Miguel Lozano (not a company). For architecture reviews, custom configurations, or specialized consulting:
- **Website:** [developmi.com](https://developmi.com)
- **Email:** miguel@developmi.com
- **GitHub:** [developmi](https://github.com/developmi)

---

## 📄 License

Copyright © 2026 Miguel Lozano | Developmi. Licensed under the [MIT License](./LICENSE).

## 🙏 Acknowledgments

- [Caddy Server](https://caddyserver.com) - Amazing web server with automatic HTTPS
- [Coraza WAF](https://coraza.io) - Open-source OWASP Coraza WAF engine
- [OWASP Core Rule Set](https://coreruleset.org) - Industry-standard protection rules
- [Developmi](https://developmi.com) - DevOps & Security consulting

---

## 🤝 Contact & Support

**Maintained by:** Miguel Lozano | Developmi

- **Role:** Infrastructure & DevSecOps Consultant
- **Philosophy:** _Security is not a feature; it is the baseline._
- **Website:** [developmi.com](https://developmi.com)
- **GitHub:** [developmi](https://github.com/developmi)
- **LinkedIn:** [Miguel Lozano](https://www.linkedin.com/in/miguel-dev-ops)

---

© 2026 Miguel Lozano | Developmi. Licensed under the MIT License.
