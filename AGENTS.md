# caddy-waf

## Stack
- **Type**: Docker infrastructure / deployment (no Go source code)
- **Base image**: Caddy 2.11.9 (Alpine-based)
- **WAF Engine**: Coraza WAF v3.9.0 (via coraza-caddy plugin v2.7.1 with `coraza/v3` replace)
- **Rule Set**: OWASP CRS 4.32.0
- **Additional plugins**: caddy-ratelimit (0.1.0, pinned 5625512), caddy-dns/cloudflare (0.2.4), caddy-crowdsec-bouncer/http (pinned ec11037)
- **Language**: Go (build-time only via xcaddy builder image)
- **Orchestration**: Docker Compose

## Commands
- **Run**: `docker compose up`
- **Test**: `make test` (WAF integration 127 tests + bare-boot + kernel asserts; no lint, no Trivy) | `make test-k8s` (ephemeral k3d/k3s + go-ftw + chaos) | `make lint` (`lint-k8s` included) | `make test-security IMAGE=<ref>` (check-exceptions + Trivy scan-fs/scan-config/scan-base/scan-image) | `make release-ready IMAGE=<ref>` | Granular: `make test-baseline`, `make test-evasion`, `make test-hardening`, `make test-crs`, `make test-boot`, `make test-kernel`
- **Build**: `docker build -t caddy-waf .`
- **Validate**: `docker compose config`
- **Lint/Format**: `make lint` (yamllint, actionlint, hadolint, zizmor, kubeconform, kube-linter)

## SDD Context
- **CodeGraph indexed**: yes
- **Graphify indexed**: yes (graphify-out/ present)
- **Testing framework**: go-ftw integration suite (tests/integration, run via `make test-waf` or `make test`; Trivy layers via `make test-security IMAGE=<ref>`)
- **Strict TDD**: disabled - test runner: go-ftw integration suite (`make test`)
- **Quality tools**: Trivy (container scanning) | Cosign (signing) | Syft (SBOM)

## Security Posture
- **License**: MIT - fully open source
- **Maintainer**: Miguel Lozano / Developmi
- **User**: Non-root caddy (UID 1337)
- **Hardening**: read_only rootfs, cap_drop ALL, no-new-privileges, tmpfs noexec
- **Supply chain**: Cosign keyless signing, Trivy CRITICAL/HIGH gate, SBOM attestations
- **SHA256 verification**: OWASP CRS tarball (v4.32.0) and coraza.conf (v3.9.0, via `CORAZA_CONF_SHA256` ARG) verified against pinned SHA256 checksums at build time
- **CVEs resolved**: CVE-2026-27590 (9.1), CVE-2026-27587 (9.1), CVE-2026-27588 (8.8), CVE-2026-30851 (8.8), CVE-2026-52845 (8.1), CVE-2026-27586 (7.5), CVE-2026-52844 (7.5), CVE-2026-27585 (6.5), CVE-2026-27589 (6.1)
- **Security validation rule**: always contrast the CURRENT date against registered security issues. Validate only OPEN/active advisories (`.trivyignore.yaml` entries for the shipped image, `.trivyignore.base.yaml` for non-shipped external images, SECURITY.md pending sections, base image and dependency versions) — never historical/closed ones unless the user asks. Re-check open advisories on every session and whenever upstream versions move (e.g., pending HIGHs awaiting a newer Caddy release).

## CI/CD
- **Workflow**: `build.yml` (job `Build and scan`) - `make test-security` + per-arch `scan-image` → sign → push (multi-arch amd64+arm64, tag-triggered only, release gated on full test + scan passing)
- **Workflow**: `test.yml` (job `WAF integration tests`) - functional gate: runs `make test-waf` (go-ftw, 127-case OWASP CRS & hardening suite + header check) and `make test-boot` on every PR and push to main
- **Workflow**: `lint.yml` (job `lint`) - yamllint, hadolint, actionlint, zizmor on every PR and push to main
- **Registry**: `ghcr.io/developmi/caddy-waf`
- **Triggers**: tags v* (releases) + PRs to main (validation)
- **Scan gate**: Trivy fails build on CRITICAL/HIGH via `make test-security IMAGE=<ref>` (unfixed findings are not ignored; shipped-image exceptions in `.trivyignore.yaml`, non-shipped images in `.trivyignore.base.yaml`)

## Conventions
- Commit style: Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`, `ci:`)
- Versioning: Semantic Versioning (v3.11.0 current)
- Branch naming: `feat/desc`, `fix/desc`, `docs/desc`, `chore/desc`, `ci/desc`
- go-ftw integration tests via `make test-waf` (127 tests across 14 CRS families, baseline, false positives, perimeter hardening) + live header validation (CSP, HSTS, no banners) + active rate limit burst test + bare-boot regression + kernel asserts (`make test-kernel`)
- WAF default: DetectionOnly (change to On after 7-14 day observation window)
- Observability profiles (not in default `up`): `docker compose --profile observability-vm up -d` (VictoriaMetrics + Grafana) | `--profile observability-prom up -d` (Prometheus + Grafana); both scrape the same metrics/prometheus.yml from caddy-waf:2020 — admin (2019, loopback) and metrics (2020) are never published

## Key Gotchas
- Caddyfile is runtime config mounted at `/etc/caddy/Caddyfile:ro`
- Environment variables drive site address and backend upstream
- Deployment modes: Docker Compose (default), systemd (bare-metal), Kubernetes (Kustomize base + CI overlay in `deploy/kubernetes/`; HPA/shared ACME planned)
- `caddy-ratelimit` pinned by commit SHA (no version tags beyond v0.1.0)
- `caddy-dns/cloudflare` v0.2.4 fixes Cloudflare API token format (`cfut_`) - DO NOT use < v0.2.3 with new tokens

## Pre-Resolved Context (auto-populated by orchestrator)
This section is populated by the orchestrator before launching sub-agents.
