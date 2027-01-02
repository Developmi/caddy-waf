# Build Stage
# caddy:2.11.9-builder pinned to its multi-arch index digest (tag comment for readability)
FROM caddy:2.11.9-builder@sha256:409a9e515de42fb07fda78ac23b0c37f75d6a039858c399cad3de5c1c97eeeeb AS builder

ENV GOTOOLCHAIN=go1.27.5

# Build args for deterministic plugin references.
# caddy-crowdsec-bouncer: https://github.com/hslatman/caddy-crowdsec-bouncer (pinned by commit SHA,
# v0.15.2 plus the fix that stops following LAPI redirects; only the http module, no layer4)
# coraza-caddy: https://github.com/corazawaf/coraza-caddy/releases/tag/v2.7.1
# caddy-ratelimit: https://github.com/mholt/caddy-ratelimit (no release tags beyond v0.1.0 - pinned by commit SHA)
# caddy-dns/cloudflare: https://github.com/caddy-dns/cloudflare/releases/tag/v0.2.4
ARG CORAZA_CADDY_REF=v2.7.1
ARG CADDY_RATELIMIT_REF=5625512
ARG CADDY_DNS_CLOUDFLARE_REF=v0.2.4
ARG CADDY_CROWDSEC_REF=ec11037

# Build Caddy with fully pinned plugin refs and security replacements.
# kaptinlin/jsonschema stays on the version coraza is built against: the CrowdSec
# library pulls a newer one that coraza v3.9.0 does not compile with.
RUN xcaddy build \
    --with github.com/corazawaf/coraza-caddy/v2@${CORAZA_CADDY_REF} \
    --with github.com/mholt/caddy-ratelimit@${CADDY_RATELIMIT_REF} \
    --with github.com/caddy-dns/cloudflare@${CADDY_DNS_CLOUDFLARE_REF} \
    --with github.com/hslatman/caddy-crowdsec-bouncer/http@${CADDY_CROWDSEC_REF} \
    --replace github.com/corazawaf/coraza/v3=github.com/corazawaf/coraza/v3@v3.9.0 \
    --replace golang.org/x/net=golang.org/x/net@v0.65.0 \
    --replace github.com/go-jose/go-jose/v4=github.com/go-jose/go-jose/v4@v4.1.9 \
    --replace github.com/klauspost/compress=github.com/klauspost/compress@v1.21.0 \
    --replace github.com/kaptinlin/jsonschema=github.com/kaptinlin/jsonschema@v0.4.6

# Final Stage
# caddy:2.11.9 pinned to its multi-arch index digest (tag comment for readability)
FROM caddy:2.11.9@sha256:4851e54a46b206517c574821bb5cc67f170d2156041e9fbc4c9193b45e84a75b
SHELL ["/bin/ash", "-eo", "pipefail", "-c"]

# Container metadata
LABEL org.opencontainers.image.authors="Miguel Lozano <miguel@developmi.com>"
LABEL org.opencontainers.image.source="https://github.com/Developmi/caddy-waf"
LABEL org.opencontainers.image.description="Production-ready Caddy web server with Coraza WAF and OWASP CRS"
LABEL org.opencontainers.image.licenses="MIT"
LABEL org.opencontainers.image.title="caddy-waf"
LABEL org.opencontainers.image.vendor="Developmi"
LABEL org.opencontainers.image.version="3.11.0"
LABEL maintainer="Miguel Lozano"
LABEL vendor="Developmi"
LABEL version="3.11.0"
LABEL waf.coraza.version="2.7.1"
LABEL waf.owasp-crs.version="4.32.0"

# Copy the custom binary
COPY --from=builder /usr/bin/caddy /usr/bin/caddy

# Upgrade all base image packages - pulls current Alpine 3.24 security fixes
# (openssl/libssl, musl, busybox, zlib, ca-certificates, curl, c-ares, ...)
# APK_REFRESH is a cache-buster: CI passes a per-run value so the layer is never reused.
ARG APK_REFRESH=local
RUN echo "apk refresh ${APK_REFRESH}" && apk upgrade --no-cache

# --- WAF SETUP ---

# Validate this checksum from Coraza upstream before each release.
ARG CORAZA_CONF_SHA256=14750aebad9112474f89039d74a0ca3c6d7cb24256c100751dc77bc1102a2a30

# Install dependencies, download CRS and configure WAF in a single layer
# DL3018 ignored: exact apk revisions rot as Alpine rotates them; the base image is
# digest-pinned, wget/tar are removed again, and every download is SHA256-verified.
# hadolint ignore=DL3018
RUN mkdir -p /etc/caddy/owasp-crs /tmp/downloads && \
    # Ensure wget and tar are available (Alpine base includes them)
    apk add --no-cache wget tar && \
    # Download OWASP CRS v4.32.0 source archive with SHA256 verification
    wget -q -O /tmp/downloads/coreruleset.tar.gz https://github.com/coreruleset/coreruleset/archive/refs/tags/v4.32.0.tar.gz && \
    # Verify SHA256 checksum
    echo "6cb21128c6e8099f701711bea446ebd2ecb0a3e8e8685339ef08252fb76df3ad  /tmp/downloads/coreruleset.tar.gz" | sha256sum -c - && \
    tar xzf /tmp/downloads/coreruleset.tar.gz -C /etc/caddy/owasp-crs --strip-components=1 && \
    rm -f /tmp/downloads/coreruleset.tar.gz && \
    # Prepare CRS Setup file
    cp /etc/caddy/owasp-crs/crs-setup.conf.example /etc/caddy/owasp-crs/crs-setup.conf && \
    # Download base Coraza configuration v3.9.0
    wget -q -O /tmp/downloads/coraza.conf https://raw.githubusercontent.com/corazawaf/coraza/v3.9.0/coraza.conf-recommended && \
    echo "$CORAZA_CONF_SHA256  /tmp/downloads/coraza.conf" | sha256sum -c - && \
    mv /tmp/downloads/coraza.conf /etc/caddy/coraza.conf && \
    rm -rf /tmp/downloads && \
    # Clean apk cache and remove temporary packages
    apk del wget tar && \
    rm -rf /var/cache/apk/* && \
    # Verify critical files exist
    test -f /usr/bin/caddy && \
    test -f /etc/caddy/coraza.conf && \
    test -f /etc/caddy/owasp-crs/crs-setup.conf

## Adjust permissions for non-privileged caddy user (UID 1337, GID 1337)
RUN mkdir -p /data/logs /data/caddy /config/caddy && \
    chown -R 1337:1337 /etc/caddy/owasp-crs /etc/caddy/coraza.conf /data /config && \
    chmod -R 755 /etc/caddy/owasp-crs && \
    chmod 644 /etc/caddy/coraza.conf

# Default Caddyfile - ACTIVE WAF baseline (DetectionOnly).
# The image CMD runs `caddy run --config /etc/caddy/Caddyfile`, so the loaded
# default is this file; Caddyfile.default is the reference copy. Replace both
# with a volume mount (/etc/caddy/Caddyfile) for real deployments.
RUN cat > /etc/caddy/Caddyfile.default <<'EOF'
# Default Caddyfile - replace with volume mount
{
    # Zero-trust default: admin API bound to loopback only (Caddy default).
    # Bind to 0.0.0.0:2019 ONLY inside an isolated Docker network when the
    # caddy-waf-ui or observability scraping requires it - never host-published.
    admin localhost:2019

    order coraza_waf first
    order rate_limit before basicauth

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

            # Default mode for new deployments: monitor first, then enforce.
            SecRuleEngine DetectionOnly
            # Coraza v3.9.0: RelevantOnly audits every transaction matched by a
            # log/auditlog rule. Keeping full audit records remains essential for
            # investigation; evaluate log rotation/pruning rigorously per WAF use case.
            SecAuditEngine RelevantOnly
            SecAuditLog /data/logs/coraza-audit.log
            SecAuditLogFormat JSON
            SecAuditLogParts ABCDEFGHIJKZ
        `
    }
}

(security_headers) {
    header {
        # Information disclosure suppression
        -Server
        -X-Powered-By
        -X-AspNet-Version

        # HTTP Security Headers
        Strict-Transport-Security "max-age=31536000; includeSubDomains; preload"
        X-Content-Type-Options "nosniff"
        X-Frame-Options "DENY"
        Referrer-Policy "strict-origin-when-cross-origin"
        Permissions-Policy "camera=(), microphone=(), geolocation=(), payment=()"
        X-Permitted-Cross-Domain-Policies "none"

        # Content Security Policy (OWASP secure baseline)
        Content-Security-Policy "default-src 'self'; object-src 'none'; base-uri 'self'; frame-ancestors 'none'; form-action 'self';"
    }
}

(rate_limiting) {
    rate_limit {
        zone default {
            key {remote_host}
            events 100
            window 1m
        }
    }
}

:80 {
    import waf
    import security_headers
    import rate_limiting

    # Native perimeter hardening: block sensitive files and dotfiles (defense in depth)
    @sensitive_paths {
        path /.git* /.env* /.aws* /.docker* *.sql *.htpasswd *.bak *.conf
    }
    respond @sensitive_paths "Forbidden" 403

    respond "Caddy WAF is running"
}
EOF

# Baked default config, validation, permissions, and release gate
RUN cp /etc/caddy/Caddyfile.default /etc/caddy/Caddyfile && \
    caddy validate --config /etc/caddy/Caddyfile.default --adapter caddyfile && \
    chown -R 1337:1337 /data /config && \
    grep -q 'coraza_waf' /etc/caddy/Caddyfile && \
    grep -q 'SecRuleEngine DetectionOnly' /etc/caddy/Caddyfile && \
    grep -q 'SecAuditLog /data/logs/coraza-audit.log' /etc/caddy/Caddyfile && \
    (id -u caddy >/dev/null 2>&1 || (addgroup -g 1337 -S caddy && adduser -u 1337 -S caddy -G caddy))

# Switch to non-privileged user (UID 1337)
USER 1337:1337

# Expose ports
EXPOSE 80 443 443/udp

# Define volumes for persistent data
VOLUME ["/data", "/config"]

# Health check - verify Caddy admin /metrics endpoint responds (JSON form, DL3025 compliant)
# Uses curl (present in the image) instead of busybox wget (resolves localhost to ::1 and fails)
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
    CMD ["curl", "-fs", "http://127.0.0.1:2019/metrics"]