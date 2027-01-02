# Contributing to caddy-waf

Thank you for your interest in contributing. This project follows the Developmi engineering standard.

## Development setup

```bash
# Clone the repository
git clone https://github.com/Developmi/caddy-waf.git
cd caddy-waf

# Copy the environment template
cp .env.example .env

# Copy the Caddyfile template
cp Caddyfile.example Caddyfile
```

No additional dependencies are required - the project uses Docker and Docker Compose for all operations.

## Commit standard

This project uses [Conventional Commits](https://www.conventionalcommits.org/):

```
feat(service): add systemd service file for Caddy WAF
fix(docker): resolve layer cache invalidation in build step
docs: update README with Cosign verification instructions
chore(config): bump OWASP CRS to v4.31.0
```

Types: `feat` · `fix` · `docs` · `chore` · `refactor` · `perf` · `test` · `ci`

## Branch naming

```
feat/short-description
fix/issue-number-description
docs/update-readme
chore/bump-dependencies
ci/update-workflow
```

## Pull request process

1. Fork the repository and create your branch from `main`.
2. Make your changes, following the existing code style.
3. Test your changes locally with `docker compose up`.
4. Ensure any new environment variables are documented in `.env.example`.
5. Update documentation if your change affects public behavior.
6. Open a PR with a clear title following the commit standard.
7. CI runs the `lint.yml` and `test.yml` workflows on every pull request. Releases run `build.yml` on tag push (`v*`): it builds, scans, signs, and pushes to GHCR.
8. A maintainer will review within 5 business days.

## Reporting issues

Use [GitHub Issues](https://github.com/Developmi/caddy-waf/issues). Include:
- Steps to reproduce
- Expected vs. actual behavior
- Caddy version, Docker version, and platform (linux/amd64, linux/arm64)
- Relevant log output (JSON audit logs are especially helpful)

## Code of conduct

This project adheres to the [Contributor Covenant](https://www.contributor-covenant.org/version/2/1/code_of_conduct/).

## Testing

Before submitting a PR, run the full test suite:

```bash
make lint         # yamllint, hadolint, actionlint, zizmor
make test         # WAF integration + headers + CrowdSec + bare-boot + kernel asserts (no lint, no Trivy)
```

The WAF integration tests (`make test-waf`) start a test container with WAF in blocking mode, verify that CRS rules block SQLi, XSS, path traversal, RCE, RFI/SSRF, LFI, header injection and encoding-bypass payloads (122 automated integration cases across baseline, evasion, hardening, and 14 CRS families), and tear down automatically.

Fast checks that start no containers:

```bash
make check                        # lint + check-exceptions + check-dockerignore
make check-exceptions             # validates .trivyignore.yaml and .trivyignore.base.yaml (justification, owner, URL, expiry <= 90 days)
make check-dockerignore           # validates .dockerignore exclusions
make test-security IMAGE=<image> # four Trivy layers (fs, config, base images (this project's own image is skipped; `scan-image` gates it), final image); IMAGE required, no auto-build
make release-ready IMAGE=<image>  # doctor + check + test-security (maintainers, before tagging)
make check-upstream               # read-only PINNED vs LATEST drift report (needs gh); STRICT=1 fails on drift
```

Release tags are applied last: the `build.yml` workflow pushes by digest, gates the digest with Trivy, generates the SBOM, signs, attests and verifies with Cosign, and only then tags the verified digest.

Requires Docker and `make tools` to install `go-ftw` (the OWASP CRS testing framework).
