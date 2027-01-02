# SOC 2 control mappings

Mapping of SOC 2 Trust Services Criteria (TSC) categories to what caddy-waf
**actually implements**, with step, job or file evidence for every claim (named by file, job or step rather than line number, so the references do not drift). This is a
deployment-level mapping: the application behind the WAF has its own controls
and is not covered here.

Rows marked *documented elsewhere* or *not implemented* are honest gaps - the
project does not claim controls it does not have.

## CC6 - Security configuration & logical access

| Requirement | Implementation | Evidence |
|-------------|----------------|----------|
| Restrict access to systems and data | Container runs as non-root `1337:1337`, drops all capabilities except `NET_BIND_SERVICE`, `no-new-privileges`, read-only rootfs, tmpfs mounted `noexec` | docker-compose.yml, service `caddy-waf` (`user`, `cap_drop`, `cap_add`, `security_opt`, `read_only`, `tmpfs`) |
| Apply least privilege to the host process (bare-metal) | systemd unit runs as dedicated `caddy-waf` user with `AmbientCapabilities=CAP_NET_BIND_SERVICE` only, `NoNewPrivileges=true`, `ProtectSystem=strict`, `PrivateTmp`, syscall filtering | deploy/systemd/caddy-waf.service, `[Service]` section |
| Prevent unauthorized exposure of management interfaces | Caddy admin API (`:2019`) is bound to loopback and `/metrics` (`:2020`) stays on the internal Docker network - neither is published to the host; Grafana bound to loopback | Caddyfile.example, global options block (`admin`); docker-compose.yml, `ports` of services `caddy-waf` and Grafana |
| Secure configuration of security components | WAF defaults to `SecRuleEngine DetectionOnly` - new deployments observe before enforcing, reducing the blast radius of misconfiguration | Caddyfile.example, `(waf)` snippet (`SecRuleEngine DetectionOnly`) |

## CC7 - Monitoring, detection & incident response

| Requirement | Implementation | Evidence |
|-------------|----------------|----------|
| Detect anomalous activity | Structured JSON access + WAF audit logs to stdout (Coraza audit log carries `waf_rule_id` / decision); `caddy_http_*` Prometheus metrics on the admin endpoint | Caddyfile.example, `log` block and `(waf)` snippet (`SecAuditLog`); README, Monitoring & Observability |
| Collect and store metrics | Dual-backend observability (VictoriaMetrics or Prometheus) scraping the same `metrics/prometheus.yml`; Grafana dashboard with request rate, status codes, p95 latency, backend health | docker-compose.yml, profiles `observability-vm` and `observability-prom`; metrics/prometheus.yml; grafana/dashboards/caddy-waf.json |
| Monitor service health | Healthcheck probes the admin `/metrics` endpoint every 30s (process + API check) | docker-compose.yml, service `caddy-waf` `healthcheck` |
| Respond to identified incidents | Dedicated IR runbook for WAF false positives: triage, rule exclusion, DetectionOnly fallback, severity table | docs/incident-response.md |
| *Limitation - WAF-specific metrics* | coraza-caddy (up to v2.6.1) exports **no** `coraza_waf_*` metrics (upstream limitation tracked in coraza-caddy#82). WAF visibility comes from `caddy_http_*` series, the WAF-mode panel in the dashboard, and the JSON audit log. Tracked as an upstream-watch item | README, Monitoring & Observability (WAF metrics note) |

## CC8 - Change management

| Requirement | Implementation | Evidence |
|-------------|----------------|----------|
| Changes are authorized and tested before release | PRs to `main` run `lint.yml` (job `lint`: yamllint, hadolint, actionlint, zizmor) and `test.yml` (job `WAF integration tests`: `make test-waf`, 127 go-ftw cases across 14 CRS families, baseline, and hardening); `build.yml` (job `Build and scan`) gates CRITICAL/HIGH before push; the `protect-main` ruleset requires a pull request and passing status checks | `lint.yml`; `test.yml`; `build.yml`; Makefile; tests/integration/ |
| Releases are intentional and auditable | Pushes to the registry happen **only** on `v*` tags; multi-arch build, SBOM, Cosign keyless signature and attestation, SLSA provenance all tied to the tag event | `build.yml`: `on.push.tags` and job `publish` (steps from "Build and push multi-arch by digest (no tag)" to "Apply release tag to the verified digest"); the `protect-tags-v` ruleset protects `v*` tags |
| Dependencies are tracked and updated | Dependabot config for Docker, Docker Compose, GitHub Actions and uv | .github/dependabot.yml |
| Changes are documented | Deployment checklists per environment, tuning guide, changelog, this mapping | docs/deployment-checklist.md; TUNING.md; CHANGELOG.md |

## Supply chain integrity (supports CC6/CC8)

| Requirement | Implementation | Evidence |
|-------------|----------------|----------|
| Verify integrity of downloaded components | OWASP CRS v4.31.0 tarball and `coraza.conf` are SHA256-checked at build time (`CORAZA_CONF_SHA256` ARG) | Dockerfile, WAF SETUP layer |
| Pin the base image and system packages | Alpine base image pinned by digest; build-time `wget` and `tar` are not version-pinned (hadolint `DL3018` ignored) and are removed after the SHA256-verified downloads | Dockerfile, WAF SETUP layer (`apk add`) |
| Pin third-party actions | All GitHub Actions pinned by commit SHA with `# vX` comments | `build.yml`, `lint.yml`, `test.yml` (`uses:` lines) |
| Attest and sign artifacts | Cosign keyless signing (OIDC) + SBOM (CycloneDX) attestation + SLSA build provenance attached to every tagged release | `build.yml`: job `publish`, steps "Generate SBOM (CycloneDX JSON)" through "Verify signature and SBOM attestation (cosign verify)"; SECURITY.md, Supply chain |

## Not yet implemented / documented elsewhere

| Gap | Status |
|-----|--------|
| Formal access review process (user/role recertification) | **Not implemented** - single-maintainer project; no IAM surface |
| Backup / disaster recovery procedure for `caddy_data` volumes and `/var/lib/caddy-waf` | **Not implemented** - restore relies on re-issuance/backup you manage |
| Formal change approval beyond CI (second reviewer) | **Not implemented** - single maintainer |
| Audit log retention policy | **Partial** - json-file rotation 50m × 5 (docker-compose.yml, `logging` of service `caddy-waf`); forward logs to your SIEM for retention |
| WAF decision metrics on `/metrics` | **Not implemented** - upstream coraza-caddy limitation; see CC7 |
| Threat model document | **Documented elsewhere** - README Threat model section; controls, CVEs and disclosure in SECURITY.md, Resolved CVEs and Active & Pending advisories |
| Observability always-on | **Partial** - observability is an opt-in compose profile; enable in production |
