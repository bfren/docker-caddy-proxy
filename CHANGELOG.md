# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.1.4] - 2027-01-02

### Changed

- The list of AI training crawlers is updated to
  [ai.robots.txt v2.4](https://github.com/ai-robots-txt/ai.robots.txt/releases/tag/v2.4) (was v2.0). With
  `BF_PROXY_BLOCK_AI_BOTS=1`, ElevenlabsCrawler, Hunyuan, MoonshotBot and YiBot are now blocked too.

### Security

- Base image updated to `bfren/alpine-s6` [7.1.4](https://github.com/bfren/docker-alpine-s6/blob/v7.1.4/CHANGELOG.md),
  which fixes three vulnerabilities in BusyBox: CVE-2025-60876 and CVE-2026-124747 in `wget`, and CVE-2026-38755 in
  `ash`. `wget` now refuses URLs containing unencoded spaces or control characters, and `ash` stops with an error when
  function calls are nested 1,000 deep.

## [2.1.3] - 2026-12-24

### Security

- Files in `/sites` are now readable only by their owner, `www` (UID 1000), as in `/ssl`. Before, any user on the host
  could read them, including the password hashes of sites with `auth` and any secrets in your own routes
  ([rivendell#163](https://github.com/bfren/rivendell/issues/163)).

  Existing files are changed when the new image starts. If another user on the host reads or edits them (e.g. a backup
  job), run it as UID 1000 or root.

## [2.1.2] - 2026-12-23

### Changed

- Base image updated to `bfren/alpine-s6` [7.1.3](https://github.com/bfren/docker-alpine-s6/blob/v7.1.3/CHANGELOG.md),
  which includes `tzdata`, so setting `BF_TZ` no longer needs network access when the container starts. Caddy stays on
  2.11.9.

### Security

- The cron job that updates the PEM files every 15 minutes runs as `www` instead of root
  ([docker-alpine-s6#228](https://github.com/bfren/docker-alpine-s6/issues/228)).

## [2.1.1] - 2026-12-23

### Fixed

- Sites with `auth` no longer take about a second longer to answer every request. Caddy checked the password against its
  bcrypt hash each time - it now remembers the result, so only the first request is slow. Caddy keeps the passwords
  people log in with in memory to do this.

  Starting the new image regenerates the configuration, so there is nothing else to do - except for domains with
  `"custom": true`, whose files are left alone. For those, add `"hash_cache": {}` to `http_basic` in
  `/sites/<primary>.json` and run `proxy-regenerate`.

## [2.1.0] - 2026-12-22

### Added

- `userHeader` in `conf.json` sends the logged-in user's name to the upstream in a request header, for apps that trust
  one from the proxy (e.g. `"userHeader": "X-Authentik-Username"`). It replaces any value the browser sends, and
  requires `auth`. It is off by default, so existing domains don't change.

### Changed

- The `$schema` written into a generated or converted `conf.json` is now
  `https://schemas.bfren.dev/docker/caddy-proxy/domains/2026-12.json`, which adds `userHeader`. The 2026-11 schema still
  works, but editors using it flag `userHeader` as unknown - change `$schema` in your `conf.json` before using it.

## [2.0.9] - 2026-12-21

### Changed

- Base image updated to `bfren/alpine-s6` [7.1.2](https://github.com/bfren/docker-alpine-s6/blob/v7.1.2/CHANGELOG.md),
  which moves to Nushell 0.118.0. Your own Nushell scripts may need changes - see that changelog. Caddy stays on 2.11.9.

## [2.0.8] - 2026-12-16

### Security

- Base image updated to `bfren/alpine-s6` [7.1.1](https://github.com/bfren/docker-alpine-s6/blob/v7.1.1/CHANGELOG.md),
  which moves to Alpine 3.25.1 and fixes a use-after-free in BusyBox `awk` (CVE-2026-38753). Caddy stays on 2.11.9.

## [2.0.7] - 2026-12-06

### Changed

- Base image updated to `bfren/alpine-s6` [7.1.0](https://github.com/bfren/docker-alpine-s6/blob/v7.1.0/CHANGELOG.md),
  which moves from Alpine 3.24 to 3.25, `bfren/alpine` 4.1.0 and BusyBox 1.38.0.

## [2.0.6] - 2026-12-03

### Changed

- Base image updated to `bfren/alpine-s6` [7.0.4](https://github.com/bfren/docker-alpine-s6/blob/v7.0.4/CHANGELOG.md),
  which adds `bf pkg install --fallback-revision` and `bf pkg installed`.

## [2.0.5] - 2026-11-25

### Added

- `docker-compose.yml` - the Quickstart example as a file you can copy.

### Changed

- Base image updated to `bfren/alpine-s6` 7.0.3, which rebuilds BusyBox, figlet and Nushell without changing
  their versions - see the [Alpine + S6 changelog](https://github.com/bfren/docker-alpine-s6/blob/main/CHANGELOG.md).

### Fixed

- README: rewrote the instructions for delegating the DNS challenge from another DNS provider, with a complete
  example - including the CNAME the proxy domain needs, that aliases use the primary's name, and a wildcard and the
  same name without `*.` having to be in the same domain.
- README: corrected why `BF_PROXY_DNS_PROPAGATION_DELAY` is needed and what `BF_PROXY_DNS_RESOLVERS` changes.
- README: simpler step-by-step instructions for the Quickstart, adding your own routes to a domain, and keeping the
  Hetzner token in a `.env` file, and a usage example for every helper command.
- README: the migration steps now use the Quay.io image, like the rest of the examples.

## [2.0.4] - 2026-11-11

### Changed

- The `$schema` written into a generated or converted `conf.json` is now the pinned
  `https://schemas.bfren.dev/docker/caddy-proxy/domains/2026-11.json`.

### Deprecated

- The old schema URL (`https://raw.githubusercontent.com/bfren/docker-caddy-proxy/main/proxy-conf-schema.json`)
  still works, but `proxy-conf-schema.json` will be removed in 3.0.0 - change `$schema` in your `conf.json` to the
  new URL.

## [2.0.3] - 2026-11-10

### Changed

- Base image updated to `bfren/alpine-s6` 7.0.2, which updates Nushell to 0.117.0 (your own Nushell scripts may
  need changes), keeps the container starting when `BF_TZ` cannot be set, and no longer hides `CURRENT_FILE` and
  `FILE_PWD` from services - see the
  [Alpine + S6 changelog](https://github.com/bfren/docker-alpine-s6/blob/main/CHANGELOG.md).

## [2.0.2] - 2026-11-06

### Changed

- Base image updated to `bfren/alpine-s6` 7.0.1, which moves to Alpine 3.24.4 (with security fixes) and rebuilds
  BusyBox, figlet and Nushell - see the
  [Alpine + S6 changelog](https://github.com/bfren/docker-alpine-s6/blob/main/CHANGELOG.md).

### Fixed

- The build information shows the Caddy version again - recording the ai.robots.txt version stopped it being shown.

## [2.0.1] - 2026-11-05

### Changed

- Caddy updated to [2.11.9](https://github.com/caddyserver/caddy/releases/tag/v2.11.9), which fixes a regression in
  2.11.8 that stopped PHP directory indexes (e.g. `/wp-admin/`) being served, and includes FastCGI security fixes.
  FastCGI requests whose script path is ambiguous now get `400`, and FastCGI `env` values take precedence over
  request headers. A conflicting `client_auth` across site blocks is now a Caddyfile error.

## [2.0.0] - 2026-11-05

### Added

- `proxy-dns` checks the public DNS records needed to issue certificates: A / AAAA records for the http challenge,
  `_acme-challenge` CNAMEs for the dns challenge, and CAA records allowing Let's Encrypt.

### Changed

- **Breaking:** base image updated to `bfren/alpine-s6` 7.0.0 - see the
  [Alpine + S6 changelog](https://github.com/bfren/docker-alpine-s6/blob/main/CHANGELOG.md).
  `bf env set` must now run as root.
- Caddy updated to [2.11.8](https://github.com/caddyserver/caddy/releases/tag/v2.11.8), which includes security
  fixes. Requests with an invalid host (e.g. `..`) are now rejected with `400`, and responses are compressed even
  when the request sends `Cache-Control: no-transform`.
- The Caddy build stage now uses `quay.io/bfren-bin/caddy` instead of `caddy` from Docker Hub.
- Images are built and published by the shared `bfren/docker` build workflow (`build.yml`), replacing the separate
  `dev.yml` and `publish.yml` workflows.

### Security

- `auth` in `conf.json` must be `true`, `false` or a list of user names. Anything else (e.g. `"auth": "fred"` instead
  of `["fred"]`) was treated as `true`, letting every user in - it is now a configuration error.

[2.1.4]: https://github.com/bfren/docker-caddy-proxy/compare/v2.1.3...v2.1.4
[2.1.3]: https://github.com/bfren/docker-caddy-proxy/compare/v2.1.2...v2.1.3
[2.1.2]: https://github.com/bfren/docker-caddy-proxy/compare/v2.1.1...v2.1.2
[2.1.1]: https://github.com/bfren/docker-caddy-proxy/compare/v2.1.0...v2.1.1
[2.1.0]: https://github.com/bfren/docker-caddy-proxy/compare/v2.0.9...v2.1.0
[2.0.9]: https://github.com/bfren/docker-caddy-proxy/compare/v2.0.8...v2.0.9
[2.0.8]: https://github.com/bfren/docker-caddy-proxy/compare/v2.0.7...v2.0.8
[2.0.7]: https://github.com/bfren/docker-caddy-proxy/compare/v2.0.6...v2.0.7
[2.0.6]: https://github.com/bfren/docker-caddy-proxy/compare/v2.0.5...v2.0.6
[2.0.5]: https://github.com/bfren/docker-caddy-proxy/compare/v2.0.4...v2.0.5
[2.0.4]: https://github.com/bfren/docker-caddy-proxy/compare/v2.0.3...v2.0.4
[2.0.3]: https://github.com/bfren/docker-caddy-proxy/compare/v2.0.2...v2.0.3
[2.0.2]: https://github.com/bfren/docker-caddy-proxy/compare/v2.0.1...v2.0.2
[2.0.1]: https://github.com/bfren/docker-caddy-proxy/compare/v2.0.0...v2.0.1
[2.0.0]: https://github.com/bfren/docker-caddy-proxy/compare/v1.0.7...v2.0.0
