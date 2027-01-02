# Changelog

All notable changes to this project will be documented in this file.
Format: [Keep a Changelog](https://keepachangelog.com/) · Versioning: [SemVer](https://semver.org/)

## [Unreleased]

### Added

- `docs/migration-guide.md`: moving production apps from a deprecated WAF.
- `Caddyfile.example` and `Caddyfile.systemd`: notes on underscore request headers, `X-Frame-Options`, and per-site rate limit zones; an `origin_pull_auth` snippet for Cloudflare Authenticated Origin Pulls; commented `virtual patch` and `exclusion` blocks in the `waf` snippet.
- Example 1 of `Caddyfile.example` now uses `SITE_ADDRESS` and `BACKEND_UPSTREAM`; the other examples are renumbered (static site is now Example 2 on `static.example.com`).

## [3.11.0] - 2027-01-02

### Upgrading from 3.10.0

Pulling the new image alone changes nothing: CrowdSec stays off and your Caddyfile behaves as before. The following only applies if you adopt the new `Caddyfile.example` or `metrics/prometheus.yml`:

1. Kubernetes (`deploy/kubernetes/base`): the metrics port of the Deployment, Service and NetworkPolicy is now `2020`; apply the manifests together with the new Caddyfile.
2. Update `Caddyfile.example`, `metrics/prometheus.yml` and `grafana/dashboards/caddy-waf.json` together. Metrics moved from `caddy-waf:2019` to `caddy-waf:2020`, and the dashboard now counts every server except the one named `metrics`.
3. The admin API is now on loopback. Anything that reached it over the Docker network (caddy-waf-ui, a remote `caddy reload`, your own scripts) needs `admin 0.0.0.0:2019` again; keep untrusted containers off that network.
4. If you have your own guards next to `handle` blocks, switch them to `error` and add `order error before handle`.

If you copied `Caddyfile.example` or `Caddyfile.systemd`, apply the same changes to your Caddyfile.

### Fixed

- `Caddyfile.example` and `Caddyfile.systemd` start with `ACME_EMAIL` empty or unset.
- The Kubernetes base probes and metrics Service follow the metrics port.
- The dashboard no longer counts scrape requests as site traffic.

### Security

- Guards now use `error` with `order error before handle`. The previous `respond` guard never ran for requests taken by a `handle` block (this was the case in the Kubernetes CI overlay).
- Security headers are now applied to error responses (WAF block, rate limit `429`, guard `403`, upstream `502`), which also stops them from sending `Server: Caddy`.
- The compose template keeps the admin API on loopback: any container on the network, including the backend, could read and replace the configuration. Metrics moved to `:2020`; update your `prometheus.yml` with your Caddyfile.
- The sensitive file guard now covers `.git/`, `.aws/`, `.docker/` and `.env` at any depth and suffixes such as `/app.conf/`.
- `Via` is removed from proxied responses.
- Rate limiting now keys on `{client_ip}` instead of `{remote_host}`, so that clients behind a trusted proxy no longer share one bucket.

### Added

- Documented trusted proxy block (Cloudflare) in both templates.
- CrowdSec bouncer (`hslatman/caddy-crowdsec-bouncer` `ec11037`, HTTP package) compiled into the image, off until configured, with `make test-crowdsec`. `kaptinlin/jsonschema` is held at `v0.4.6`, the version Coraza builds against.
- `make test-headers`: headers, client address and guard tests against the real image, part of `make test`.

## [3.10.0] - 2026-12-26

### Security

- Upgraded Coraza WAF engine from `v3.8.1` to `v3.9.0` (via `coraza-caddy v2.7.1` with `--replace github.com/corazawaf/coraza/v3@v3.9.0` and `coraza.conf v3.9.0`, SHA256-verified), fixing 18 upstream security advisories (1 High: `GHSA-3v33-7v5w-rmcf` XML request-body memory exhaustion crash; 17 Medium).
- Upgraded OWASP CRS from `v4.31.0` to `v4.32.0` (SHA256-verified), fixing 10 security advisories (PCRE ReDoS / match-limit issues and PHP/JSP upload filename bypasses) and splitting SQLi `exec ... xp_cmdshell` / `select ... user(` checks into rule `942570`.
- Bumped optional observability profile images in `docker-compose.yml`: `grafana/grafana` `13.4.0` -> `13.4.1` (7 CVEs fixed) and `victoriametrics/victoria-metrics` `v1.158.0` -> `v1.159.0` (Go `1.27.5` security bump).

### Added

- Integration test suite expanded from 122 to **127 tests** covering all new Coraza `v3.9.0` and OWASP CRS `v4.32.0` protections:
  - `920000-7`: multiple `Content-Type` headers (Coraza rule `200013` -> `400`).
  - `922000-5`: multipart `filename=` inside a quoted part `name` (Coraza rule `200016` -> `400`).
  - `922000-6`: multipart `filename*` with disallowed charset `ibm037` (Coraza rule `200007` -> `400`).
  - `933000-7`: PHP upload filename ending with NTFS ADS `::$DATA` (CRS `v4.32.0`, `GHSA-pp34-c549-grgj`, rules `933110`/`933220` -> `403`).
  - `942000-13`: SQLi `SELECT ... user()` enumeration (CRS `v4.32.0` new rule `942570` -> `403`); updated `942000-3` description from `942190` to `942570`.
- Added operational guidance comments on `SecAuditEngine RelevantOnly` in `Dockerfile` (default Caddyfile) and `Caddyfile.example`: in Coraza `v3.9.0`, `RelevantOnly` audits every transaction matched by a `log`/`auditlog` rule. Keeping complete audit records remains essential for investigation and tuning; evaluate log rotation and pruning policies rigorously per WAF use case.

### Changed

- Updated `tools/versions.mk` with official SHA256-verified bumps (`trivy 0.77.0`, `cosign 3.1.7`, `syft 1.58.0`, `go-ftw 2.8.0`, `hadolint 2.17.0`, `golangci-lint 2.16.0`, `uv 0.14.0`, `yq 4.55.1`, `kubectl 1.38.0`).
- Updated `deploy/kubernetes/base/deployment.yaml` to pin the signed `v3.10.0` multi-arch digest (`sha256:23ae701ff04ae23dc69939d4f549c8751ca35fc52a0b2f97915e994b6f1dbab2`).
- Bumped version references to `3.10.0` / `v3.10.0` across `Dockerfile`, `docker-compose.yml`, `.env.example`, `pyproject.toml`, `uv.lock`, `README.md`, `docs/deployment-checklist.md`, `AGENTS.md`, and `SECURITY.md`.

## [3.9.1] - 2026-12-20

### Security

- Rebuild with refreshed Alpine 3.24 packages (`APK_REFRESH`) to upgrade `busybox`, `busybox-binsh`, and `ssl_client` from `1.37.0-r34` to `1.37.0-r35+`, resolving `CVE-2026-124747` (HIGH) in the shipped image.
- Trivy: add scoped external base-image exceptions in `.trivyignore.base.yaml` for `CVE-2026-124747` and `CVE-2026-38754` (HIGH, Alpine `busybox`) across non-shipped external images (`caddy:2.11.9-builder`, `caddy:2.11.9`, `grafana/grafana:13.4.0`, `victoriametrics/victoria-metrics:v1.158.0`), expiring `2027-01-19`.

### Added

- `Caddyfile.example`: added `(upstream_resilience)` snippet (`dial_timeout 2s`, `response_header_timeout 30s`, `lb_try_duration 5s`, `lb_try_interval 250ms`, `fail_duration 30s`, `max_fails 1`) and applied it to the `api.example.com` and `ws.example.com` reverse-proxy examples.
- `TUNING.md`: added `Upstream failover` under Performance and Limits documenting the Lab 1 experiment 3b hang finding, `(upstream_resilience)` settings, ClusterIP vs. headless `dynamic a` in Kubernetes, and non-idempotent retry limits.
- `deploy/kubernetes/overlays/ci` and `tools/test-k8s.sh`: added a proxied `/whoami` route using `(upstream_resilience)` and a 30 s upstream failover chaos check during `whoami` pod force-deletion.

### Changed

- Kubernetes manifests now pin the signed v3.9.0 image by digest (to be updated to v3.9.1 digest after release publish).
- Bumped version references to `3.9.1` / `v3.9.1` across `Dockerfile`, `docker-compose.yml`, `.env.example`, `pyproject.toml`, `uv.lock`, `README.md`, `docs/deployment-checklist.md`, `AGENTS.md`, and `SECURITY.md`.

## [3.9.0] - 2026-12-16

### Security

- Mitigate `CVE-2026-97044` (`GO-2026-7051`) and `CVE-2026-97047` (`GO-2026-7052`) (HIGH, `golang.org/x/net`) by bumping the `golang.org/x/net` replacement from `v0.63.0` to `v0.65.0` in `xcaddy build`.
- Trivy: add scoped external base-image exceptions in `.trivyignore.base.yaml` for `CVE-2026-97044`, `CVE-2026-97047`, `CVE-2026-97048`, `CVE-2026-97049`, and `CVE-2026-97053` across external non-shipped images (expiry `2027-03-16`).

### Documentation

- `TUNING.md`: added `Response body inspection cost` under Performance and Limits with Lab 1 CPU/latency measurements, outbound rule trade-offs (CRS 950–959), and per-site `SecResponseBodyAccess Off` guidance.
- `TUNING.md` updated with repeated Lab 1 medians and corrected middle-ground guidance; `deploy/kubernetes/README.md` updated with Lab 1 source-IP verification and measured failure trade-off, both linked to [platform-labs Lab 1](https://github.com/Developmi/platform-labs/tree/main/labs/01-k3s-hardened).

### Added

- Kubernetes Kustomize manifests (`deploy/kubernetes/base/` and `deploy/kubernetes/overlays/ci/`) hardened for Pod Security Admission `restricted`, with default-deny NetworkPolicies, `PodDisruptionBudget`, `externalTrafficPolicy: Local`, and CI verification on `k3d`/`k3s` (`go-ftw` + 30s pod-deletion chaos check).
- Pinned Kubernetes tooling (`kubeconform` v0.8.0, `kube-linter` v0.8.3, `k3d` v5.9.0, `kubectl` v1.37.4) in `tools/versions.mk` and `tools/install.sh`, plus `lint-k8s`, `test-k8s`, and rendered-manifest scanning in `scan-config`.

## [3.8.0] - 2026-12-14

### Changed

- Publish job: the `apk upgrade` layer is cache-busted per run via a new build arg, so each release installs the Alpine patches published that day instead of a cached layer.
- Upgrade `coraza-caddy` plugin from `v2.6.2` to `v2.7.0` (exposes the interrupting rule in error messages and violation logs).
- Upgrade `GOTOOLCHAIN` from `go1.27.4` to `go1.27.5` and `golang.org/x/net` replace to `v0.63.0`.
- Upgrade observability Compose images: `victoriametrics/victoria-metrics` `v1.158.0`, `prom/prometheus` `v3.17.0`, and `grafana/grafana` `13.4.0`.
- Set OCI title, vendor and version labels explicitly (no longer inherited from the base image).
- systemd unit: added `RestrictAddressFamilies`, `ProtectProc`, `ProcSubset`, `ProtectClock` and `ProtectHostname` hardening directives.
- `AGENTS.md` drift fixed: lint command, test runner and Trivy ignore files.
- README: documented that the Caddy base image declares `EXPOSE 2019` and that compose never publishes it.

### Security

- Mitigate `CVE-2026-116591` (HIGH, `github.com/klauspost/compress`) by replacing `github.com/klauspost/compress` with `v1.21.0` in `xcaddy build`.
- Trivy: the `CVE-2026-124709` exception in `.trivyignore.base.yaml` no longer carries the `arch=x86_64` qualifier, so it matches on amd64 and arm64; added scoped external base-image exceptions for `CVE-2026-107494`, `CVE-2026-140044`, and `CVE-2026-116591`.

## [3.7.2] - 2026-12-01

### Upgrade notes

- `GRAFANA_ADMIN_PASSWORD` is now required to start the observability profiles (no `admin` default).
- Existing `caddy_data` / `caddy_config` volumes created by older images keep root ownership: recreate them or run `chown -R 1337:1337` on them.
- `make test-security` now requires `IMAGE=<ref>` (no auto-build); `make test` no longer runs lint or Trivy (use `make lint` and `make test-security IMAGE=<ref>`).
- The Cosign identity for v3.7.2 and later is `build.yml@refs/tags/v*`; releases up to v3.7.1 keep the `docker-build-scan-sign.yml` identity.

### Security

- **Release gate hardening**: the publish job now pushes the multi-arch image by digest only (no tag), Trivy-gates that exact digest (CRITICAL/HIGH, both platforms), generates the SBOM, signs and attests it, runs `cosign verify` / `verify-attestation` bound to this workflow's identity and the GitHub OIDC issuer, and only then applies the release tag with `docker buildx imagetools create`. A failure before the tag leaves an untagged digest in GHCR (unreachable by tag, accepted); the rollback step only fires once the tag exists.
- **Host-independent Trivy**: `tools/install.sh` no longer symlinks a host `trivy`; `tools/bin/trivy` is always the pinned, checksum-verified binary. `make doctor` now fails on any symlink in `tools/bin/` and when Trivy differs from the pin.
- **Trivy exceptions**: legacy `.trivyignore` migrated to `.trivyignore.yaml` (justification, owner, upstream URL, `expired_at` 2027-02-28); CI and `make test-security` pass `--ignorefile .trivyignore.yaml`. `TRIVY_EXCEPTION_MAX_DAYS` is 90.
- **`.dockerignore`**: secrets (`.env*`, `*.pem`, `*.key`, `*.p12`, `*.pfx`, SSH keys, `*.tfstate*`) now match at any depth; `tests/`, `graphify-out/` and `.codegraph/` are excluded from the build context.
- **Container hardening**: pin the demo backend (`traefik/whoami`) and observability images by digest; Grafana refuses to start without `GRAFANA_ADMIN_PASSWORD` (no `admin` default); harden example-app/Grafana/Prometheus/VictoriaMetrics (read_only, cap_drop ALL, no-new-privileges, pids_limit); add `pids_limit`/`nofile` ulimits to caddy-waf; make `/data` and `/config` writable by UID 1337 so ACME state persists (existing `caddy_data`/`caddy_config` volumes created by older images keep root ownership; recreate them or `chown -R 1337:1337`).
- **Supply chain**: drop `--ignore-unfixed` from Trivy CI gates; pin cosign, syft, yq and jq in `tools/` with SHA256; fix SECURITY.md cosign identity (tag-based) and add attestation verify examples; add `make check-upstream` and a go-jose v3 reachability analysis (`docs/reachability-cve-2026-116587.md`, accepted risk, expires 2027-02-28).

### Changed

- **CI consolidation**: workflows consolidated into `lint.yml`, `test.yml` and `build.yml` (`build.yml` publishes on tags only) and renamed from `test-waf.yml` / `docker-build-scan-sign.yml`; every CI check runs through Make targets; uv, cosign and syft are pinned and installed from `make tools`; SLSA provenance and tagged-reference verification added; untagged-digest rollback made safer; Dependabot gains grouped uv, Docker Compose and GitHub Actions updates.
- **Four-layer Trivy gate**: `make test-security IMAGE=<ref>` runs `scan-fs`, `scan-config`, `scan-base` (every external `FROM` and compose image) and `scan-image`, with per-arch SARIF (`SARIF=1`, written to `sarif/`).
- **Workflow identity**: the Cosign identity is now `build.yml@refs/tags/v*`; releases up to v3.7.1 keep the `docker-build-scan-sign.yml` identity.
- **Documentation standard**: documentation realigned to the Developmi README standard (section order, badges, Threat model, Rules, Tuning and Verification sections).
- **Dockerfile and `.env.example`**: drop fragile exact apk version pins; version strings aligned to v3.7.2.
- **Documentation**: README and CONTRIBUTING license line aligned with MIT (removed "All rights reserved"); badges now dynamic (Version, License, CI from `test.yml`), Maintainer badge removed, Docker badge links to the GHCR package; CRS family count corrected to 14; unbacked marketing claims (size, performance, Kubernetes) rewritten as verifiable facts; stale Caddy version reference removed; release gate and `make check` / `check-exceptions` / `check-dockerignore` / `release-ready` documented.
- **Digest-matched rollback**: the publish rollback deletes only the package version whose digest equals the run's pushed digest (paginated lookup), never a version matched by tag alone, so a failed re-run cannot remove a good release.
- **Single Trivy scan per architecture** in the `scan` job: one JSON report per platform, the SARIF is derived with `trivy convert` and the gate runs from the same JSON (same severities and flags as before). Trivy in CI bumped to v0.76.2 to match `tools/versions.mk`.
- **Non-shipped image exceptions**: dated exceptions (expire 2027-02-28) for the build image, demo backend and optional Grafana/Prometheus live in `.trivyignore.base.yaml`, are merged only by `make scan-base`, and are validated by `make check-exceptions` together with `.trivyignore.yaml`; the shipped image keeps only CVE-2026-116587. `sarif/` is git-ignored.
- **New Make targets**: `check`, `check-exceptions`, `check-dockerignore` and `release-ready` (`make release-ready IMAGE=<ref>`); `test-security` accepts `IMAGE=` and depends on `check-exceptions`.

### Fixed

- **Documentation drift**: TUNING.md (CRS 4.31.0, Coraza 3.8.1), SECURITY.md, the SOC 2 mapping and the SLSA assessment corrected to match the code and workflows.

## [3.7.1] - 2026-11-28

### Changed

- **OWASP CRS v4.31.0 Upgrade**: Upgraded OWASP Core Rule Set from `v4.30.0` to **v4.31.0** with verified SHA-256 checksum and updated OCI label (`waf.owasp-crs.version="4.31.0"`).
- **Caddy 2.11.9 Runtime Digest Refresh**: Updated `caddy:2.11.9` runtime base multi-arch digest to `sha256:4851e54a46b206517c574821bb5cc67f170d2156041e9fbc4c9193b45e84a75b` (absorbing Dependabot PR #68).
- **Development & Observability Tooling**: Upgraded `go-ftw` to **v2.7.0** with verified multi-architecture SHA-256 digests in `tools/versions.mk`, and bumped observability profile images in `docker-compose.yml` (`victoria-metrics:v1.157.0`, `prometheus:v3.16.0`, `grafana:13.3.2`).
- **Documentation & Version Alignment**: OCI `LABEL version` → **3.7.1** in `Dockerfile`, default compose image to `v3.7.1`, and synced stale references in `README.md`, `SECURITY.md`, `AGENTS.md`, and `.trivyignore`.

## [3.7.0] - 2026-11-16

### Security

- **Caddy v2.11.9 Upgrade**: Updated Caddy to **v2.11.9** (multi-arch digests: builder `sha256:29f98311e17e583811355fa62cc080f71d6f3aa19cf09a9e1494d30579f8bebf`, runtime `sha256:fc9cbc100585871d18d4e451cca7021785c90a7006087427ae5ceb3e4efe6424`), mitigating 7 security advisories (GHSA-r766-rf9f-588h, GHSA-f278-mgc7-46j3, GHSA-25cw-38mq-q7m6, GHSA-69hv-5jfc-mvmv, GHSA-jf74-f69g-hcj9, GHSA-8qx7-j2v2-x6q5, GHSA-q34h-28rj-5hjm).
- **Go 1.27.4 Toolchain Adoption**: Enforced `GOTOOLCHAIN=go1.27.4` in builder stage, mitigating CVE-2026-97054, CVE-2026-97043, CVE-2026-97042, and CVE-2026-97041.
- **go-jose v4.1.9 Upgrade**: Updated `github.com/go-jose/go-jose/v4` replacement to **v4.1.9** via `xcaddy build --replace`, fixing oversized RSA modulus and unsupported curve handling.

### Changed

- **Alpine Base Refresh & Package Pinning**: Updated pinned package versions to `wget=1.25.0-r3 tar=1.35-r5` to align with the Alpine 3.24 base in Caddy 2.11.9.
- **Development Tooling**: Upgraded Trivy to **0.76.2** with verified multi-architecture SHA-256 digests in `tools/versions.mk`.
- **CI Dependencies**: Updated GitHub Actions (`upload-sarif`, `login-action`) to latest pinned commit SHAs.
- **Version Alignment**: OCI `LABEL version` → **3.7.0** in `Dockerfile`, default compose image to `v3.7.0`.

## [3.6.4] - 2026-11-07

### Security

- **CVE-2026-78661 Mitigation (`golang.org/x/net`)**: Updated `golang.org/x/net` from `v0.61.0` to **v0.62.0** via `xcaddy build --replace`, eliminating a HIGH severity Denial of Service vulnerability in `golang.org/x/net/html` caused by crafted HTML input. Verified with Trivy (0 HIGH, 0 CRITICAL).

### Changed

- **Version Alignment**: OCI `LABEL version` → **3.6.4** in `Dockerfile`.

## [3.6.3] - 2026-11-04

### Security

- **Upstream Security Bump (`go-jose/v4`)**: Updated `github.com/go-jose/go-jose/v4` to **v4.1.8** via `xcaddy build --replace`, incorporating upstream fixes for 5 security advisories (GHSA-r39w-98wm-9pp6, GHSA-27pc-rm86-68pq, GHSA-p9j4-2j95-j4rv, GHSA-v6h2-qj3f-2h6v, GHSA-c67m-wr4h-2ccg) and adding ML-DSA support.

### Changed

- **Version Alignment**: OCI `LABEL version` → **3.6.3** in `Dockerfile`.

## [3.6.2] - 2026-10-28

### Security

- **CVE-2026-116587 Mitigation**: Replaced `github.com/go-jose/go-jose/v4` with patched release **v4.1.6** via `xcaddy build --replace`, eliminating DoS vulnerability when parsing JWKs containing RSA keys. Documented unpatched transitive `go-jose/v3` (v3.0.5) in `.trivyignore` and `SECURITY.md` (untrusted JWKs are not parsed in standard reverse-proxy operation).

### Changed

- **Go Toolchain**: Updated toolchain pin to `GOTOOLCHAIN=go1.27.3` in `Dockerfile`.
- **Development & Testing Tooling**: Upgraded Trivy to **0.76.1** and `go-ftw` to **2.6.2** with verified multi-architecture SHA-256 digests in `tools/versions.mk`.
- **CI Workflows**: Updated `aquasecurity/setup-trivy` step to `v0.76.1` in `.github/workflows/docker-build-scan-sign.yml`.
- **Version Alignment**: OCI `LABEL version` → **3.6.2** in `Dockerfile`.

## [3.6.1] - 2026-10-11

### Security

- **Coraza WAF Engine Upgrade**: Upgraded Coraza WAF upstream to **v3.8.1** via `coraza-caddy` plugin **v2.6.2** (resolving 6 active security advisories: `GHSA-6gcq-wc29-5xf2` [CVE-2026-107826], `GHSA-6r3q-mjv7-xr8m` [CVE-2026-41510], `GHSA-5gj4-9gm7-2fx2`, `GHSA-w253-m66g-rx24`, `GHSA-3wr7-993q-jrff`, `GHSA-g4qm-m288-5cp9` [CVE-2026-107835]).
- **Checksum Verification**: Verified `coraza.conf-recommended v3.8.1` against pinned SHA256 checksum (`372f7fde584115d9192d46023e9debd4cd59b62c30e9ca0eddc59bc1d1e63891`).
- **Binary CVE Mitigations (Go 1.27.2 & x/net)**: Compiled Caddy with `GOTOOLCHAIN=go1.27.2` and updated `golang.org/x/net` to `v0.61.0` in builder stage, eliminating 4 HIGH vulnerabilities (`CVE-2026-78667`, `CVE-2026-78669`, `CVE-2026-97031`) with 0 Trivy findings in `usr/bin/caddy`.

### Added

- **Trivy Container Security Gate**: Integrated Trivy v0.74.0+ into `tools/` with automatic host detection and fallback download, added dedicated `make test-security` target (failing builds on any HIGH/CRITICAL finding), and enforced as a required step in unified `make test` and `.github/workflows/test-waf.yml`.
- **Kernel Hardening & Runtime Asserts**: Added `tools/test-hardening.sh` and granular target `make test-kernel` to verify non-root UID 1337 execution, effective capability confinement (`CapEff: 0000000000000400` / `NET_BIND_SERVICE` only), read-only rootfs write rejection (`EROFS`), and tmpfs execution rejection (`noexec`).
- **CI Hardening Gate**: Integrated `make test-kernel` into `.github/workflows/test-waf.yml`.

### Changed

- **Dockerfile Layer Optimization**: Consolidated multi-stage `RUN` instructions in `Dockerfile` to eliminate intermediary layer overhead and resolve Hadolint DL3059 warnings.
- **Development Tooling**: Upgraded `go-ftw` to **2.6.1** and `golangci-lint` to **2.14.0** with verified multi-platform SHA256 checksums in `tools/versions.mk`.
- **Version Alignment**: OCI `LABEL version` → **3.6.1** in Dockerfile.

## [3.6.0] - 2026-10-05

### Added

- **OpenSSF Best Practices (Passing)**: Earned official OpenSSF CII Best Practices passing badge, certifying adherence to open source security, supply chain, and governance criteria.
- **Content Security Policy (CSP) Baseline**: Added standard OWASP CSP header (`default-src 'self'; object-src 'none'; base-uri 'self'; frame-ancestors 'none'; form-action 'self';`) to `(security_headers)` across all Caddyfile templates and Dockerfile default configuration, validated by CI live header tests.
- **Active Rate Limiting Architecture**: Integrated reusable `(rate_limiting)` snippet (`mholt/caddy-ratelimit`) with global directive ordering and live automated burst testing (verifying HTTP 429 Too Many Requests enforcement).
- **Hardening Coverage in All Templates**: Applied `(security_headers)`, `(rate_limiting)`, and `@sensitive_paths` matchers across all example site blocks in `Caddyfile.example` (static, PHP, WebSocket, and reverse proxy).

### Changed

- **Caddy Upgrade**: Upgraded base image from Caddy 2.11.4 to **2.11.7** (digest-pinned multi-arch index digests). Resolves `GHSA-6365-7ppr-5r92` (`forward_auth` + `reverse_proxy` routing issue). Incorporates Slowloris idle timeouts, request header limits (16 KiB), and fixes for HTTP/2 reverse proxy panics and RFC 10036 `Incremental` header.
- **OWASP CRS Upgrade**: Upgraded Core Rule Set from 4.29.0 to **4.30.0** with pinned SHA256 checksum verification (`a4bb3688ef6205b64471a9ccbf0d7b024eb8edf39b97c6f6c0006e7a948f8550`).
- **CI Dependencies**: Bumped `docker/setup-qemu-action` to v4.4.0, `docker/build-push-action` to v7.4.0, and `astral-sh/setup-uv` to v10.2.0.
- **Version Alignment**: OCI `LABEL version` → **3.6.0** in Dockerfile.

## [3.5.5] - 2026-09-23

### Added

- **OWASP CRS Integration Suite Expansion**: Reorganized tests into Screaming Architecture with **122 automated integration cases** covering 12 official OWASP CRS v4.29.0 rule families (`00-baseline/`, `01-evasion/`, `02-hardening/`, and `crs/` 911 through 944). Added deep attack inspection for Node.js RCE (`require('child_process')`, dynamic `eval()`, `fs.readFileSync()`, ReDoS), cloud metadata SSRF, template injection (SSTI), Prototype Pollution, and robust false-positive immunity against complex JSON, GraphQL, and UTF-8 payloads.
- **Granular Test Runners**: Added fast, targeted Makefile test commands (`make test-baseline`, `make test-evasion`, `make test-hardening`, `make test-crs`, `make test-suite SUITE=...`) running in milliseconds alongside unified `make test` (lint + 122 WAF integration tests + live security headers + bare-boot regression).
- **Automated Live Header Validation**: Added automated verification in `tools/test-integration.sh` guaranteeing that server tokens are stripped and all mandatory security policies are enforced on live endpoints.

### Changed

- **Native Caddy Perimeter Hardening**: Implemented `(security_headers)` snippet suppressing `Server: Caddy`, `X-Powered-By`, and `X-AspNet-Version` banners across `Caddyfile.example`, `deploy/systemd/Caddyfile.systemd`, `tests/Caddyfile.test`, and baked image `Dockerfile` (`Caddyfile.default`).
- **Strict Security Policies**: Enforced `Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=()` and `X-Permitted-Cross-Domain-Policies: none`.
- **Perimeter Defense-in-Depth**: Implemented native Caddy `@sensitive_paths` matcher returning `403 Forbidden` for `.git*`, `.env*`, `.aws*`, `.docker*`, `*.sql`, `*.htpasswd`, `*.bak`, `*.conf`, ensuring sensitive files are blocked even when the WAF is operating in `DetectionOnly` observation mode.
- **CI Supply Chain Release Gate**: Enforced mandatory `test` gate in `.github/workflows/docker-build-scan-sign.yml` requiring all 122 integration tests and bare-boot checks to pass green before Cosign signing and GHCR publication.

## [3.5.4] - 2026-09-21

### Changed

- **coraza-caddy**: upgraded from v2.6.0 to **v2.6.1** (`CORAZA_CADDY_REF`) - flush and hijack Unwrap fixes (#344); lifts `google.golang.org/grpc` to **v1.83.2**.
- **Security**: resolved `CVE-2026-84304` and `CVE-2026-84445` in the compiled binary; removed all suppressions from `.trivyignore`.
- **Version alignment**: OCI `LABEL version` → **3.5.4**, `LABEL waf.coraza.version` → **2.6.1**, Compose/env/docs aligned to **v3.5.4**.

## [3.5.2] - 2026-09-09

### Release note

- **v3.5.0 and v3.5.1 were never published**: their tags were burned before any image was pushed - v3.5.0 by a 20-minute CI job timeout (raised to 45m in #27), v3.5.1 by the Trivy gate revealing new advisory **CVE-2026-84445** (grpc v1.82.1) at scan time. The `protect-tags-v` ruleset prevents deleting or rewriting those tags, so this identical image content ships as **v3.5.2** with the new finding suppressed.

### Changed

- **coraza-caddy**: upgraded from v2.5.0 to **v2.6.0** (`CORAZA_CADDY_REF`) - WebSocket+WAF fixes (#262), client IP logging (#321), `tx_id_req_header` support (#248), WriteHeader handling (#330), HPACK docs (#329), grpc dependency lifted to v1.82.1 (#340). WAF engine coraza/v3 stays **v3.7.0** and OWASP CRS stays **v4.29.0** - engine, rule-set, and Caddyfile configuration unchanged.
- **Dockerfile**: base image stages digest-pinned to their multi-arch index digests (2.11.4 tag kept as comment for readability):
  - builder: `caddy:2.11.4-builder@sha256:b8f9c720f13f64c13dd42db28e8f38a3fab54c11fce4d93bda26d710c448dcfd`
  - final: `caddy:2.11.4@sha256:df7f1c2fb114453b951de51a98efc010db1655a92c2e86be6706714e2417a78d`
- **Version alignment**: OCI `LABEL version` → **3.5.2** and `LABEL waf.coraza.version` → **2.6.0**.
- **Security**: new pending advisory `CVE-2026-84445` (grpc v1.82.1, xDS DoS, not reachable) added to `.trivyignore` and SECURITY.md - two HIGH suppressions now tracked until Caddy ≥ 2.11.5.

### Known issues (waiting on Caddy ≥ 2.11.5)

- **grpc-lift confirmed, two HIGH pending**: coraza-caddy v2.6.0's go.mod lifts `google.golang.org/grpc` to **v1.82.1** (verified in the shipped binary). Trivy cleared `GHSA-hrxh-6v49-42gf`, `CVE-2026-56852`, `CVE-2026-46600`, and `CVE-2026-56854`; `.trivyignore`/SECURITY.md were pruned accordingly. `CVE-2026-84304` (fixed in v1.83.1) and `CVE-2026-84445` (fixed in v1.82.2/v1.83.2) remain pending HIGHs until a later coraza-caddy/Caddy base ships grpc ≥ v1.82.2.

## [3.4.0] - 2026-08-24

### Changed

- **OWASP CRS**: upgraded from 4.28.0 to **4.29.0** - anti-evasion improvements for rule 932 (backslash-prefix and quote evasion in shell commands), `stat` command detection at PL-2+, expanded web shell detection, and false-positive fixes (942190/942200/942390/953100; 930120 restores `node_modules` coverage; 932171 allows `json.` prefix). Tarball SHA256 pinned: `cedd55533de917b6e397352a67a31993da4c07816f1fefcc94eacf542fc86337`.
- **CI**: Trivy upgraded from v0.73.0 to **v0.74.0** (setup-trivy action remains SHA-pinned).
- **CI**: Actions bumps from dependabot PRs #11-#15 - `actions/checkout` 4.3.1→7.0.1, `actions/upload-artifact` 4.6.2→7.0.1, `docker/setup-buildx-action` 3.12.0→4.2.0, `sigstore/cosign-installer` bump, `actions/attest-build-provenance` bump.
- **Version alignment**: OCI `LABEL version`, Compose default image tag, `.env.example`, `pyproject.toml`/`uv.lock`, AGENTS.md, README.md, SECURITY.md, and bug report template aligned to **v3.4.0**.

### Added

- **Tests**: integration suite expanded from 4 to **20 go-ftw cases** covering OWASP Top 10 2025 - baseline (4) + OWASP CRS core (10: SQLi, XSS, MSSQL, RCE, PHP exec, RFI/SSRF, LFI, header injection, unicode XSS) + bypass (6: false-positive check, double-encoding, header-based payloads, POST JSON body, fullwidth XSS). Documented across AGENTS.md, ROADMAP.md, README.md, CONTRIBUTING.md, PR template, and incident-response runbook.
- **docs**: SECURITY.md documents 5 additional resolved advisories (CVE-2026-45135, CVE-2026-30852, CVE-2026-45692, CVE-2026-52846, GHSA-j8px-rmrx-76h9) plus a "Caddy advisories - not applicable" section; CVE-2026-27590 corrected to fixed-in 2.11.1; ROADMAP.md corrected Alpine 3.23 EOL (2027-11-01) and verified coraza version alignment (plugin v2.5.0 = engine v3.7.0).

### Known issues (waiting on Caddy ≥ 2.11.5)

- Unchanged from 3.3.2 - `CVE-2026-56852`, `GHSA-hrxh-6v49-42gf`, `CVE-2026-46600` (tracked in `.trivyignore`) and `GHSA-6365-7ppr-5r92` (Moderate, documented in SECURITY.md).

## [3.3.2] - 2026-08-14

### Added

- **Dockerfile**: WAF is now **active by default** in the baked config - `coraza_waf` runs first (`order coraza_waf first`), `SecRuleEngine DetectionOnly`, `SecAuditEngine RelevantOnly`, JSON audit log to `/data/logs/coraza-audit.log`, and a build-time grep gate fails the image if the WAF directives are missing.
- **Dockerfile**: `/data/logs` is created and owned by UID 1337 so Coraza can write the audit log at runtime (contract §7/D6).
- **CI**: dual-architecture Trivy scan (amd64 + arm64) with SARIF upload and CRITICAL/HIGH exit-code gate on both architectures.
- **Tests**: new bare-boot regression gate `make test-boot` (`tools/test-boot.sh`) - asserts the image starts healthy with the baked default config as UID 1337 (no mounts).
- **deploy/systemd**: tracked `Caddyfile.systemd` zero-trust variant (admin API bound to loopback only).
- **.env.example**: image pinned to `:v3.3.2` (no `:latest`); removed obsolete `CADDY_ADAPTER`.

### Fixed

- **Dockerfile**: baked default config could not boot as UID 1337 - `caddy validate` at build time (root) made Coraza create `/data/logs/coraza-audit.log` as root; the file is now re-chowned (`chown -R 1337:1337 /data/logs`) right after validation.
- **docs**: corrected `Caddyfile.systemd` admin citation in `docs/deployment-checklist.md` (lines 21-25).

### Changed

- **Version alignment**: OCI `LABEL version`, Compose default image tag, `.env.example`, `pyproject.toml`/`uv.lock`, AGENTS.md, README.md, SECURITY.md, and bug report template aligned to **v3.3.2**.
- **Known issues (waiting on Caddy ≥ 2.11.5)**: unchanged from 3.3.1 - `CVE-2026-56852`, `GHSA-hrxh-6v49-42gf`, `CVE-2026-46600` (tracked in `.trivyignore`) and `GHSA-6365-7ppr-5r92` (Moderate, documented in SECURITY.md).

## [3.3.1] - 2026-08-11

### Added

- **docker-compose.yml**: resource limits for `caddy-waf` (`mem_limit: 512m`, `cpus: 1.0`).
- **docker-compose.yml**: JSON-file log rotation (`max-size: 50m`, `max-file: 5`).

### Changed

- **Dockerfile**: HEALTHCHECK now checks the Caddy admin `/metrics` endpoint (`curl -fs http://127.0.0.1:2019/metrics`) instead of process-only `pgrep` - also detects hung processes and verifies the admin API responds. `curl` is used because busybox `wget` resolves `localhost` to `::1` and fails.
- **docker-compose.yml**: healthcheck mirrored to the same `/metrics` check (Compose healthcheck overrides the image's).
- **Version alignment**: OCI `LABEL version`, Compose default image tag, `pyproject.toml`/`uv.lock`, AGENTS.md, README.md, and SECURITY.md aligned to **v3.3.1**.

### Known issues (waiting on Caddy ≥ 2.11.5)

- **`CVE-2026-46600`** - golang.org/x/net v0.55.0 (embedded in the Caddy 2.11.4 binary), DoS via invalid DNS record parsing (`dns/dnsmessage`; fixed in x/net v0.56.0). Tracked in `.trivyignore` until a patched Caddy release exists (the finding was identified by the CI Trivy gate on 2026-08-14, after this release).
  - **Impact**: low for this deployment - DoS-class only; Caddy core and the `caddy-dns/cloudflare` module do not parse raw DNS wire messages here.
  - **Action**: remove the entry from `.trivyignore` and upgrade the base image to Caddy ≥ 2.11.5 as soon as it ships (also resolves `CVE-2026-56852` and `GHSA-hrxh-6v49-42gf`). Also tracked in SECURITY.md → Pending advisories.

## [3.3.0] - 2026-08-11

### Changed

- **hadolint**: upgraded from 2.14.0 to **2.15.1** (local tooling and `lint.yml`).
- **go-ftw**: upgraded from 2.4.0 to **2.5.0**.
- **Trivy**: upgraded from v0.72.0 to **v0.73.0** in CI (`setup-trivy` action remains SHA-pinned at v0.3.1).
- **Dockerfile**: widened `apk upgrade` from `c-ares curl libcurl` to **all packages** - pulls current Alpine 3.23 security fixes (openssl/libssl 3.5.7, curl 8.20.0, zlib 1.3.2, busybox, musl, ca-certificates) on every rebuild.
- **Dockerfile**: HEALTHCHECK converted to JSON form (`CMD ["pgrep", "caddy"]`) - required by hadolint 2.15.x rule DL3025.
- **Version alignment**: OCI `LABEL version`, Compose default image tag, `pyproject.toml`/`uv.lock`, AGENTS.md, README.md, and SECURITY.md aligned to **v3.3.0**.
- **AGENTS.md**: fixed stale notes (caddy-dns/cloudflare v0.2.4, real SHA256 checksums in Dockerfile, test suite documentation).

### Security

- **Full base-image package upgrade**: now covers OpenSSL/libssl and all Alpine 3.23 packages, not only curl/c-ares. Includes fixes for the June 2026 OpenSSL advisories and zlib CVE-2026-22184 (fixed in zlib 1.3.2-r0).

### Known issues (waiting on Caddy ≥ 2.11.5)

- **Two HIGH findings in the Caddy 2.11.4 binary**, tracked in `.trivyignore` until a patched Caddy release exists:
  - `CVE-2026-56852` - golang.org/x/text v0.37.0, DoS via invalid UTF-8 (fixed in x/text v0.39.0).
  - `GHSA-hrxh-6v49-42gf` - google.golang.org/grpc v1.81.0, xDS RBAC + HTTP/2 (fixed in grpc v1.82.1).
  - **Impact**: low for this deployment (DoS-class only, gRPC/xDS not used by Caddy core here; reverse-proxy only).
  - **Action**: remove both entries from `.trivyignore` and upgrade the base image to Caddy ≥ 2.11.5 as soon as it ships. Also tracked in SECURITY.md → Pending advisories.

## [3.2.1] - 2026-07-18

### Fixed

- **Trivy CI gate regression**: split the single combined command into two separate steps (SARIF upload + CRITICAL/HIGH exit-code gate). The combined command broke with trivy-action v0.70.0+.

## [3.2.0] - 2026-07-18

### Added

- **Lint workflow** (`.github/workflows/lint.yml`) - runs `yamllint`, `actionlint`, `hadolint`, and `zizmor` on PRs, main, and tags. All linters are blocking; failures prevent merge or release.

### Fixed

- **Trivy CI false positive**: scoped scan gate to vulnerability scanning only via `scanners: vuln`. Trivy v0.69.3+ enables secret scanning by default, which caused the pipeline to fail with exit code 1 even when no CRITICAL/HIGH vulnerabilities existed.

### Changed

- **aquasecurity/trivy-action**: upgraded from v0.35.0 to **v0.36.0**.
- **github/codeql-action/upload-sarif**: upgraded from v3 to **v4** (v3 deprecated December 2026).

## [3.1.0] - 2026-07-18

### Added

- Automated test suite with go-ftw (OWASP CRS framework). `make test` runs lint + WAF integration tests.
- Docker Compose test override (`docker-compose.test.yml`) - builds locally, runs on port 9090.
- `make doctor` now reports go-ftw version.

### Fixed

- Upgraded `c-ares`, `curl`, `libcurl` in base image (3 HIGH CVEs: CVE-2026-33630, CVE-2026-5773, CVE-2026-6276).

### Changed

- **caddy-dns/cloudflare**: upgraded from v0.2.3 to **v0.2.4** - fixes compatibility with Cloudflare API tokens using `cfut_` / `cfat_` prefix.
- Unified SECURITY.md (policy + resolved CVEs). Removed SECURITY_ADVISORY.md.
- Updated ROADMAP.md: moved completed items to ✅, added post-v3.0.0 priorities.
- Restricted CI workflow trigger: only `tags: [ 'v*' ]` for releases + PRs for validation.
- Updated README.md: removed broken SECURITY_ADVISORY references, aligned build-arg docs with Dockerfile defaults.
- Updated AGENTS.md: full CVEs list, removed legacy workflow refs, updated CI triggers.

## [3.0.0] - 2026-07-01

### Added

- **Caddy 2.11.4 upgrade** - resolves 9 CVEs including 2 CRITICAL (CVE-2026-27590, CVE-2026-27587) and CVE-2026-52845.
- **Coraza WAF v2.5.0** (from v2.2.0) - latest stable release.
- **OWASP CRS v4.28.0** (from v4.23.0) - latest rule set.
- **Coraza conf v3.7.0** (from v3.3.3) - latest recommended configuration.
- Cosign keyless signing and SBOM attestation (CycloneDX) in CI pipeline.
- Trivy vulnerability scanning with CRITICAL/HIGH severity gate.
- SLSA build provenance attestation via GitHub attest-build-provenance.
- Supply chain artifact entries in `.gitignore` and `.dockerignore`.
- Dev tooling: Makefile, uv, yamllint, zizmor, Go linters.
- Healthchecks at image level and compose level.
- Structured JSON logging configuration in Caddyfile templates.

### Changed

- **Dockerfile**:
  - Updated Caddy base image from `caddy:2.11` to `caddy:2.11.4`.
  - Updated Coraza WAF plugin from `v2.2.0` to `v2.5.0`.
  - Pinned Alpine package versions (`wget=1.25.0-r2`, `tar=1.35-r4`).
  - Updated Coraza configuration SHA256 checksum for v3.7.0.
  - Updated OWASP CRS SHA256 checksum for v4.28.0.
  - Fixed SHELL pipefail syntax (`-eo` → `-eo`).
- **docker-compose.yml**: User mapping, security options (no-new-privileges, cap_drop ALL), read_only rootfs, tmpfs, healthcheck.
- **Caddyfile.example**: Rewritten with production-ready examples (static site, reverse proxy, file server, PHP, WebSocket).
- **Caddyfile**: Enabled rate_limit plugin ordering and TLS protocol restrictions.
- **.env.example**: Added `CADDY_ADAPTER` with grouped category layout.
- **README.md**: Updated badges, versions, Cosign verification, and image reference to Developmi.
- **SECURITY.md**: Unified with SECURITY_ADVISORY.md. Updated supported versions (3.0.x only), added all 9 resolved CVEs, and expanded supply chain section.
- **ROADMAP.md**: Restructured with ✅ completed items from v3.0.0, current decisions, and pending priorities.
- **CONTRIBUTING.md**: Updated CI description for tag-based release workflow.
- Updated LICENSE copyright holder to `Miguel Lozano | Developmi`.
- Expanded `.gitignore` with Python/Node defensive entries and security/supply chain artifacts.
- All CI GitHub Actions pinned by commit SHA.
- Migrated from `Miguel-DevOps` organization to `Developmi` organization.

### Security

- **Caddy CVEs resolved** (via 2.11.4 upgrade):
  - CVE-2026-27590 - **9.1 CRITICAL** - RCE via FastCGI Unicode bypass
  - CVE-2026-27587 - **9.1 CRITICAL** - Path traversal via encoded URI
  - CVE-2026-27588 - **8.8 HIGH** - Host matcher case-sensitivity bypass
  - CVE-2026-30851 - **8.8 HIGH** - Auth bypass via request smuggling
  - CVE-2026-52845 - **8.1 HIGH** - forward_auth header injection via CGI underscore alias
  - CVE-2026-27586 - **7.5 HIGH** - TLS client auth fails open
  - CVE-2026-52844 - **7.5 HIGH** - Windows path bypass (N/A on Linux)
  - CVE-2026-27585 - **6.5 MEDIUM** - File matcher glob bypass
  - CVE-2026-27589 - **6.1 MEDIUM** - Admin no-cors request bypass
- **OWASP CRS not affected** (v4.28.0):
  - CVE-2026-21876 - **9.3 CRITICAL** - Fixed in CRS ≥ 4.22.0
  - CVE-2026-33691 - **6.8 MEDIUM** - Fixed in CRS ≥ 4.25.0

## [2.0.0] - 2026-03-14 - Made in deprecated repo

### Added

- Systemd service file for bare-metal deployments (`deploy/systemd/caddy-waf.service`).
- Example environment configuration file (`.env.example`).
- Security headers in Caddyfile.example: HSTS, X-Content-Type-Options, X-Frame-Options, Referrer-Policy.
- Structured JSON logging configuration in Caddyfile templates.
- TUNING.md with application-specific CRS exception guides (REST, GraphQL, Web apps).
- ROADMAP.md with planned supply chain, ratelimit fork, and compliance integrations.

### Changed

- **Dockerfile**: Pinned plugin versions via build args (Coraza WAF v2.2.0, caddy-ratelimit v0.1.0, caddy-dns/cloudflare v0.2.3).
- **Dockerfile**: SHA256 verification for OWASP CRS and Coraza configuration downloads.
- **Dockerfile**: Non-root execution with UID/GID 1337, read-only container, capability dropping, tmpfs hardening.
- **Dockerfile**: Multi-stage build with xcaddy builder and caddy:2.11 base images.
- **Dockerfile**: Caddy config validation step before final layer.
- **docker-compose.yml**: User mapping, security options (no-new-privileges, cap_drop ALL), read_only rootfs, tmpfs, healthcheck.
- **Caddyfile.example**: Rewritten with production-ready examples (static site, reverse proxy, file server, PHP, WebSocket).
- **Caddyfile**: Enabled rate_limit plugin ordering and TLS protocol restrictions.
- CI workflow updated for Ubuntu 24.04, multi-arch builds, and tag-based releases.
- Added container metadata labels (OCI standard).

### Fixed

- GitHub License badge link in README files.

## [1.0.0] - 2026-02-09 - Made in deprecated repo

### Added

- Initial release (Miguel-DevOps organization).
- Caddy 2.x with Coraza WAF and OWASP CRS v4.23.0.
- Dockerfile with Coraza WAF plugin integration.
- Docker Compose with example backend service.
- Basic Caddyfile configuration with DetectionOnly WAF mode.
- README.md and README.es.md with setup instructions.

<!-- Version links for Keep a Changelog -->
[Unreleased]: https://github.com/Developmi/caddy-waf/compare/v3.9.0...HEAD
[3.9.0]: https://github.com/Developmi/caddy-waf/compare/v3.8.0...v3.9.0
[3.8.0]: https://github.com/Developmi/caddy-waf/compare/v3.7.2...v3.8.0
[3.7.2]: https://github.com/Developmi/caddy-waf/compare/v3.7.1...v3.7.2
[3.7.1]: https://github.com/Developmi/caddy-waf/compare/v3.7.0...v3.7.1
[3.7.0]: https://github.com/Developmi/caddy-waf/compare/v3.6.4...v3.7.0
[3.6.4]: https://github.com/Developmi/caddy-waf/compare/v3.6.3...v3.6.4
[3.6.3]: https://github.com/Developmi/caddy-waf/compare/v3.6.2...v3.6.3
[3.6.2]: https://github.com/Developmi/caddy-waf/compare/v3.6.1...v3.6.2
[3.6.1]: https://github.com/Developmi/caddy-waf/compare/v3.6.0...v3.6.1
[3.6.0]: https://github.com/Developmi/caddy-waf/compare/v3.5.5...v3.6.0
[3.5.5]: https://github.com/Developmi/caddy-waf/compare/v3.5.4...v3.5.5
[3.5.4]: https://github.com/Developmi/caddy-waf/compare/v3.5.2...v3.5.4
[3.5.2]: https://github.com/Developmi/caddy-waf/compare/v3.4.0...v3.5.2
[3.4.0]: https://github.com/Developmi/caddy-waf/compare/v3.3.2...v3.4.0
[3.3.1]: https://github.com/Developmi/caddy-waf/compare/v3.3.0...v3.3.1
[3.3.2]: https://github.com/Developmi/caddy-waf/compare/v3.3.1...v3.3.2
[3.3.0]: https://github.com/Developmi/caddy-waf/compare/v3.2.1...v3.3.0
[3.2.1]: https://github.com/Developmi/caddy-waf/compare/v3.2.0...v3.2.1
[3.2.0]: https://github.com/Developmi/caddy-waf/compare/v3.1.0...v3.2.0
[3.1.0]: https://github.com/Developmi/caddy-waf/compare/v3.0.0...v3.1.0
[3.0.0]: https://github.com/Developmi/caddy-waf/compare/v2.0.0...v3.0.0
[2.0.0]: https://github.com/Miguel-DevOps/caddy-waf/compare/v1.0.0...v2.0.0
[1.0.0]: https://github.com/Miguel-DevOps/caddy-waf/releases/tag/v1.0.0
