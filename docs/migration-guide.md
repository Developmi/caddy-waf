# Migrating production apps from a deprecated WAF

Lessons from moving production apps behind caddy-waf. It covers what goes wrong
in the move itself; for the features, see the [README](../README.md), and for rule
tuning, the [TUNING guide](../TUNING.md). Work one site at a time and keep the old
setup running until the new one has passed the checks below.

## 1. Plan

1. Start from the current `Caddyfile.example` (or `deploy/systemd/Caddyfile.systemd`)
   and set `SITE_ADDRESS`, `BACKEND_UPSTREAM` and `ACME_EMAIL`. Do not port the old
   configuration line by line.
2. Write down what the old setup enforces (section 2) before you switch it off.
3. Cut over one site, watch it, then the next. Keep the WAF in `DetectionOnly`
   until section 5 says otherwise.

## 2. Compare before and after

A rewrite silently drops controls that lived in the old configuration. Make two
lists, old and new, and tick each line. The ones most often lost:

- [ ] **Client certificate check for Cloudflare** (`tls_client_auth`, Authenticated
      Origin Pulls). See section 4.
- [ ] `Content-Security-Policy`, `Referrer-Policy`, `Permissions-Policy`, HSTS.
- [ ] `X-Frame-Options`: the example sends `DENY`. An app that embeds its own pages
      in a frame (previews, editors, consoles) breaks; use `SAMEORIGIN` for that
      site, with `frame-ancestors 'self'` in its CSP.
- [ ] Rate limits, and the key they use (section 3).
- [ ] Upload size limits and timeouts (`response_header_timeout` in
      `upstream_resilience`, body limits).
- [ ] IP allow and deny lists, basic auth on admin paths, redirects, `www` hosts.
- [ ] Headers the app relies on (`X-Forwarded-*`, custom headers).

Then compare the responses, not only the files: request the same URL on the old
and the new site and diff the headers (`curl -sI`).

## 3. Behind Cloudflare or another proxy

- Enable the `trusted proxy` block of the Caddyfile. Without it, `{client_ip}` is the
  proxy and every visitor shares one rate limit quota. Never key on `{remote_host}`
  (the image's built-in default Caddyfile does; always mount your own).
- Use one rate limit zone per site, each with its own name, sized for that app. A
  single page load of a heavy UI can make hundreds of requests, so the default
  100 per minute locks out a normal user. Read the busiest client in your logs,
  then set the quota above it (Example 5 of `Caddyfile.example`).

## 4. Authenticated Origin Pulls

`origin_pull_auth` in the example makes the origin accept only Cloudflare.

- The CA is Cloudflare's **Authenticated Origin Pull CA**, not the Origin CA root
  that signs origin certificates. With the wrong one every request fails.
- Turn it on for one site first. Then check from outside that a request **without**
  the certificate is refused (`curl -k --resolve site:443:<origin-ip> https://site/`
  must fail), and that the site works through Cloudflare.

## 5. Detection first, then blocking

1. Run with `SecRuleEngine DetectionOnly` and read the audit log (`waf_rule_id` in
   each line; see [incident response](incident-response.md)).
2. Detection that nobody reads protects nothing. Before you rely on it, alert on
   the audit log (for example a count of rules per path per hour) or schedule a
   daily review.
3. Expect false positives from: signed file URLs (Rails `active_storage`), webhook
   endpoints (rule 932370), and rich-text or JSON fields. Exclude **one rule for one
   path**, taken from the log (the `exclusion` block in the example), never a
   whole family.
4. Move to `On` site by site, applying that site's exclusions first.
5. The CRS does not know the flaws of your apps. While you update a vulnerable app,
   add a virtual patch for its exact path (the `virtual patch` block in the
   example). It is a stopgap, not a fix.

## 6. Request headers with underscores

Caddy drops request headers whose name contains an underscore
(`api_access_token`) before any handler sees them. It logs this at debug level
only, so the symptom is a `401` from the backend and nothing in the logs.

- Have clients send the hyphenated name (`Api-Access-Token`).
- `expected_underscore_headers` (experimental) keeps the listed names, but then the
  hyphenated variant of each listed name is dropped. Use one form per client, and
  test both.
- Find callers that still send underscores in the old access log before the cutover.

## 7. After the cutover

A `200` on the home page proves little. For each app:

- [ ] The audit log is written and reaches wherever you keep it, and retention is
      defined (how long, where, who can read it).
- [ ] WebSockets answer a real `101` (`curl -i` with the upgrade headers), not `200`.
- [ ] File uploads of realistic size, and signed file downloads.
- [ ] Incoming webhooks from each provider.
- [ ] Each app opened in a real browser, with the console open (CSP and frame errors
      show up only there).
- [ ] A request without the Cloudflare client certificate is refused (section 4).
- [ ] Rate limiting: one client at the limit gets `429` while another still gets `200`.
- [ ] Rollback is ready: the old setup still runs and DNS or the tunnel can switch
      back.
