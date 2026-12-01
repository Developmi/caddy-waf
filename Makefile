include tools/versions.mk

TOOLS := tools/bin
UV := uv run

.DEFAULT_GOAL := help

.PHONY: help
help:
	@echo ""
	@echo "Development Commands"
	@echo "===================="
	@echo ""
	@echo "Setup"
	@echo "-----"
	@echo "  make tools          Install development tools"
	@echo "  make reinstall      Reinstall development tools"
	@echo "  make doctor         Verify development environment"
	@echo ""
	@echo "Quality"
	@echo "-------"
	@echo "  make lint           Run all linters"
	@echo "  make lint-yaml      Lint YAML files"
	@echo "  make lint-actions   Lint GitHub Actions workflows"
	@echo "  make lint-docker    Lint Dockerfile"
	@echo "  make lint-security  Lint GitHub Actions security"
	@echo ""
	@echo "Testing"
	@echo "-------"
	@echo "  make test           Run all checks (lint + trivy scan + WAF integration + bare-boot + kernel)"
	@echo "  make test-security  Run Trivy container scan (fails on HIGH or CRITICAL findings)"
	@echo "  make test-waf       Run all WAF integration tests against live container"
	@echo "  make test-baseline  Run baseline & false-positives suite (00-baseline)"
	@echo "  make test-evasion   Run OWASP CRS evasion suite (01-evasion)"
	@echo "  make test-hardening Run perimeter hardening & header suite (02-hardening)"
	@echo "  make test-crs       Run all 12 OWASP CRS family suites (crs)"
	@echo "  make test-suite     Run specific test suite (e.g. SUITE=crs/942-attack-sqli)"
	@echo "  make test-boot      Run bare-boot regression test (baked default as UID 1337)"
	@echo "  make test-kernel    Run container kernel hardening asserts (UID 1337, CapEff, RO, noexec)"
	@echo "  make test-clean     Clean up leftover test containers"
	@echo ""
	@echo "Gates"
	@echo "-----"
	@echo "  make check               Pre-push gate (lint + check-exceptions + check-dockerignore; builds nothing)"
	@echo "  make check-exceptions    Validate .trivyignore.yaml (justification, owner, URL, expiry)"
	@echo "  make check-dockerignore  Fail if a secret-looking file would reach the build context"
	@echo "  make check-upstream      Report drift of Dockerfile pins vs latest upstream releases (read-only)"
	@echo "  make release-ready IMAGE=<ref>  Pre-release gate (doctor + check + test-security on IMAGE)"
	@echo ""

.PHONY: tools
tools:
	@ACTIONLINT_VERSION=$(ACTIONLINT_VERSION) \
	ACTIONLINT_SHA256_LINUX_AMD64=$(ACTIONLINT_SHA256_LINUX_AMD64) \
	ACTIONLINT_SHA256_LINUX_ARM64=$(ACTIONLINT_SHA256_LINUX_ARM64) \
	ACTIONLINT_SHA256_DARWIN_AMD64=$(ACTIONLINT_SHA256_DARWIN_AMD64) \
	ACTIONLINT_SHA256_DARWIN_ARM64=$(ACTIONLINT_SHA256_DARWIN_ARM64) \
	HADOLINT_VERSION=$(HADOLINT_VERSION) \
	HADOLINT_SHA256_LINUX_AMD64=$(HADOLINT_SHA256_LINUX_AMD64) \
	HADOLINT_SHA256_LINUX_ARM64=$(HADOLINT_SHA256_LINUX_ARM64) \
	HADOLINT_SHA256_DARWIN_AMD64=$(HADOLINT_SHA256_DARWIN_AMD64) \
	HADOLINT_SHA256_DARWIN_ARM64=$(HADOLINT_SHA256_DARWIN_ARM64) \
	GOLANGCI_VERSION=$(GOLANGCI_VERSION) \
	GOLANGCI_SHA256_LINUX_AMD64=$(GOLANGCI_SHA256_LINUX_AMD64) \
	GOLANGCI_SHA256_LINUX_ARM64=$(GOLANGCI_SHA256_LINUX_ARM64) \
	GOLANGCI_SHA256_DARWIN_AMD64=$(GOLANGCI_SHA256_DARWIN_AMD64) \
	GOLANGCI_SHA256_DARWIN_ARM64=$(GOLANGCI_SHA256_DARWIN_ARM64) \
	GOFTW_VERSION=$(GOFTW_VERSION) \
	GOFTW_SHA256_LINUX_AMD64=$(GOFTW_SHA256_LINUX_AMD64) \
	GOFTW_SHA256_LINUX_ARM64=$(GOFTW_SHA256_LINUX_ARM64) \
	GOFTW_SHA256_DARWIN_AMD64=$(GOFTW_SHA256_DARWIN_AMD64) \
	GOFTW_SHA256_DARWIN_ARM64=$(GOFTW_SHA256_DARWIN_ARM64) \
	TRIVY_VERSION=$(TRIVY_VERSION) \
	TRIVY_SHA256_LINUX_AMD64=$(TRIVY_SHA256_LINUX_AMD64) \
	TRIVY_SHA256_LINUX_ARM64=$(TRIVY_SHA256_LINUX_ARM64) \
	TRIVY_SHA256_DARWIN_AMD64=$(TRIVY_SHA256_DARWIN_AMD64) \
	TRIVY_SHA256_DARWIN_ARM64=$(TRIVY_SHA256_DARWIN_ARM64) \
	COSIGN_VERSION=$(COSIGN_VERSION) \
	COSIGN_SHA256_LINUX_AMD64=$(COSIGN_SHA256_LINUX_AMD64) \
	COSIGN_SHA256_LINUX_ARM64=$(COSIGN_SHA256_LINUX_ARM64) \
	COSIGN_SHA256_DARWIN_AMD64=$(COSIGN_SHA256_DARWIN_AMD64) \
	COSIGN_SHA256_DARWIN_ARM64=$(COSIGN_SHA256_DARWIN_ARM64) \
	SYFT_VERSION=$(SYFT_VERSION) \
	SYFT_SHA256_LINUX_AMD64=$(SYFT_SHA256_LINUX_AMD64) \
	SYFT_SHA256_LINUX_ARM64=$(SYFT_SHA256_LINUX_ARM64) \
	SYFT_SHA256_DARWIN_AMD64=$(SYFT_SHA256_DARWIN_AMD64) \
	SYFT_SHA256_DARWIN_ARM64=$(SYFT_SHA256_DARWIN_ARM64) \
	YQ_VERSION=$(YQ_VERSION) \
	YQ_SHA256_LINUX_AMD64=$(YQ_SHA256_LINUX_AMD64) \
	YQ_SHA256_LINUX_ARM64=$(YQ_SHA256_LINUX_ARM64) \
	YQ_SHA256_DARWIN_AMD64=$(YQ_SHA256_DARWIN_AMD64) \
	YQ_SHA256_DARWIN_ARM64=$(YQ_SHA256_DARWIN_ARM64) \
	JQ_VERSION=$(JQ_VERSION) \
	JQ_SHA256_LINUX_AMD64=$(JQ_SHA256_LINUX_AMD64) \
	JQ_SHA256_LINUX_ARM64=$(JQ_SHA256_LINUX_ARM64) \
	JQ_SHA256_DARWIN_AMD64=$(JQ_SHA256_DARWIN_AMD64) \
	JQ_SHA256_DARWIN_ARM64=$(JQ_SHA256_DARWIN_ARM64) \
	./tools/install.sh
	@echo "✓ Development tools are ready."

.PHONY: reinstall
reinstall:
	@REINSTALL=1 $(MAKE) tools
	@echo "✓ Development tools reinstalled."

.PHONY: doctor
doctor:
	@if [ -n "$$(find $(TOOLS) -mindepth 1 -maxdepth 1 -type l 2>/dev/null)" ]; then \
		echo "FAIL: symlink(s) in $(TOOLS)/ (host-dependent, bypass pin and checksum):"; \
		find $(TOOLS) -mindepth 1 -maxdepth 1 -type l; \
		echo "Remediation: delete the link(s) and run 'make tools'."; \
		exit 1; \
	fi
	@test -x $(TOOLS)/actionlint -a -x $(TOOLS)/trivy || $(MAKE) --no-print-directory tools
	@test "$$($(TOOLS)/trivy --version 2>/dev/null | awk 'NR==1{print $$2}')" = "$(TRIVY_VERSION)" \
		|| { echo "FAIL: $(TOOLS)/trivy is not the pinned $(TRIVY_VERSION) (run 'make reinstall')"; exit 1; }
	@for t in cosign syft yq jq; do test -x $(TOOLS)/$$t || { echo "FAIL: $(TOOLS)/$$t missing (run 'make tools')"; exit 1; }; done
	@test "$$(head -1 $(TOOLS)/.cosign.version)" = "$(COSIGN_VERSION)" -a "$$(head -1 $(TOOLS)/.syft.version)" = "$(SYFT_VERSION)" \
		-a "$$(head -1 $(TOOLS)/.yq.version)" = "$(YQ_VERSION)" -a "$$(head -1 $(TOOLS)/.jq.version)" = "$(JQ_VERSION)" \
		|| { echo "FAIL: cosign/syft/yq/jq stamp differs from the pin (run 'make reinstall')"; exit 1; }
	@printf "\n"
	@printf "Development Environment\n"
	@printf "=======================\n\n"
	@printf "%-18s %s\n" "Python" "$$(uv run python --version | awk '{print $$2}')"
	@printf "%-18s %s\n" "uv" "$$(uv --version | awk '{print $$2}')"
	@printf "%-18s %s\n" "Docker" "$$(docker version --format '{{.Client.Version}}')"
	@printf "%-18s %s\n" "actionlint" "$$($(TOOLS)/actionlint -version | head -1)"
	@printf "%-18s %s\n" "hadolint" "$$($(TOOLS)/hadolint --version | awk '{print $$NF}')"
	@printf "%-18s %s\n" "golangci-lint" "$$($(TOOLS)/golangci-lint version | awk '{print $$4}')"
	@printf "%-18s %s\n" "yamllint" "$$(uv run yamllint --version | awk '{print $$2}')"
	@printf "%-18s %s\n" "zizmor" "$$(uv run zizmor --version | awk '{print $$2}')"
	@printf "%-18s %s\n" "go-ftw" "$$($(TOOLS)/go-ftw --version 2>/dev/null | head -1 | awk '{print $$3}' || echo 'not installed')"
	@printf "%-18s %s\n" "trivy" "$$($(TOOLS)/trivy --version 2>/dev/null | head -1 | awk '{print $$2}' || echo 'not installed')"
	@printf "%-18s %s\n" "cosign" "$$($(TOOLS)/cosign version --json 2>/dev/null | $(TOOLS)/jq -r .gitVersion)"
	@printf "%-18s %s\n" "syft" "$$($(TOOLS)/syft version 2>/dev/null | awk '/^Version:/{print $$2}')"
	@printf "%-18s %s\n" "yq" "$$($(TOOLS)/yq --version | awk '{print $$NF}')"
	@printf "%-18s %s\n" "jq" "$$($(TOOLS)/jq --version)"
	@echo

.PHONY: lint
lint: lint-yaml lint-actions lint-docker lint-security
	@echo
	@echo "✓ All lint checks passed."

.PHONY: lint-yaml
lint-yaml:
	@echo "==> YAML"
	@$(UV) yamllint .
	@echo "✓ YAML lint passed."

.PHONY: lint-actions
lint-actions:
	@echo
	@echo "==> GitHub Actions"
	@$(TOOLS)/actionlint
	@echo "✓ GitHub Actions lint passed."

.PHONY: lint-docker
lint-docker:
	@echo
	@echo "==> Docker"
	@$(TOOLS)/hadolint --failure-threshold warning Dockerfile
	@echo "✓ Docker lint passed."

.PHONY: lint-security
lint-security:
	@echo
	@echo "==> Security"
	@$(UV) zizmor .
	@echo "✓ Security lint passed."


.PHONY: test test-waf test-baseline test-evasion test-hardening test-crs test-suite test-boot test-kernel test-security test-clean
test: lint test-security test-waf test-boot test-kernel       # Run all checks (lint + trivy scan + WAF integration + bare boot + kernel asserts)
	@echo "✓ All tests passed."

IMAGE ?= caddy-waf:local

test-security: tools check-exceptions   # Run Trivy vulnerability scan against container image (gate on HIGH/CRITICAL)
	@echo "==> Security (Trivy container scan: $(IMAGE))"
	@docker image inspect $(IMAGE) >/dev/null 2>&1 || docker build -t $(IMAGE) .
	@$(TOOLS)/trivy image --ignorefile .trivyignore.yaml --exit-code 1 --severity HIGH,CRITICAL $(IMAGE)
	@echo "✓ Trivy container security scan passed (0 HIGH, 0 CRITICAL)."

test-waf: tools                    # Run WAF integration tests against live container (all 122 tests)
	@tools/test-integration.sh

test-baseline: tools               # Run baseline & false-positives suite (00-baseline)
	@tools/test-integration.sh tests/integration/00-baseline

test-evasion: tools                # Run OWASP CRS evasion suite (01-evasion)
	@tools/test-integration.sh tests/integration/01-evasion

test-hardening: tools              # Run perimeter hardening & header suite (02-hardening)
	@tools/test-integration.sh tests/integration/02-hardening

test-crs: tools                    # Run all 12 OWASP CRS family suites (crs)
	@tools/test-integration.sh tests/integration/crs

test-suite: tools                  # Run specific test suite (e.g. make test-suite SUITE=crs/942-attack-sqli)
	@if [ -z "$(SUITE)" ]; then echo "Error: specify SUITE (e.g. make test-suite SUITE=crs/942-attack-sqli)"; exit 1; fi
	@tools/test-integration.sh $(SUITE)

test-boot: tools                   # Run bare-boot regression test (baked default as UID 1337)
	@tools/test-boot.sh

test-kernel: tools                 # Run container kernel hardening asserts (UID 1337, CapEff, RO, noexec)
	@tools/test-hardening.sh

test-clean:                        # Force cleanup any leftover test containers
	@docker compose -f docker-compose.yml -f docker-compose.test.yml down -v 2>/dev/null || true

# --- Verification gates -----------------------------------------------------

.PHONY: check check-exceptions check-dockerignore release-ready

# Pre-push gate. `test` is intentionally excluded: it builds and runs containers.
check: lint check-exceptions check-dockerignore
	@echo "✓ All pre-push checks passed."

release-ready: doctor check test-security   # Pre-release gate; pass IMAGE=<ref> (default caddy-waf:local)
	@echo "✓ Release gate passed for $(IMAGE)."

# Validates .trivyignore.yaml with the pinned tools/bin/yq + tools/bin/jq.
check-exceptions: tools
	@echo "==> Trivy exceptions"
	@if [ -f .trivyignore ] && grep -qvE '^[[:space:]]*(#|$$)' .trivyignore; then \
		echo "FAIL: legacy .trivyignore has entries; migrate them to .trivyignore.yaml"; exit 1; fi
	@if [ ! -f .trivyignore.yaml ]; then echo "✓ No .trivyignore.yaml (no accepted-risk exceptions)."; exit 0; fi; \
	out="$$($(TOOLS)/yq -o=json '.' .trivyignore.yaml | $(TOOLS)/jq -r --argjson max $(TRIVY_EXCEPTION_MAX_DAYS) ' \
		(now | strftime("%Y-%m-%d")) as $$today | (now + $$max * 86400 | strftime("%Y-%m-%d")) as $$limit | \
		[.vulnerabilities[]?, .misconfigurations[]?, .secrets[]?, .licenses[]?] | .[] | \
		(.id // "") as $$id | (.statement // "") as $$st | ((.expired_at // "") | tostring | .[0:10]) as $$exp | \
		( if $$id == "" then "FAIL entry without id" else empty end ), \
		( if ($$st | test("Justification:") | not) then "FAIL \($$id): statement lacks Justification:" else empty end ), \
		( if ($$st | test("Owner:") | not) then "FAIL \($$id): statement lacks Owner:" else empty end ), \
		( if ($$st | test("https?://") | not) then "FAIL \($$id): statement lacks an upstream URL" else empty end ), \
		( if $$exp == "" then "FAIL \($$id): missing expired_at" \
		  elif $$exp < $$today then "FAIL \($$id): expired on \($$exp)" \
		  elif $$exp > $$limit then "FAIL \($$id): expired_at \($$exp) is beyond \($$max) days (limit \($$limit))" \
		  else empty end ), \
		( if ([$$st | scan("Extended [0-9-]+:")] | length) >= 3 then "HIGH \($$id): extended 3+ times; needs review" else empty end )')" \
		|| { echo "FAIL: cannot parse .trivyignore.yaml"; exit 1; }; \
	[ -z "$$out" ] || echo "$$out"; \
	if echo "$$out" | grep -q '^FAIL'; then exit 1; fi
	@echo "✓ Trivy exceptions are valid."

define DOCKERIGNORE_CHECK
import fnmatch, re, subprocess, sys
def rx(p):
    p = p.lstrip("/")
    out, i = "", 0
    while i < len(p):
        if p.startswith("**/", i): out += "(?:.*/)?"; i += 3
        elif p.startswith("**", i): out += ".*"; i += 2
        elif p[i] == "*": out += "[^/]*"; i += 1
        elif p[i] == "?": out += "[^/]"; i += 1
        else: out += re.escape(p[i]); i += 1
    return re.compile("^" + out + "$$")
rules = []
for line in open(".dockerignore"):
    line = line.strip()
    if not line or line.startswith("#"): continue
    neg = line.startswith("!")
    rules.append((neg, rx(line.lstrip("!").rstrip("/"))))
def ignored(path):
    parts = path.split("/")
    for n in range(1, len(parts) + 1):
        sub, state = "/".join(parts[:n]), False
        for neg, r in rules:
            if r.match(sub): state = not neg
        if state: return True
    return False
secret = ["*.pem", "*.key", "*.p12", "*.pfx", "id_rsa*", "id_ed25519*", "id_ecdsa*", "id_dsa*", "*.tfstate*", "cosign.key", ".env", ".env.*"]
files = subprocess.check_output(["git", "ls-files", "-co", "--exclude-standard"], text=True).splitlines()
bad = [f for f in files if any(fnmatch.fnmatch(f.rsplit("/", 1)[-1], s) for s in secret)
       and not f.endswith(".example") and not ignored(f)]
for f in bad: print("FAIL: reaches the build context: " + f)
sys.exit(1 if bad else 0)
endef
export DOCKERIGNORE_CHECK

# Builds nothing. Needs python3 (stdlib only) and git evidence.
check-dockerignore:
	@echo "==> .dockerignore"
	@git rev-parse --is-inside-work-tree >/dev/null || { echo "FAIL: git evidence unavailable"; exit 1; }
	@if [ -z "$$(git ls-files -- 'Dockerfile' 'Dockerfile.*' '*.Dockerfile' '*.dockerfile' 'Containerfile')" ]; then \
		echo "skipped: no tracked Dockerfile"; exit 0; fi; \
	test -f .dockerignore || { echo "FAIL: .dockerignore missing"; exit 1; }; \
	python3 -I -c "$$DOCKERIGNORE_CHECK"
	@echo "✓ .dockerignore keeps secrets out of the build context."

# --- Upstream drift (read-only) ----------------------------------------------
# Compares the pins in Dockerfile with the latest upstream releases. Report only:
# it never edits a pin. Dependabot cannot see these (ARG refs, CRS version/SHA,
# coraza.conf SHA, xcaddy --replace pins). Needs `gh` (authenticated); STRICT=1
# makes any drift fail the target.
define UPSTREAM_CHECK
set -u
drift=0
latest_rel() { gh api "repos/$$1/releases/latest" --jq .tag_name 2>/dev/null; }
latest_tag() { gh api "repos/$$1/tags?per_page=100" --jq '.[].name' 2>/dev/null | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$$' | sort -V | tail -1; }
row() {
	status=ok
	if [ -z "$$3" ]; then status="UNKNOWN"; drift=1
	elif [ "$$2" != "$$3" ]; then status="DRIFT"; drift=1; fi
	printf '%-22s %-14s %-14s %s\n' "$$1" "$$2" "$$3" "$$status"
}
arg() { sed -n "s/^ARG $$1=//p" Dockerfile | head -1; }
printf '%-22s %-14s %-14s %s\n' COMPONENT PINNED LATEST STATUS
caddy=$$(sed -n 's/^FROM caddy:\([0-9.]*\)-builder.*/v\1/p' Dockerfile | head -1)
row caddy "$$caddy" "$$(latest_rel caddyserver/caddy)"
crs=$$(sed -n 's/.*coreruleset\/archive\/refs\/tags\/\(v[0-9.]*[0-9]\)\.tar.*/\1/p' Dockerfile | head -1)
row owasp-crs "$$crs" "$$(latest_rel coreruleset/coreruleset)"
row coraza-caddy "$$(arg CORAZA_CADDY_REF)" "$$(latest_rel corazawaf/coraza-caddy)"
row caddy-dns/cloudflare "$$(arg CADDY_DNS_CLOUDFLARE_REF)" "$$(latest_tag caddy-dns/cloudflare)"
rl=$$(arg CADDY_RATELIMIT_REF); head=$$(gh api repos/mholt/caddy-ratelimit/commits/HEAD --jq .sha 2>/dev/null | cut -c1-$${#rl})
row caddy-ratelimit "$$rl" "$$head"
row replace:go-jose/v4 "$$(sed -n 's/.*go-jose\/v4=.*@\(v[0-9.]*\).*/\1/p' Dockerfile | head -1)" "$$(latest_rel go-jose/go-jose)"
row replace:x/net "$$(sed -n 's/.*golang.org\/x\/net=.*@\(v[0-9.]*\).*/\1/p' Dockerfile | head -1)" "$$(latest_tag golang/net)"
echo
echo "coraza.conf SHA256 (CORAZA_CONF_SHA256) must be re-derived when coraza-caddy/coraza moves."
echo "Pins live in Dockerfile; bump them in a reviewed PR, never from this target."
[ "$$drift" = 0 ] && echo "✓ No upstream drift." || echo "! Upstream drift detected."
[ "$${STRICT:-0}" = 1 ] && exit $$drift || exit 0
endef
export UPSTREAM_CHECK

.PHONY: check-upstream
check-upstream:   # Report drift of Dockerfile pins vs latest upstream releases (read-only; STRICT=1 fails on drift)
	@command -v gh >/dev/null || { echo "FAIL: gh (GitHub CLI) is required"; exit 1; }
	@bash -c "$$UPSTREAM_CHECK"
