#!/usr/bin/env bash

set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/tools/bin"

mkdir -p "$BIN"

: "${ACTIONLINT_VERSION:?}"
: "${HADOLINT_VERSION:?}"
: "${GOLANGCI_VERSION:?}"
: "${GOFTW_VERSION:?}"
: "${TRIVY_VERSION:?}"
: "${COSIGN_VERSION:?}"
: "${SYFT_VERSION:?}"
: "${YQ_VERSION:?}"
: "${JQ_VERSION:?}"
: "${UV_VERSION:?}"

INSTALLED=0

OS="$(uname -s)"
ARCH="$(uname -m)"

case "$OS" in
Linux) OS=linux ;;
Darwin) OS=darwin ;;
*)
    echo "Unsupported OS: $OS"
    exit 1
    ;;
esac

case "$ARCH" in
x86_64 | amd64) ARCH=amd64 ;;
arm64 | aarch64) ARCH=arm64 ;;
*)
    echo "Unsupported architecture: $ARCH"
    exit 1
    ;;
esac

# Download a file and fail closed unless its sha256 matches the pinned
# <TOOL>_SHA256_<OS>_<ARCH> constant exported by the Makefile from
# tools/versions.mk. The binary is never installed or executed on mismatch.
expected_sha() {
    local prefix="$1"
    local os_upper arch_upper var value
    case "$OS" in
    linux) os_upper=LINUX ;;
    darwin) os_upper=DARWIN ;;
    esac
    case "$ARCH" in
    amd64) arch_upper=AMD64 ;;
    arm64) arch_upper=ARM64 ;;
    esac
    var="${prefix}_SHA256_${os_upper}_${arch_upper}"
    value="${!var:-}"
    if [[ -z "$value" ]]; then
        echo "ERROR: ${var} is not exported (run through 'make tools')." >&2
        exit 1
    fi
    printf '%s' "$value"
}

verify_sha256() {
    local file="$1"
    local expected="$2"
    local actual
    if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum "$file" | awk '{print $1}')"
    elif command -v shasum >/dev/null 2>&1; then
        actual="$(shasum -a 256 "$file" | awk '{print $1}')"
    else
        echo "ERROR: neither sha256sum nor shasum found" >&2
        exit 1
    fi
    if [[ "$actual" != "$expected" ]]; then
        echo "ERROR: SHA256 mismatch for $(basename "$file")" >&2
        echo "  expected: ${expected}" >&2
        echo "  actual:   ${actual}" >&2
        exit 1
    fi
    echo "sha256 OK: $(basename "$file")"
}

download() {
    curl -fsSL "$1" -o "$2"
}

install_goftw() {
    [[ "${REINSTALL:-}" = "1" ]] && rm -f "$BIN/go-ftw"
    [[ -x "$BIN/go-ftw" ]] && return

    INSTALLED=1
    echo "Installing go-ftw..."

    TMP="$(mktemp -d)"
    TARBALL="$TMP/go-ftw.tar.gz"

    download \
        "https://github.com/coreruleset/go-ftw/releases/download/v${GOFTW_VERSION}/ftw_${GOFTW_VERSION}_${OS}_${ARCH}.tar.gz" \
        "$TARBALL"
    local expected
    expected="$(expected_sha GOFTW)"
    verify_sha256 "$TARBALL" "$expected"

    tar -xz -C "$TMP" -f "$TARBALL"
    install "$TMP/ftw" "$BIN/go-ftw"
    rm -rf "$TMP"
}

install_actionlint() {
    [[ "${REINSTALL:-}" = "1" ]] && rm -f "$BIN/actionlint"
    [[ -x "$BIN/actionlint" ]] && return

    INSTALLED=1

    echo "Installing actionlint..."

    TMP="$(mktemp -d)"
    TARBALL="$TMP/actionlint.tar.gz"

    download \
        "https://github.com/rhysd/actionlint/releases/download/v${ACTIONLINT_VERSION}/actionlint_${ACTIONLINT_VERSION}_${OS}_${ARCH}.tar.gz" \
        "$TARBALL"
    local expected
    expected="$(expected_sha ACTIONLINT)"
    verify_sha256 "$TARBALL" "$expected"

    tar -xz -C "$TMP" -f "$TARBALL"
    install "$TMP/actionlint" "$BIN/actionlint"

    rm -rf "$TMP"
}

install_hadolint() {
    [[ "${REINSTALL:-}" = "1" ]] && rm -f "$BIN/hadolint"
    [[ -x "$BIN/hadolint" ]] && return

    INSTALLED=1

    echo "Installing hadolint..."

    case "$OS-$ARCH" in
        linux-amd64)
            FILE="hadolint-linux-x86_64"
            ;;
        linux-arm64)
            FILE="hadolint-linux-arm64"
            ;;
        darwin-amd64)
            FILE="hadolint-macos-x86_64"
            ;;
        darwin-arm64)
            FILE="hadolint-macos-arm64"
            ;;
    esac

    TMP="$(mktemp -d)"

    download \
        "https://github.com/hadolint/hadolint/releases/download/v${HADOLINT_VERSION}/${FILE}" \
        "$TMP/hadolint"
    local expected
    expected="$(expected_sha HADOLINT)"
    verify_sha256 "$TMP/hadolint" "$expected"

    install "$TMP/hadolint" "$BIN/hadolint"
    rm -rf "$TMP"
}

install_golangci() {
    [[ "${REINSTALL:-}" = "1" ]] && rm -f "$BIN/golangci-lint"
    [[ -x "$BIN/golangci-lint" ]] && return

    INSTALLED=1

    echo "Installing golangci-lint..."

    TMP="$(mktemp -d)"
    TARBALL="$TMP/golangci-lint.tar.gz"

    download \
        "https://github.com/golangci/golangci-lint/releases/download/v${GOLANGCI_VERSION}/golangci-lint-${GOLANGCI_VERSION}-${OS}-${ARCH}.tar.gz" \
        "$TARBALL"
    local expected
    expected="$(expected_sha GOLANGCI)"
    verify_sha256 "$TARBALL" "$expected"

    tar -xz -C "$TMP" -f "$TARBALL"
    install \
        "$TMP/golangci-lint-${GOLANGCI_VERSION}-${OS}-${ARCH}/golangci-lint" \
        "$BIN/golangci-lint"

    rm -rf "$TMP"
}

install_trivy() {
    [[ "${REINSTALL:-}" = "1" ]] && rm -f "$BIN/trivy"

    # Never reuse a host binary: tools/bin/trivy is always the pinned, verified
    # artifact. A symlink or a binary at another version is replaced.
    if [[ -L "$BIN/trivy" ]]; then
        rm -f "$BIN/trivy"
    elif [[ -x "$BIN/trivy" ]]; then
        local current_version
        current_version="$("$BIN/trivy" --version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || echo "")"
        if [[ "$current_version" == "$TRIVY_VERSION" ]]; then
            return
        fi
        rm -f "$BIN/trivy"
    fi

    INSTALLED=1

    echo "Installing trivy v${TRIVY_VERSION}..."

    local os_title arch_title
    case "$OS" in
        linux) os_title="Linux" ;;
        darwin) os_title="macOS" ;;
    esac
    case "$ARCH" in
        amd64) arch_title="64bit" ;;
        arm64) arch_title="ARM64" ;;
    esac

    TMP="$(mktemp -d)"
    TARBALL="$TMP/trivy.tar.gz"

    download \
        "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_${os_title}-${arch_title}.tar.gz" \
        "$TARBALL"
    local expected
    expected="$(expected_sha TRIVY)"
    verify_sha256 "$TARBALL" "$expected"

    tar -xz -C "$TMP" -f "$TARBALL"
    install "$TMP/trivy" "$BIN/trivy"

    rm -rf "$TMP"
}

# Install a pinned single-file tool (or tarball member) with a version stamp:
# a missing stamp, a stamp that differs from the pin, a symlink or REINSTALL=1
# triggers a clean reinstall. Args: tool prefix version url [tar-member]
install_pinned() {
    local tool="$1" prefix="$2" version="$3" url="$4" member="${5:-}"
    local stamp="$BIN/.${tool}.version"
    [[ "${REINSTALL:-}" = "1" ]] && rm -f "$BIN/$tool" "$stamp"
    if [[ -L "$BIN/$tool" ]]; then
        rm -f "$BIN/$tool" "$stamp"
    elif [[ -x "$BIN/$tool" && -f "$stamp" && "$(head -1 "$stamp")" == "$version" ]]; then
        return
    fi
    rm -f "$BIN/$tool" "$stamp"

    INSTALLED=1
    echo "Installing ${tool} v${version}..."

    local tmp expected
    tmp="$(mktemp -d)"
    download "$url" "$tmp/asset"
    expected="$(expected_sha "$prefix")"
    verify_sha256 "$tmp/asset" "$expected"

    if [[ -n "$member" ]]; then
        tar -xz -C "$tmp" -f "$tmp/asset" "$member"
        install "$tmp/$member" "$BIN/$tool"
    else
        install "$tmp/asset" "$BIN/$tool"
    fi
    echo "$version" >"$stamp"
    rm -rf "$tmp"
}

install_cosign() {
    install_pinned cosign COSIGN "$COSIGN_VERSION" \
        "https://github.com/sigstore/cosign/releases/download/v${COSIGN_VERSION}/cosign-${OS}-${ARCH}"
}

install_syft() {
    install_pinned syft SYFT "$SYFT_VERSION" \
        "https://github.com/anchore/syft/releases/download/v${SYFT_VERSION}/syft_${SYFT_VERSION}_${OS}_${ARCH}.tar.gz" syft
}

install_yq() {
    install_pinned yq YQ "$YQ_VERSION" \
        "https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}/yq_${OS}_${ARCH}"
}

install_jq() {
    local jq_os="$OS"
    [[ "$OS" = "darwin" ]] && jq_os=macos
    install_pinned jq JQ "$JQ_VERSION" \
        "https://github.com/jqlang/jq/releases/download/jq-${JQ_VERSION}/jq-${jq_os}-${ARCH}"
}

install_uv() {
    local target
    case "$OS-$ARCH" in
        linux-amd64) target=x86_64-unknown-linux-gnu ;;
        linux-arm64) target=aarch64-unknown-linux-gnu ;;
        darwin-amd64) target=x86_64-apple-darwin ;;
        darwin-arm64) target=aarch64-apple-darwin ;;
    esac
    install_pinned uv UV "$UV_VERSION" \
        "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-${target}.tar.gz" "uv-${target}/uv"
}

install_kubeconform() {
    install_pinned kubeconform KUBECONFORM "$KUBECONFORM_VERSION" \
        "https://github.com/yannh/kubeconform/releases/download/v${KUBECONFORM_VERSION}/kubeconform-${OS}-${ARCH}.tar.gz" kubeconform
}

install_kubelinter() {
    local kl_arch=""
    [[ "$ARCH" = "arm64" ]] && kl_arch="_arm64"
    install_pinned kube-linter KUBELINTER "$KUBELINTER_VERSION" \
        "https://github.com/stackrox/kube-linter/releases/download/v${KUBELINTER_VERSION}/kube-linter-${OS}${kl_arch}"
}

install_k3d() {
    install_pinned k3d K3D "$K3D_VERSION" \
        "https://github.com/k3d-io/k3d/releases/download/v${K3D_VERSION}/k3d-${OS}-${ARCH}"
}

install_kubectl() {
    install_pinned kubectl KUBECTL "$KUBECTL_VERSION" \
        "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/${OS}/${ARCH}/kubectl"
}

install_actionlint
install_hadolint
install_golangci
install_goftw
install_trivy
install_cosign
install_syft
install_yq
install_jq
install_uv
install_kubeconform
install_kubelinter
install_k3d
install_kubectl

if [[ "$INSTALLED" -eq 1 ]]; then
    echo
    echo "✓ Development tools installed."
fi
