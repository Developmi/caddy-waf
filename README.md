<div align="center">

<img src="assets/caddy-waf.png" alt="Caddy WAF logo" width="120"/>

# Caddy WAF | Developmi

_Caddy distribution with the Coraza WAF engine and OWASP CRS v4.32.0 for operators who place a web application behind a reverse proxy. It ships in DetectionOnly mode, has 127 integration test cases, and publishes Cosign-signed images._

[![Version](https://img.shields.io/github/v/tag/Developmi/caddy-waf?sort=semver&style=for-the-badge&label=Version)](https://github.com/Developmi/caddy-waf/tags)
[![Caddy](https://img.shields.io/badge/Caddy-2.11.9-1F88C0?style=for-the-badge&logo=caddy&logoColor=white)](https://caddyserver.com)
[![License](https://img.shields.io/github/license/Developmi/caddy-waf?style=for-the-badge)](LICENSE)
[![Status](https://img.shields.io/badge/Status-Production_Active-brightgreen?style=for-the-badge)](https://github.com/Developmi/caddy-waf/pkgs/container/caddy-waf)
[![CI](https://img.shields.io/github/actions/workflow/status/Developmi/caddy-waf/test.yml?branch=main&style=for-the-badge&logo=githubactions&logoColor=white&label=CI)](https://github.com/Developmi/caddy-waf/actions/workflows/test.yml)
[![Docker](https://img.shields.io/badge/Docker-Ready-2496ED?style=for-the-badge&logo=docker&logoColor=white)](https://github.com/Developmi/caddy-waf/pkgs/container/caddy-waf)
[![Supply Chain](https://img.shields.io/badge/Supply_Chain-Cosign_|_Trivy-4A90D9?style=for-the-badge)](https://github.com/Developmi/caddy-waf/actions)
[![OpenSSF Best Practices](https://img.shields.io/cii/level/15124?style=for-the-badge&label=OPENSSF%20BEST%20PRACTICES)](https://www.bestpractices.dev/projects/15124)

</div>

---

## Table of contents

- [Overview](#-overview)
- [Quick start](#-quick-start)
- [Architecture](#-architecture)
- [Threat model](#-threat-model)
- [Rules](#-rules)
- [Tuning](#-tuning)
- [Verification](#-verification)
- [Docker deployment](#-docker-deployment)
- [Configuration](#-configuration)
- [Tests](#-tests)
- [Security](#-security)
- [Changelog](#-changelog)
- [Contributing](#-contributing)
- [Acknowledgments](#-acknowledgments)
- [License](#-license)
- [Contact & support](#-contact--support)

---

## 🎯 Overview

**Problem:** A web application firewall in blocking mode rejects legitimate requests (false positives) until its rules are tuned to the application's own traffic. Enabling it directly on production traffic therefore risks disrupting users.

**Approach:** This project packages Caddy (automatic TLS) with the Coraza WAF engine and the OWASP Core Rule Set into a single hardened container. The WAF defaults to **DetectionOnly mode**: matches are logged, not blocked, so you can baseline legitimate traffic and tune exclusions during an observation window before enforcing. The image ships OWASP CRS v4.32.0, which covers SQL injection, XSS, command injection, and other OWASP Top 10 vectors across 14 rule families.

Since v3.0.0 the image is built with xcaddy on a current Caddy core (2.11.9, see the [Dockerfile](./Dockerfile)), with the upstream rate limiting and Cloudflare DNS plugins and Caddy's native security headers, so this project pins and patches the Caddy core, plugins and Go toolchain itself.

> [!NOTE]
> **Independent distribution:** This repository (`Developmi/caddy-waf`) is an independent open-source distribution built around OWASP Coraza WAF, OWASP CRS v4, and automated container hardening. It is unaffiliated with and distinct from other community projects with similar naming (such as `fabriziosalmi/caddy-waf`).

### ✨ Features

#### 🔒 Security
- **Non-root execution**: Runs as the `caddy` user (UID 1337)
- **Supply chain**: Pinned versions, SHA256 verification of the OWASP CRS tarball and `coraza.conf`, Cosign-signed images, SBOM attestations
- **Multi-stage builds**: The builder stage is separated from the runtime image; only the compiled binary and configuration are copied
- **Health monitoring**: Process-verification healthcheck at both image and compose level
- **Structured logging**: JSON logs for SIEM integration

#### 🛡️ WAF capabilities
- **Coraza WAF v3.9.0 (via coraza-caddy v2.7.1)**: Web application firewall engine (Go)
- **OWASP CRS v4.32.0**: Core Rule Set covering SQLi, XSS, RCE, and protocol violations across 14 rule families
- **DetectionOnly by default**: CRS matches are logged and not blocked during the initial rollout, which limits false-positive impact
- **Audit logging**: JSON audit logs written to stdout
- **Rate limiting**: Active rate limiting via `mholt/caddy-ratelimit` with a reusable snippet, verified by a burst test
- **Security headers and CSP**: Header injection through Caddy's native `header` directive (HSTS, nosniff, DENY, Permissions-Policy, Content Security Policy)

#### 🚀 Deployment
- **Alpine base**: Official `caddy` Alpine image pinned by digest
- **TLS**: Automatic Let's Encrypt certificates
- **Multi-architecture**: linux/amd64 and linux/arm64
- **Container runtimes**: Docker Compose, standalone Docker, and Kubernetes (Kustomize, tested on k3s in CI)
- **Bare metal**: A systemd service file is included for non-containerized deployments

---

## ⚡ Quick start

### Prerequisites

- Docker 24.x+ and Docker Compose v2.x+
- `make` and [`uv`](https://docs.astral.sh/uv/), only for the `make` targets (`make tools` installs the pinned test tools)

### One command

```bash
make test   # 127 WAF integration tests + header, guard and CrowdSec tests + bare-boot + kernel asserts (no lint, no Trivy)
```

### Step by step

```bash
# 1. Pull the image
docker pull ghcr.io/developmi/caddy-waf:v3.11.0

# 2. Create the environment file (edit domain, backend and image values)
cp .env.example .env

# 3. Create the runtime Caddyfile from the template (edit domain and upstreams)
cp Caddyfile.example Caddyfile

# 4. Start the stack
docker compose up -d
```

To build your own distribution instead of pulling the published image:

```bash
docker build -t your-registry/your-caddy-waf:custom \
  --build-arg CORAZA_CADDY_REF=v2.7.1 \
  --build-arg CADDY_RATELIMIT_REF=5625512 \
  --build-arg CADDY_DNS_CLOUDFLARE_REF=v0.2.4 \
  --build-arg CADDY_CROWDSEC_REF=ec11037 \
  .
```

Then set `CADDY_WAF_IMAGE=your-registry/your-caddy-waf:custom` in `.env`.

Minimal Caddyfile:

```caddyfile
{
    order coraza_waf first
}

yourdomain.com {
    respond "Caddy with Coraza WAF is running" 200
}
```

---

## 🏗️ Architecture

```text
caddy-waf/
├── assets/
│   └── caddy-waf.png            # Logo
├── deploy/
│   └── systemd/                 # caddy-waf.service and Caddyfile.systemd for bare metal
├── docs/                        # Runbooks and compliance mappings
│   ├── deployment-checklist.md
│   ├── incident-response.md
│   ├── reachability-cve-2026-116587.md
│   ├── slsa-compliance.md
│   └── soc2-mappings.md
├── grafana/
│   ├── dashboards/              # caddy-waf.json dashboard
│   └── provisioning/            # Datasources for VictoriaMetrics and Prometheus
├── metrics/
│   └── prometheus.yml           # Scrape config shared by both observability backends
├── tests/
│   ├── integration/             # go-ftw suites: 00-baseline, 01-evasion, 02-hardening, crs/
│   ├── Caddyfile.test           # Caddyfile used by the test stack
│   └── ftw.yml                  # go-ftw configuration
├── tools/                       # Pinned tool installer, versions.mk, test runner scripts
├── .github/
│   ├── workflows/               # lint.yml, test.yml, build.yml
│   └── dependabot.yml           # Docker, Docker Compose, GitHub Actions and uv updates
├── Caddyfile                    # Runtime config: untracked, copied from Caddyfile.example
├── Caddyfile.example            # Template with 6 deployment examples
├── Dockerfile                   # Multi-stage build with pinned plugins
├── docker-compose.yml           # Compose stack: read-only rootfs, cap_drop ALL, no-new-privileges
├── docker-compose.test.yml      # Override used by the test targets
├── .env.example                 # Environment variable template (3 groups)
├── Makefile                     # Test, lint and release-gate targets
├── TUNING.md                    # WAF tuning guide per application type
├── ROADMAP.md                   # Planned enhancements and compliance roadmap
├── CHANGELOG.md                 # Version history (Keep a Changelog)
├── CONTRIBUTING.md              # Contribution guidelines
├── SECURITY.md                  # Vulnerability disclosure policy
└── LICENSE                      # MIT License
```

### Data flow

```mermaid
flowchart LR
    Client[Client] -->|HTTPS :443| Caddy[Caddy v2.11.9]
    Caddy -->|WAF layer| Coraza[Coraza WAF v3.9.0 via coraza-caddy v2.7.1]
    Coraza -->|OWASP CRS v4.32.0| Rules[CRS v4 Rules]
    Coraza -->|Decision| Action{Allow?}
    Action -->|Yes| Backend[Upstream Backend]
    Action -->|No| Block[Block + Audit Log]
    Block -->|JSON| SIEM[SIEM / Log Aggregator]
    Caddy -->|Auto TLS| LE[Let's Encrypt]
```

---

## 🛡️ Threat model

**Protects against** (each class is covered by integration tests, see [Tests](#-tests)):

- OWASP CRS attack classes: SQL injection, XSS, local and remote file inclusion, remote code execution and shell injection, PHP injection, Java attacks (Log4Shell), session fixation, HTTP request smuggling and response splitting, multipart evasion, scanner user agents, and generic application attacks (cloud-metadata SSRF, prototype pollution, SSTI)
- Perimeter probes for `.env`, `.git`, `.aws/credentials`, `.docker/config.json`, `.htpasswd`, `.sql` dumps, `.bak` and `.conf` files, blocked natively by Caddy even in DetectionOnly mode
- Banner disclosure (`Server` and `X-Powered-By` are suppressed) and missing security headers
- Request flooding on routes that import the rate limiting snippet

**Does not protect against:**

- Attacks in DetectionOnly mode: CRS matches are logged, not blocked, until you set `SecRuleEngine On`
- Business-logic and authorization flaws inside the upstream application
- Direct access to the upstream backend that bypasses the proxy (restrict it at the network level)
- Exposure of the Caddy admin API: keep port `2019` unpublished (see [Network exposure](#network-exposure))
- Vulnerabilities in dependencies listed as pending in [SECURITY.md](./SECURITY.md#active--pending-advisories)

---

## 📜 Rules

- **Source:** [OWASP Core Rule Set](https://coreruleset.org), tarball from `coreruleset/coreruleset`, SHA256-verified at build time (see the [Dockerfile](./Dockerfile))
- **Version:** v4.32.0
- **Count:** 14 CRS rule families under test (911, 913, 920, 921, 922, 930, 931, 932, 933, 934, 941, 942, 943, 944); the per-family test matrix is in [Tests](#-tests)
- **Engine configuration:** `coraza.conf` from Coraza v3.9.0 (`coraza.conf-recommended`), SHA256-verified through the `CORAZA_CONF_SHA256` build argument
- **Custom or newer rules:** mount a directory over `/etc/caddy/owasp-crs` (see [Configuration](#-configuration)) or follow [TUNING.md](TUNING.md#7-updating-crs-rules-without-rebuilding)

---

## 🎛️ Tuning

The WAF starts in DetectionOnly mode.

> **Recommended rollout:** Keep `SecRuleEngine DetectionOnly` for a 7-14 day observation window. Review audit logs, tune CRS exclusions, then switch to `SecRuleEngine On` only after establishing a stable false-positive baseline.

Paranoia levels, anomaly thresholds, exclusions per application type (REST/JSON APIs, GraphQL, web applications, file uploads), and troubleshooting are documented in the [TUNING guide](TUNING.md). If users are blocked after enabling `On`, follow the [incident response runbook](docs/incident-response.md).

---

## ✅ Verification

```bash
# Check container health
docker ps --filter "name=caddy-waf"

# View logs
docker logs caddy-waf

# Request through the proxy
curl -I https://yourdomain.com
```

Scan the published image:

```bash
# Scan image with Trivy
docker run --rm aquasec/trivy image ghcr.io/developmi/caddy-waf:v3.11.0

# Scan with Docker Scout
docker scout quickview ghcr.io/developmi/caddy-waf:v3.11.0
```

Verify the image signature, SBOM attestation and build provenance with the commands in [Supply chain verification](#supply-chain-verification), and run the 127-case suite with `make test` (see [Tests](#-tests)).

---

## 🐳 Docker deployment

### Default compose stack

```bash
# Start with the example backend
cp .env.example .env
cp Caddyfile.example Caddyfile
docker compose up -d
```

### Build from source

```bash
docker build \
  --build-arg CORAZA_CADDY_REF=v2.7.1 \
  --build-arg CADDY_RATELIMIT_REF=5625512 \
  --build-arg CADDY_DNS_CLOUDFLARE_REF=v0.2.4 \
  --build-arg CADDY_CROWDSEC_REF=ec11037 \
  -t caddy-waf:custom .
```

### Systemd deployment (bare metal)

The unit runs on the **host network namespace**, so it uses the hardened
config `deploy/systemd/Caddyfile.systemd`: the admin API is bound to loopback
only (`admin localhost:2019`). Never use `0.0.0.0:2019` on a host network: the
admin API accepts config POSTs.

**Prerequisite:** caddy binary with Coraza and `/etc/caddy/coraza.conf` + `/etc/caddy/owasp-crs` installed on the host (see the pre-flight checklist in `docs/deployment-checklist.md`).

```bash
sudo cp deploy/systemd/caddy-waf.service /etc/systemd/system/
sudo useradd -r -s /usr/sbin/nologin caddy-waf
sudo install -D -o caddy-waf -g caddy-waf -m 0640 deploy/systemd/Caddyfile.systemd /etc/caddy/Caddyfile
sudo -u caddy-waf caddy validate --config /etc/caddy/Caddyfile
sudo systemctl daemon-reload
sudo systemctl enable --now caddy-waf
```

### Supply chain verification

Verify the image signature before pulling in production. Releases from v3.7.2 are signed by the `build.yml` workflow on the release tag:

```bash
cosign verify \
  --certificate-identity-regexp '^https://github\.com/Developmi/caddy-waf/\.github/workflows/build\.yml@refs/tags/v.*$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  ghcr.io/developmi/caddy-waf@sha256:<digest>
```

Releases up to v3.7.1 were signed by `docker-build-scan-sign.yml`; verify those with:

```bash
cosign verify \
  --certificate-identity-regexp '^https://github\.com/Developmi/caddy-waf/\.github/workflows/docker-build-scan-sign\.yml@refs/tags/v.*$' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  ghcr.io/developmi/caddy-waf@sha256:<digest>
```

The SBOM attestation (`cosign verify-attestation`) and build provenance (`gh attestation verify`) commands are in [SECURITY.md](./SECURITY.md#supply-chain).

On a `v*` tag, `build.yml` publishes in this order: push the multi-arch image by digest only (no tag), Trivy gate (CRITICAL/HIGH) on the pushed digest, SBOM, Cosign sign, attestation and SLSA provenance, `cosign verify` and `verify-attestation`, and only then the release tag is applied to that verified digest.

> **Tip:** Use immutable image digests (`@sha256:...`) instead of version tags in production for deterministic deployments.

### Upgrade notes

> [!NOTE]
> **Volume ownership:** `/data` and `/config` are now writable by UID 1337 so ACME state persists. Existing `caddy_data` / `caddy_config` volumes created by older images keep root ownership; recreate them or run `chown -R 1337:1337` on them.

> [!NOTE]
> **Grafana password:** `GRAFANA_ADMIN_PASSWORD` is required for the observability profiles. Grafana refuses to start without it (there is no default password).

### Monitoring

#### Log structure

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

#### WAF metrics to monitor

The metrics listener of `Caddyfile.example` (`:2020/metrics`) exposes real Prometheus metrics:

- `caddy_http_requests_total` - Total requests (labels: server, handler, method)
- `caddy_http_request_duration_seconds` - Request latency histogram (labels include `code`)
- `caddy_http_requests_in_flight` - Concurrent requests gauge
- `caddy_reverse_proxy_upstreams_healthy` - Backend upstream health (0/1)
- `caddy_config_last_reload_successful` - Config reload status

> **Note:** coraza-caddy (up to v2.6.1) does not export `coraza_waf_*` metrics
> (upstream limitation tracked in [coraza-caddy#82](https://github.com/corazawaf/coraza-caddy/issues/82)).
> WAF rule IDs and decisions are available in the JSON audit log on stdout, not on `/metrics`.

### 📊 Observability (metrics + dashboards)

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

#### How it works

- `metrics/prometheus.yml` - single canonical scrape config, mounted read-only:
  VictoriaMetrics consumes it via `-promscrape.config`, Prometheus via
  `--config.file`. Targets the internal `caddy-waf:2020`.
- Caddyfile.example serves `/metrics` on `:2020`, keeps the admin API on loopback and
  enables `caddy_http_*` metric collection.
- Each profile provisions its own Grafana datasource (VictoriaMetrics or
  Prometheus) pointing at the backend, and loads the same dashboard
  (`grafana/dashboards/caddy-waf.json`): request rate, status codes, p95
  latency, in-flight requests, backend health, throughput, request errors, plus
  a WAF mode note.

#### Network exposure

The admin API accepts config POSTs without authentication, so `Caddyfile.example`
binds it to loopback: an application on the same Docker network cannot reach it.
Scraping uses the metrics-only listener on `:2020`. Neither port is ever published to
the host. Bind the admin API to `0.0.0.0:2019` only for caddy-waf-ui, and then keep
untrusted containers off that network. Backends
(VictoriaMetrics:8428, Prometheus:9090) are also internal-only. The Caddy base image declares `EXPOSE 2019` and that declaration cannot be unset in a derived image, so `docker-compose.yml` never publishes port 2019 (the declaration alone exposes nothing on the host).

#### Tear down

```bash
docker compose --profile observability-vm down -v
docker compose --profile observability-prom down -v
```

See [TUNING.md](TUNING.md#6-monitoring-and-alerts) for metric details.

### 🧭 Operations documentation

Operational runbooks live in [`docs/`](docs/):

| Document | Purpose |
|----------|---------|
| [Deployment checklist](docs/deployment-checklist.md) | Step-by-step deploy, verify, and rollback for Docker Compose and systemd (bare-metal) |
| [Migration guide](docs/migration-guide.md) | Moving production apps from a deprecated WAF: before/after checklist, proxy and rate limit settings, detection-first rollout, post-cutover checks |
| [Incident response](docs/incident-response.md) | Runbook for WAF false positives and generic incidents, with severity table |
| [SOC 2 mappings](docs/soc2-mappings.md) | Trust Services Criteria mapped to implemented controls, with step and file evidence and documented gaps |
| [SLSA compliance](docs/slsa-compliance.md) | Supply-chain level assessment of the build pipeline (current: L2, partial L3) |

---

## 🔧 Configuration

### WAF modes

The WAF operates in three modes (configured in the Caddyfile):

1. **DetectionOnly** (default): Logs attacks without blocking; recommended for the initial deployment
2. **On**: Active protection; blocks malicious requests
3. **Off**: Disables the WAF completely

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

### Advanced configuration

For detailed WAF tuning, rule exceptions, and performance optimization, see the complete [TUNING guide](TUNING.md).

Project roadmap and planned security integrations are tracked in [ROADMAP.md](ROADMAP.md).

### Using custom OWASP CRS rules

Mount your custom rules directory:
```yaml
volumes:
  - ./custom-crs:/etc/caddy/owasp-crs
```

### Environment variables

| Variable | Default | Description |
|----------|---------|-------------|
| `CADDY_WAF_IMAGE` | `ghcr.io/developmi/caddy-waf:v3.11.0` | Caddy WAF image reference |
| `EXAMPLE_APP_IMAGE` | `traefik/whoami:v1.12.0@sha256:c4717a8d1f0134a7444e24f881160e033991f23027c6c5a9a3f8fd22e70d1d44` | Demo backend image |
| `SITE_ADDRESS` | `localhost` | Site address/server name used by Caddy |
| `BACKEND_UPSTREAM` | `example-app:80` | Reverse proxy backend upstream |
| `ACME_EMAIL` | (empty) | Email for Let's Encrypt certificates |
| `GRAFANA_ADMIN_PASSWORD` | (none) | Required only for the observability profiles; Grafana will not start without it |

### Plugins included

- `github.com/corazawaf/coraza-caddy/v2@v2.7.1` - Coraza WAF integration
- `github.com/mholt/caddy-ratelimit@v0.1.0` - Rate limiting

> **Note:** `caddy-ratelimit` development is active but releases are not tagged beyond `v0.1.0`. This image pins the module by commit SHA (`5625512`) to include post-tag fixes. See [Dockerfile](./Dockerfile) for the pinned reference.

- `github.com/caddy-dns/cloudflare@v0.2.4` - Cloudflare DNS for ACME challenges
- `github.com/hslatman/caddy-crowdsec-bouncer/http@ec11037` - CrowdSec decisions (off until configured)

> **Security headers** are handled via Caddy's native `header` directive - no external plugin needed.

---

## CrowdSec bouncer

The image includes [`hslatman/caddy-crowdsec-bouncer`](https://github.com/hslatman/caddy-crowdsec-bouncer) (Apache 2.0), which refuses the addresses your CrowdSec Local API has banned. It does nothing until you configure it. It matches `client_ip`, so it also works behind Cloudflare, where a firewall bouncer cannot block web visitors.

1. Create a key: `cscli bouncers add caddy-waf`.
2. Set `CROWDSEC_LAPI_URL` and `CROWDSEC_API_KEY` (with Docker Compose, in `.env`). With the block enabled and either one empty, Caddy does not start.
3. In your `Caddyfile` (your copy of `Caddyfile.example`, the file Compose mounts), uncomment the `crowdsec` block in the global options, and the `trusted proxy` block if a proxy is in front.
4. Add `crowdsec` as a line in every site to protect.

```caddyfile
{
    order coraza_waf first
    order crowdsec first          # declared last, so it runs before the WAF
    crowdsec {
        api_url {$CROWDSEC_LAPI_URL}
        api_key {env.CROWDSEC_API_KEY}
        enable_caddy_error        # blocked responses get your security headers
    }
}

example.com {
    crowdsec
    import waf
    # ...
}
```

To read the key from a file (for example a Docker secret), use `api_key {file./run/secrets/crowdsec_api_key}`.

Behaviour to know before you rely on it:

| Situation | What happens to traffic |
| --- | --- |
| CrowdSec unreachable when Caddy starts | Caddy starts and **allows everything** until the first pull succeeds (a warning is logged). Retries back off up to 2 minutes. |
| CrowdSec stops while Caddy runs | The last list stays in force. New bans do not arrive, and **bans do not expire or get removed** until CrowdSec is back. |
| A new or removed decision | Applies after the next pull (`ticker_interval`, 60s by default). |
| Open websockets | A ban applies to new requests; established connections are not closed. |
| Caddy reload or restart | The list is pulled again; requests are allowed until it arrives. |

**Lifting a ban while CrowdSec is down.** `cscli decisions delete` needs CrowdSec running, and Caddy keeps its last list. Bring CrowdSec back if you can. Otherwise restart Caddy (`docker compose restart caddy-waf`): it starts with an empty list, so **every** ban is lifted until CrowdSec answers again.

**Do not use `enable_hard_fails` to fail closed.** It does not only refuse to start: any later CrowdSec error terminates the running Caddy process, and every site goes down with it.

- An IPv4-mapped address (`::ffff:203.0.113.7`) does not match an IPv4 ban. Only a trusted proxy can send that form.
- With 15,000 banned addresses, memory grew by about 6 MiB and no latency difference was measurable.
- AppSec is not used: Coraza is the WAF. The module's AppSec and layer 4 code is compiled in by its HTTP package and stays inactive unless configured.

## Guards and handle blocks

Caddy does not run directives in the order you write them. `handle` runs before `abort`, `respond` and `error`, and a request taken by a `handle` block never reaches them. A guard such as `respond @sensitive_paths 403` therefore stops working, with no warning, once you add `handle` blocks (for example to route a websocket or an API).

Write guards with `error`, and order it before `handle` in the global options:

```caddyfile
{
    order error before handle
}

example.com {
    @sensitive_paths path /.git* /.env*
    error @sensitive_paths 403

    handle /ws* {
        reverse_proxy app:8080
    }
    handle {
        reverse_proxy app:80
    }
}
```

The same applies to any access guard of your own (for example an address allow list): use `error` for it. `handle_errors` then adds the security headers to the blocked response. If you add your own `handle_errors`, place it after `import security_headers`. A block with status codes (`handle_errors 404 { ... }`) replaces the one from the snippet, so add `import security_header_fields` inside it. Import `security_headers` at site level, not inside `handle` or `route`.

## Client address behind a proxy

Without `trusted_proxies`, `client_ip` is the address that connects to Caddy and forwarding headers are ignored. Behind Cloudflare that address is Cloudflare, so all visitors share one rate limit bucket and the WAF logs the proxy. Uncomment the `trusted proxy` block in your `Caddyfile`:

- `trusted_proxies static <ranges>`: only these peers may set the client address. Use your proxy's ranges, never a wider one.
- `trusted_proxies_strict`: reads `X-Forwarded-For` from the right, so a value the visitor prepended is not believed.
- `client_ip_headers CF-Connecting-IP X-Forwarded-For`: keep `CF-Connecting-IP` only behind Cloudflare. Another proxy passes a visitor's `CF-Connecting-IP` through unchanged.

Use `{client_ip}`, not `{remote_host}`, in rate limit keys.

## 🧪 Tests

### Integration tests (go-ftw and perimeter hardening)

The WAF and perimeter defenses are verified with the [go-ftw](https://github.com/coreruleset/go-ftw) framework and automated HTTP assertion gates across **127 automated integration tests** structured under Screaming Architecture:

```bash
# Functional suite (127 WAF tests + live security headers + bare-boot + kernel asserts; no lint, no Trivy)
make test

# Granular suites (faster feedback than the full run)
make test-headers    # Security headers on every response, client_ip behind a proxy, guards next to handle blocks
make test-crowdsec   # CrowdSec bouncer against a real Local API
make test-waf        # Runs all 127 integration tests + live security header verification
make test-baseline   # Runs 00-baseline (12 tests: clean traffic + false-positive resilience)
make test-evasion    # Runs 01-evasion (6 tests: double-encoding, fullwidth, bypass vectors)
make test-hardening  # Runs 02-hardening (10 tests: .env, .git, .aws, Docker, .sql, .bak + headers)
make test-crs        # Runs crs/ (94 tests across all 14 OWASP CRS v4.32.0 rule families)
make test-suite SUITE=crs/942-attack-sqli  # Target any specific family or subdirectory
make test-boot       # Runs bare-boot regression gate (proves baked container boots as UID 1337)
```

### Pre-push and release gates

```bash
make lint                           # yamllint, hadolint, actionlint, zizmor
make check                          # lint + check-exceptions + check-dockerignore (no containers started)
make check-exceptions               # validates .trivyignore.yaml (shipped image) and .trivyignore.base.yaml (non-shipped external images): justification, owner, URL, expiry <= 90 days
make check-dockerignore             # validates .dockerignore secret and context exclusions
make test-security IMAGE=<image>    # check-exceptions + four Trivy layers: scan-fs, scan-config, scan-base, scan-image (IMAGE required, no auto-build; SARIF=1 writes sarif/)
make release-ready IMAGE=<image>    # doctor + check + test-security against the given image (IMAGE required)
make check-upstream                 # read-only gh api report of PINNED vs LATEST (Caddy, CRS, coraza-caddy, cloudflare, ratelimit, go-jose v4, x/net replaces); STRICT=1 exits non-zero on drift
```

CI runs `lint.yml` (job `lint`) and `test.yml` (job `WAF integration tests`) on every pull request and on pushes to `main`; `build.yml` (job `Build and scan`) runs `make test-security` plus a per-arch `scan-image` on pull requests and pushes (SARIF upload on push only) and publishes on `v*` tags, after requiring green `lint` and `WAF integration tests` checks on the tagged commit.

### Suite coverage matrix (127 tests)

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

## 🔒 Security

This project follows a coordinated disclosure policy.
If you discover a vulnerability, **do not open a public issue**.
See [SECURITY.md](./SECURITY.md) for supported versions, reporting instructions, response timelines, supply chain verification, and the list of [resolved CVEs](./SECURITY.md#resolved-cves).

---

## 📋 Changelog

See [CHANGELOG.md](./CHANGELOG.md) for the full version history.
The project follows [Keep a Changelog](https://keepachangelog.com/) and [Semantic Versioning](https://semver.org/).

---

## 🤝 Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](./CONTRIBUTING.md) before opening a pull request.
This project follows [Conventional Commits](https://www.conventionalcommits.org/) and the Developmi engineering standard.

### Quick links
- **Report a bug or request a feature:** [GitHub Issues](https://github.com/Developmi/caddy-waf/issues)
- **Advanced configuration:** [TUNING.md](TUNING.md)
- **Roadmap:** [ROADMAP.md](ROADMAP.md)

---

## 🙏 Acknowledgments

- [Caddy Server](https://caddyserver.com) - Web server with automatic HTTPS
- [Coraza WAF](https://coraza.io) - Open-source OWASP Coraza WAF engine
- [OWASP Core Rule Set](https://coreruleset.org) - Rule set used for request inspection

---

## 📄 License

Copyright © 2026 Miguel Lozano | Developmi.
Licensed under the [MIT License](./LICENSE).

---

## 🤝 Contact & support

**Maintained by:** Miguel Lozano | Developmi

- **Role:** Infrastructure & DevSecOps Consultant
- **Website:** [developmi.com](https://developmi.com)
- **GitHub:** [Miguel Lozano](https://github.com/Miguel-DevOps)
- **LinkedIn:** [Miguel Lozano](https://www.linkedin.com/in/miguel-dev-ops)
