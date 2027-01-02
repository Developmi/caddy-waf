include tools/versions.mk

SHELL       := /usr/bin/env bash
.SHELLFLAGS := -eu -o pipefail -c
TOOLS := tools/bin
UV := $(TOOLS)/uv run --locked

# Zero trust: trivy/cosign/syft read TRIVY_*/COSIGN_*/SYFT_* environment variables
# as flags (TRIVY_SKIP_DIRS alone would silence the gate). Strip them from every tool call.
AMBIENT_TOOL_VARS := $(filter TRIVY_% COSIGN_% SYFT_%,$(.VARIABLES))
unexport $(AMBIENT_TOOL_VARS)
CLEAN_ENV := env $(foreach v,$(AMBIENT_TOOL_VARS),-u $(v))

# scan-image has no default: pass IMAGE=<registry>/<name>@<digest> (or a local tag).
IMAGE      ?=
PLATFORM   ?=
SARIF_DIR  ?= sarif
# CI sets SARIF=1: each Trivy run writes SARIF and gates in the same run.
SARIF      ?=
# Repository of this project's own image (no tag or digest); scan-base skips it, scan-image gates it.
OWN_IMAGE_REPO ?= ghcr.io/developmi/caddy-waf

# --ignore-unfixed is prohibited: exceptions live in .trivyignore.yaml (make check-exceptions).
IGNORE_FLAG = $(if $(wildcard .trivyignore.yaml),--ignorefile .trivyignore.yaml)
GATE_FLAGS  = --severity HIGH,CRITICAL --exit-code 1 --skip-version-check $(IGNORE_FLAG)
# $(1) = SARIF file name; table output locally, SARIF in CI.
SARIF_OUT   = $(if $(SARIF),--format sarif --output $(SARIF_DIR)/$(1).sarif,--format table)

# Tracked-file evidence (fail closed): never read a git error as "no evidence".
EVID_SH = git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "FAIL: not inside a git work tree: tracked-file evidence is unavailable" >&2; exit 1; }; \
  files() { [ -n "$$*" ] || { echo "FAIL: empty EVIDENCE list (tools/versions.mk)" >&2; return 1; }; \
    git ls-files -- "$$@" || { echo "FAIL: git ls-files failed" >&2; return 1; }; };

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
	@echo "  make lint-k8s       Lint Kubernetes manifests (kustomize + kubeconform + kube-linter)"
	@echo ""
	@echo "Testing"
	@echo "-------"
	@echo "  make test           Run functional tests (WAF + headers + CrowdSec + boot); no Trivy, no lint"
	@echo "  make test-security  Run all four Trivy layers (fs, config, base images, final image); needs IMAGE=<ref>"
	@echo "  make scan-fs        Trivy layer 1: repository filesystem"
	@echo "  make scan-config    Trivy layer 2: Dockerfile, compose and IaC configuration"
	@echo "  make scan-base      Trivy layer 3: external images in every FROM and compose image: key (own image skipped; gated by scan-image)"
	@echo "  make scan-image     Trivy layer 4: final image (IMAGE=<ref> required; PLATFORM=linux/arm64 optional)"
	@echo "  make test-waf       Run all WAF integration tests against live container"
	@echo "  make test-baseline  Run baseline & false-positives suite (00-baseline)"
	@echo "  make test-evasion   Run OWASP CRS evasion suite (01-evasion)"
	@echo "  make test-hardening Run perimeter hardening & header suite (02-hardening)"
	@echo "  make test-crs       Run all 14 OWASP CRS family suites (crs)"
	@echo "  make test-suite     Run specific test suite (e.g. SUITE=crs/942-attack-sqli)"
	@echo "  make test-headers   Headers, client_ip and guards of the shipped Caddyfiles"
	@echo "  make test-crowdsec  CrowdSec bouncer against a real Local API"
	@echo "  make test-boot      Run bare-boot regression test (baked default as UID 1337)"
	@echo "  make test-kernel    Run container kernel hardening asserts (UID 1337, CapEff, RO, noexec)"
	@echo "  make test-k8s       Run Kubernetes tests in ephemeral k3d cluster (k3s + go-ftw + chaos)"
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
	UV_VERSION=$(UV_VERSION) \
	UV_SHA256_LINUX_AMD64=$(UV_SHA256_LINUX_AMD64) \
	UV_SHA256_LINUX_ARM64=$(UV_SHA256_LINUX_ARM64) \
	UV_SHA256_DARWIN_AMD64=$(UV_SHA256_DARWIN_AMD64) \
	UV_SHA256_DARWIN_ARM64=$(UV_SHA256_DARWIN_ARM64) \
	JQ_VERSION=$(JQ_VERSION) \
	JQ_SHA256_LINUX_AMD64=$(JQ_SHA256_LINUX_AMD64) \
	JQ_SHA256_LINUX_ARM64=$(JQ_SHA256_LINUX_ARM64) \
	JQ_SHA256_DARWIN_AMD64=$(JQ_SHA256_DARWIN_AMD64) \
	JQ_SHA256_DARWIN_ARM64=$(JQ_SHA256_DARWIN_ARM64) \
	KUBECONFORM_VERSION=$(KUBECONFORM_VERSION) \
	KUBECONFORM_SHA256_LINUX_AMD64=$(KUBECONFORM_SHA256_LINUX_AMD64) \
	KUBECONFORM_SHA256_LINUX_ARM64=$(KUBECONFORM_SHA256_LINUX_ARM64) \
	KUBECONFORM_SHA256_DARWIN_AMD64=$(KUBECONFORM_SHA256_DARWIN_AMD64) \
	KUBECONFORM_SHA256_DARWIN_ARM64=$(KUBECONFORM_SHA256_DARWIN_ARM64) \
	KUBELINTER_VERSION=$(KUBELINTER_VERSION) \
	KUBELINTER_SHA256_LINUX_AMD64=$(KUBELINTER_SHA256_LINUX_AMD64) \
	KUBELINTER_SHA256_LINUX_ARM64=$(KUBELINTER_SHA256_LINUX_ARM64) \
	KUBELINTER_SHA256_DARWIN_AMD64=$(KUBELINTER_SHA256_DARWIN_AMD64) \
	KUBELINTER_SHA256_DARWIN_ARM64=$(KUBELINTER_SHA256_DARWIN_ARM64) \
	K3D_VERSION=$(K3D_VERSION) \
	K3D_SHA256_LINUX_AMD64=$(K3D_SHA256_LINUX_AMD64) \
	K3D_SHA256_LINUX_ARM64=$(K3D_SHA256_LINUX_ARM64) \
	K3D_SHA256_DARWIN_AMD64=$(K3D_SHA256_DARWIN_AMD64) \
	K3D_SHA256_DARWIN_ARM64=$(K3D_SHA256_DARWIN_ARM64) \
	KUBECTL_VERSION=$(KUBECTL_VERSION) \
	KUBECTL_SHA256_LINUX_AMD64=$(KUBECTL_SHA256_LINUX_AMD64) \
	KUBECTL_SHA256_LINUX_ARM64=$(KUBECTL_SHA256_LINUX_ARM64) \
	KUBECTL_SHA256_DARWIN_AMD64=$(KUBECTL_SHA256_DARWIN_AMD64) \
	KUBECTL_SHA256_DARWIN_ARM64=$(KUBECTL_SHA256_DARWIN_ARM64) \
	REKOR_VERSION=$(REKOR_VERSION) \
	REKOR_SHA256_LINUX_AMD64=$(REKOR_SHA256_LINUX_AMD64) \
	REKOR_SHA256_LINUX_ARM64=$(REKOR_SHA256_LINUX_ARM64) \
	REKOR_SHA256_DARWIN_AMD64=$(REKOR_SHA256_DARWIN_AMD64) \
	REKOR_SHA256_DARWIN_ARM64=$(REKOR_SHA256_DARWIN_ARM64) \
	VEXCTL_VERSION=$(VEXCTL_VERSION) \
	VEXCTL_SHA256_LINUX_AMD64=$(VEXCTL_SHA256_LINUX_AMD64) \
	VEXCTL_SHA256_LINUX_ARM64=$(VEXCTL_SHA256_LINUX_ARM64) \
	VEXCTL_SHA256_DARWIN_AMD64=$(VEXCTL_SHA256_DARWIN_AMD64) \
	VEXCTL_SHA256_DARWIN_ARM64=$(VEXCTL_SHA256_DARWIN_ARM64) \
	SHELLCHECK_VERSION=$(SHELLCHECK_VERSION) \
	SHELLCHECK_SHA256_LINUX_AMD64=$(SHELLCHECK_SHA256_LINUX_AMD64) \
	SHELLCHECK_SHA256_LINUX_ARM64=$(SHELLCHECK_SHA256_LINUX_ARM64) \
	SHELLCHECK_SHA256_DARWIN_AMD64=$(SHELLCHECK_SHA256_DARWIN_AMD64) \
	SHELLCHECK_SHA256_DARWIN_ARM64=$(SHELLCHECK_SHA256_DARWIN_ARM64) \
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
	@for t in actionlint hadolint golangci-lint go-ftw trivy cosign syft yq jq uv kubeconform kube-linter k3d kubectl rekor-cli vexctl shellcheck; do test -x $(TOOLS)/$$t || { echo "FAIL: $(TOOLS)/$$t missing (run 'make tools')"; exit 1; }; done
	@test "$$(head -1 $(TOOLS)/.actionlint.version)" = "$(ACTIONLINT_VERSION)" -a "$$(head -1 $(TOOLS)/.hadolint.version)" = "$(HADOLINT_VERSION)" \
		-a "$$(head -1 $(TOOLS)/.golangci-lint.version)" = "$(GOLANGCI_VERSION)" -a "$$(head -1 $(TOOLS)/.go-ftw.version)" = "$(GOFTW_VERSION)" \
		-a "$$(head -1 $(TOOLS)/.trivy.version)" = "$(TRIVY_VERSION)" \
		-a "$$(head -1 $(TOOLS)/.cosign.version)" = "$(COSIGN_VERSION)" -a "$$(head -1 $(TOOLS)/.syft.version)" = "$(SYFT_VERSION)" \
		-a "$$(head -1 $(TOOLS)/.yq.version)" = "$(YQ_VERSION)" -a "$$(head -1 $(TOOLS)/.jq.version)" = "$(JQ_VERSION)" -a "$$(head -1 $(TOOLS)/.uv.version)" = "$(UV_VERSION)" \
		-a "$$(head -1 $(TOOLS)/.kubeconform.version)" = "$(KUBECONFORM_VERSION)" -a "$$(head -1 $(TOOLS)/.kube-linter.version)" = "$(KUBELINTER_VERSION)" \
		-a "$$(head -1 $(TOOLS)/.k3d.version)" = "$(K3D_VERSION)" -a "$$(head -1 $(TOOLS)/.kubectl.version)" = "$(KUBECTL_VERSION)" \
		-a "$$(head -1 $(TOOLS)/.rekor-cli.version)" = "$(REKOR_VERSION)" -a "$$(head -1 $(TOOLS)/.vexctl.version)" = "$(VEXCTL_VERSION)" \
		-a "$$(head -1 $(TOOLS)/.shellcheck.version)" = "$(SHELLCHECK_VERSION)" \
		|| { echo "FAIL: pinned tool stamp differs from the pin (run 'make reinstall')"; exit 1; }
	@printf "\n"
	@printf "Development Environment\n"
	@printf "=======================\n\n"
	@printf "%-18s %s\n" "Python" "$$($(UV) python --version | awk '{print $$2}')"
	@printf "%-18s %s\n" "uv" "$$($(TOOLS)/uv --version | awk '{print $$2}')"
	@printf "%-18s %s\n" "Docker" "$$(docker version --format '{{.Client.Version}}')"
	@printf "%-18s %s\n" "actionlint" "$$($(TOOLS)/actionlint -version | head -1)"
	@printf "%-18s %s\n" "hadolint" "$$($(TOOLS)/hadolint --version | awk '{print $$NF}')"
	@printf "%-18s %s\n" "golangci-lint" "$$($(TOOLS)/golangci-lint version | awk '{print $$4}')"
	@printf "%-18s %s\n" "yamllint" "$$($(UV) yamllint --version | awk '{print $$2}')"
	@printf "%-18s %s\n" "zizmor" "$$($(UV) zizmor --version | awk '{print $$2}')"
	@printf "%-18s %s\n" "go-ftw" "$$($(TOOLS)/go-ftw --version 2>/dev/null | head -1 | awk '{print $$3}' || echo 'not installed')"
	@printf "%-18s %s\n" "trivy" "$$($(TOOLS)/trivy --version 2>/dev/null | head -1 | awk '{print $$2}' || echo 'not installed')"
	@printf "%-18s %s\n" "cosign" "$$($(TOOLS)/cosign version --json 2>/dev/null | $(TOOLS)/jq -r .gitVersion)"
	@printf "%-18s %s\n" "syft" "$$($(TOOLS)/syft version 2>/dev/null | awk '/^Version:/{print $$2}')"
	@printf "%-18s %s\n" "yq" "$$($(TOOLS)/yq --version | awk '{print $$NF}')"
	@printf "%-18s %s\n" "jq" "$$($(TOOLS)/jq --version)"
	@printf "%-18s %s\n" "kubeconform" "$$($(TOOLS)/kubeconform -v)"
	@printf "%-18s %s\n" "kube-linter" "$$($(TOOLS)/kube-linter version)"
	@printf "%-18s %s\n" "k3d" "$$($(TOOLS)/k3d version | awk '/^k3d version/{print $$3}')"
	@printf "%-18s %s\n" "kubectl" "$$($(TOOLS)/kubectl version --client -o json | $(TOOLS)/jq -r .clientVersion.gitVersion)"
	@printf "%-18s %s\n" "rekor-cli" "$$($(TOOLS)/rekor-cli version 2>/dev/null | awk '/GitVersion:/{print $$2}')"
	@printf "%-18s %s\n" "vexctl" "$$($(TOOLS)/vexctl version 2>/dev/null | awk '/GitVersion:/{print $$2}')"
	@printf "%-18s %s\n" "shellcheck" "$$($(TOOLS)/shellcheck --version | awk '/^version:/{print $$2}')"
	@echo

.PHONY: lint lint-yaml lint-actions lint-docker lint-security lint-k8s
lint: tools lint-yaml lint-actions lint-docker lint-security lint-k8s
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

K8S_SCHEMA_VERSION := $(patsubst v%,%,$(firstword $(subst -, ,$(K3S_VERSION))))

.PHONY: lint-k8s
lint-k8s: tools
	@echo
	@echo "==> Kubernetes"
	@tmp="$$(mktemp -d)"; trap 'rm -rf "$$tmp"' EXIT; \
	$(TOOLS)/kubectl kustomize --load-restrictor=LoadRestrictionsNone deploy/kubernetes/base > "$$tmp/base.yaml"; \
	$(TOOLS)/kubectl kustomize --load-restrictor=LoadRestrictionsNone deploy/kubernetes/overlays/ci > "$$tmp/ci.yaml"; \
	$(TOOLS)/kubeconform -strict -summary -kubernetes-version $(K8S_SCHEMA_VERSION) "$$tmp/base.yaml" "$$tmp/ci.yaml"; \
	$(TOOLS)/kube-linter lint --config .kube-linter.yaml "$$tmp/base.yaml" "$$tmp/ci.yaml"
	@echo "✓ Kubernetes lint passed."


.PHONY: test test-waf test-baseline test-evasion test-hardening test-crs test-suite test-boot test-kernel test-k8s test-security test-clean
# Functional tests only: lint runs in lint.yml and the Trivy layers in build.yml (test-security).
test: test-waf test-headers test-crowdsec test-boot test-kernel  # Run functional tests (WAF + headers/guards + CrowdSec + bare boot + kernel asserts)
	@echo "✓ All tests passed."

# --- Security: four Trivy layers (build.yml runs this with the image it builds) ---
test-security: tools check-exceptions scan-fs scan-config scan-base scan-image   # All Trivy layers; IMAGE=<ref> required
	@echo "✓ Trivy security scans passed (0 HIGH, 0 CRITICAL beyond accepted exceptions)."

.PHONY: scan-fs scan-config scan-base scan-image

scan-fs: tools                     # Layer 1: repository filesystem (lockfile CVEs, secrets)
	@echo "==> Trivy layer 1: filesystem"
	@mkdir -p $(SARIF_DIR)
	@$(CLEAN_ENV) $(TOOLS)/trivy fs --scanners vuln,secret $(GATE_FLAGS) $(call SARIF_OUT,scan-fs) .

scan-config: tools                 # Layer 2: Dockerfile, compose and IaC configuration
	@echo "==> Trivy layer 2: configuration"
	@mkdir -p $(SARIF_DIR)
	@$(CLEAN_ENV) $(TOOLS)/trivy config $(GATE_FLAGS) $(call SARIF_OUT,scan-config) .
	@tmp="$$(mktemp -d)"; trap 'rm -rf "$$tmp"' EXIT; \
	$(TOOLS)/kubectl kustomize --load-restrictor=LoadRestrictionsNone deploy/kubernetes/base > "$$tmp/base.yaml"; \
	$(TOOLS)/kubectl kustomize --load-restrictor=LoadRestrictionsNone deploy/kubernetes/overlays/ci > "$$tmp/ci.yaml"; \
	$(CLEAN_ENV) $(TOOLS)/trivy config $(GATE_FLAGS) $(call SARIF_OUT,scan-config-k8s) "$$tmp"

# Layer 3: every external image named in a Dockerfile FROM (ARG defaults resolved,
# stage aliases and scratch skipped) and every compose `image:` without `build:`.
# ${VAR:-default} resolves to the default; any other unresolved variable fails.
define BASE_IMAGES_AWK
FNR == 1 { delete args; delete stage; from_seen = 0 }
/^[[:space:]]*ARG[[:space:]]/ && !from_seen { split($$2, kv, "="); if (kv[2] != "") args[kv[1]] = kv[2]; next }
/^[[:space:]]*FROM[[:space:]]/ {
  from_seen = 1; i = 2
  while ($$i ~ /^--/) i++
  ref = $$i; alias = ""
  if (toupper($$(i+1)) == "AS") alias = tolower($$(i+2))
  while (match(ref, /\$$\{?[A-Za-z_][A-Za-z0-9_]*\}?/)) {
    name = substr(ref, RSTART, RLENGTH); gsub(/[$${}]/, "", name)
    if (!(name in args)) { print "unresolved ARG " name " in " FILENAME > "/dev/stderr"; bad = 1; exit }
    ref = substr(ref, 1, RSTART-1) args[name] substr(ref, RSTART+RLENGTH)
  }
  if (!(tolower(ref) in stage) && tolower(ref) != "scratch") print ref
  if (alias != "") stage[alias] = 1
}
END { exit bad }
endef
export BASE_IMAGES_AWK

scan-base: tools                   # Layer 3: external base and compose images
	@echo "==> Trivy layer 3: base images"
	@$(EVID_SH) mkdir -p $(SARIF_DIR)/base; \
	dfs=$$(files $(EVIDENCE_DOCKERFILE)) || exit 1; cfs=$$(files $(EVIDENCE_COMPOSE)) || exit 1; \
	if [ -z "$$dfs$$cfs" ]; then echo "scan-base: no container evidence, skipped"; exit 0; fi; \
	refs=$$( { \
	  if [ -n "$$dfs" ]; then printf '%s\n' "$$dfs" | xargs awk "$$BASE_IMAGES_AWK" || exit 1; fi; \
	  if [ -n "$$cfs" ]; then \
	    while IFS= read -r f; do \
	      $(TOOLS)/yq '.services[] | select(has("image") and (has("build") | not)) | .image' "$$f" | while IFS= read -r r; do \
	        r=$$(printf '%s' "$$r" | sed -E 's/\$$\{[A-Za-z_][A-Za-z0-9_]*:?-([^}]*)\}/\1/g'); \
	        case "$$r" in *'$$'*) echo "unresolved variable in compose image '$$r' ($$f)" >&2; exit 1;; esac; \
	        printf '%s\n' "$$r"; \
	      done || exit 1; \
	    done <<<"$$cfs" || exit 1; \
	  fi; } | sort -u ); \
	mdir=$$(mktemp -d) && merged=$$mdir/ignore.yaml && trap 'rm -f "$$merged"; rmdir "$$mdir"' EXIT; \
	$(TOOLS)/yq eval-all '. as $$i ireduce ({}; .vulnerabilities += ($$i.vulnerabilities // []))' .trivyignore.yaml .trivyignore.base.yaml > "$$merged" || exit 1; \
	rc=0; seen=""; \
	for ref in $$refs; do \
	  out=$$(printf '%s' "$$ref" | tr -c 'A-Za-z0-9._-' '_'); \
	  echo "== scan-base: $$ref"; \
	  : "Author-approved interpretation of make-toolchain-contract.md:150: the project's own image is gated by scan-image in the same test-security run."; \
	  repo=$$(printf '%s' "$$ref" | sed -E 's|@sha256:[0-9a-f]+$$||; s|:[^/]*$$||'); \
	  if [ "$$repo" = "$(OWN_IMAGE_REPO)" ]; then echo "scan-base: skip $$ref (own image, gated by scan-image)"; continue; fi; \
	  tag=$$(printf '%s' "$$ref" | sed -E 's|@sha256:[0-9a-f]+$$||' | sed -nE 's|^.*:([^/:]*)$$|\1|p'); \
	  suffix=$$(printf '%s' "$$tag" | sed -E 's|^v?[0-9]+(\.[0-9]+)*||'); \
	  key=$$(printf '%s' "$$repo$$suffix" | tr -c 'A-Za-z0-9._-' '_'); \
	  case " $$seen " in *" $$key "*) echo "scan-base: category key '$$key' collides for $$ref; refusing to merge SARIF categories" >&2; exit 1;; esac; \
	  seen="$$seen $$key"; \
	  $(CLEAN_ENV) $(TOOLS)/trivy image --image-src remote --scanners vuln $(GATE_FLAGS) --ignorefile "$$merged" $(if $(SARIF),--format sarif --output $(SARIF_DIR)/base/scan-base-$$out.sarif,--format table) "$$ref" || rc=1; \
	  if [ -n "$(SARIF)" ]; then \
	    sarif=$(SARIF_DIR)/base/scan-base-$$out.sarif; \
	    $(TOOLS)/jq --arg id "trivy-scan-base-$$key/" '.runs[].automationDetails = {"id": $$id}' "$$sarif" > "$$sarif.tmp" && mv "$$sarif.tmp" "$$sarif" || { rm -f "$$sarif.tmp"; echo "scan-base: failed to set automationDetails.id in $$sarif" >&2; rc=1; }; \
	  fi; \
	done; exit $$rc

scan-image: tools                  # Layer 4: final image; IMAGE=<ref> required (PLATFORM=linux/arm64 scans one arch)
	@[ -n "$(IMAGE)" ] || { echo "FAIL: scan-image needs IMAGE=<registry>/<name>@<digest> (or a local tag); there is no default"; exit 1; }
	@echo "==> Trivy layer 4: image $(IMAGE) $(PLATFORM)"
	@mkdir -p $(SARIF_DIR)
	@$(CLEAN_ENV) $(TOOLS)/trivy image --scanners vuln,secret $(GATE_FLAGS) \
	  $(if $(PLATFORM),--platform $(PLATFORM)) \
	  $(call SARIF_OUT,scan-image$(if $(PLATFORM),-$(subst /,-,$(PLATFORM)))) $(IMAGE)

test-waf: tools                    # Run WAF integration tests against live container (all 122 tests)
	@tools/test-integration.sh

test-baseline: tools               # Run baseline & false-positives suite (00-baseline)
	@tools/test-integration.sh tests/integration/00-baseline

test-evasion: tools                # Run OWASP CRS evasion suite (01-evasion)
	@tools/test-integration.sh tests/integration/01-evasion

test-hardening: tools              # Run perimeter hardening & header suite (02-hardening)
	@tools/test-integration.sh tests/integration/02-hardening

test-crs: tools                    # Run all 14 OWASP CRS family suites (crs)
	@tools/test-integration.sh tests/integration/crs

test-suite: tools                  # Run specific test suite (e.g. make test-suite SUITE=crs/942-attack-sqli)
	@if [ -z "$(SUITE)" ]; then echo "Error: specify SUITE (e.g. make test-suite SUITE=crs/942-attack-sqli)"; exit 1; fi
	@tools/test-integration.sh $(SUITE)

test-headers: tools                # Headers, client_ip and guards of the shipped Caddyfiles
	@tools/test-headers.sh

test-crowdsec: tools               # CrowdSec bouncer against a real Local API
	@tools/test-crowdsec.sh

test-boot: tools                   # Run bare-boot regression test (baked default as UID 1337)
	@tools/test-boot.sh

test-kernel: tools                 # Run container kernel hardening asserts (UID 1337, CapEff, RO, noexec)
	@tools/test-hardening.sh

test-k8s: tools                    # Run Kubernetes tests in ephemeral k3d cluster (k3s + go-ftw + chaos)
	@K3S_VERSION=$(K3S_VERSION) tools/test-k8s.sh

test-clean:                        # Force cleanup any leftover test containers
	@docker compose -f docker-compose.yml -f docker-compose.test.yml down -v 2>/dev/null || true

# --- Verification gates -----------------------------------------------------

.PHONY: check check-exceptions check-dockerignore release-ready

# Pre-push gate. `test` is intentionally excluded: it builds and runs containers.
check: lint check-exceptions check-dockerignore
	@echo "✓ All pre-push checks passed."

release-ready: doctor check test-security   # Pre-release gate; IMAGE=<ref> required
	@echo "✓ Release gate passed for $(IMAGE)."

# Validates .trivyignore.yaml and .trivyignore.base.yaml with the pinned tools/bin/yq + tools/bin/jq.
check-exceptions: tools
	@echo "==> Trivy exceptions"
	@if [ -f .trivyignore ] && grep -qvE '^[[:space:]]*(#|$$)' .trivyignore; then \
		echo "FAIL: legacy .trivyignore has entries; migrate them to .trivyignore.yaml"; exit 1; fi
	@rc=0; for f in .trivyignore.yaml .trivyignore.base.yaml; do [ -f "$$f" ] || continue; \
	out="$$($(TOOLS)/yq -o=json '.' "$$f" | $(TOOLS)/jq -r --argjson max $(TRIVY_EXCEPTION_MAX_DAYS) ' \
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
		|| { echo "FAIL: cannot parse $$f"; exit 1; }; \
	[ -z "$$out" ] || echo "$$f: $$out"; \
	if echo "$$out" | grep -q '^FAIL'; then rc=1; fi; done; exit $$rc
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
cs=$$(arg CADDY_CROWDSEC_REF); head=$$(gh api repos/hslatman/caddy-crowdsec-bouncer/commits/HEAD --jq .sha 2>/dev/null | cut -c1-$${#cs})
row caddy-crowdsec "$$cs" "$$head"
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
