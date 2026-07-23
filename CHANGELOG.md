# Changelog

All notable changes to this project will be documented in this file.

## [0.6.1] — 2026-07-23

### Fixed
- Compatibilité avec `mcp` >= 0.25, qui active par défaut la protection
  anti-DNS-rebinding : le transport n'accepte plus que des `Host` loopback
  tant qu'on ne lui passe pas `allowed_hosts:`. Une app déployée derrière
  son vrai domaine répondait donc `403 Forbidden: Invalid Host header` sur
  toutes les requêtes, lectures comprises, dès la mise à jour de la
  dépendance.
- Nouvelle clé de config `http.allowed_hosts` (liste de noms d'hôtes,
  normalisés en minuscules). Quand elle est renseignée, elle est transmise
  au transport avec `http.allowed_origins` : la protection reste active et
  le domaine public est autorisé. Quand elle est vide, le gem désactive la
  vérification du transport plutôt que de rejeter tout le trafic : l'endpoint
  reste protégé par le bearer token et par `OriginValidationMiddleware`.
- Les mots-clés passés au transport sont désormais filtrés selon la
  signature réellement exposée par la version de `mcp` installée
  (le gemspec accepte `>= 0.13`, dont les transports lèvent `ArgumentError`
  sur un mot-clé inconnu).

## [0.6.0] — 2026-07-23

### Added
- `records.aggregate`: GROUP BY in one call. Takes `group_by`, a
  `function` (count, sum, avg, min, max), optional `field`, the same
  `filters` DSL as `records.list`, an `order` on `value` or `key`, and a
  `limit` clamped to `max_records_per_list`. Answers "top N rows by
  number of child records" without one `records.count` per candidate.
  Group and aggregate columns go through `Authorization#safe_read_fields`,
  and grouping that yields more than 10 000 groups is refused rather than
  pulled into Ruby.
- `select` parameter on `records.list`, `records.get` and
  `records.search`: projection of the returned columns. The projection is
  pushed down to SQL (plus the primary key) so large text columns are
  never read, and it is validated against the read allow-list, so a
  deny-listed column cannot be surfaced through it. Distinct from
  `records.search`'s existing `fields`, which selects the columns that
  are *searched*.

### Changed
- `records.search` uses `ILIKE` on PostgreSQL only and falls back to
  `LIKE` on other adapters, which also makes the tool testable on SQLite.

### Testing
- First test suite for the gem: in-memory SQLite harness covering
  aggregation, ordering, limits, projection and the authorization
  boundaries of both new features.

## [0.5.0] — 2026-05-04

### Added
- `records.create` and `records.update` write tools, gated by the
  per-model `write:` flag in `mcp_rails_nlrai.yml`. Confirmation is
  expected to happen client-side; the gem itself does not implement
  the elicitation / pending-action workflow described in `PHASE_2_PLAN.md`.
  Every write call still goes through `around_request` and is captured
  in the audit log with method, tool name, duration, and status.
- Attribute filtering on writes: only fields visible under the read
  field set are accepted. Denied columns and the primary key are
  dropped silently. This reuses `Authorization#safe_read_fields` so
  there is one source of truth for "which columns are exposed".
- `records.destroy` is intentionally NOT shipped in this release.
  Destructive writes still require the typed-phrase elicitation flow
  documented in `PHASE_2_PLAN.md`.

### Changed
- `ServerBuilder.build_instructions` now describes the actual capability
  set: lists writable models when any are configured, and drops the
  stale "write operations are not yet available" disclaimer.

## [0.4.0] — 2026-04-16

### Security
- `GET /mcp/health` now returns `{"ok": true}` only by default. Previous
  payload (version, server_name, models_exposed) is a fingerprinting
  vector for public deployments. Operators who want the richer output
  for internal dashboards set `http.verbose_health: true`.
- Unknown exceptions in tool handlers are now caught by
  `Tools::Base.safely` and returned as a generic `internal_error` to
  the client. Full detail — exception class, message, top 10 backtrace
  frames — is logged as a `tool_exception` event in the audit log. Stack
  traces and SQL fragments no longer cross the wire.
- `records.list` and `records.count` cap `in` / `not_in` filter arrays
  at 1000 entries. Requests exceeding the cap return `invalid_input`.
  Prevents unbounded `IN` clauses from an authenticated client.

### Docs
- `README.md` — new "Production hardening" section covering rate
  limiting, `allowed_origins` for browser clients, API key rotation,
  and per-model column review.
- `docs/SECURITY.md` — threat model now covers the live HTTP transport
  (threats 9–13: unauth calls, brute force, DNS rebinding, remote
  filesystem writes, fingerprinting) and documents the three Rack
  middlewares, HTTP-context `export.markdown` refusal, and fingerprint
  minimization. Removed stale "HTTP transport is phase-3" note.
- Error code reference now matches the code (`authorization`, not
  `authorization_denied`) and lists the new `internal_error` code.

### Breaking
- If you rely on the old verbose `/mcp/health` payload (internal
  dashboards, CI checks), add `http.verbose_health: true` to your
  config or migrate consumers to `{"ok": true}`.

## [0.3.0] — 2026-04-16

### Added
- Range and set filter operators on `records.list` and `records.count`.
  Filter values can now be either a scalar (exact equality, unchanged) or
  an operator hash:
  `{ "created_at": { "gte": "2026-04-01", "lt": "2026-05-01" } }`.
  Supported operators: `eq`, `ne`, `gt`, `gte`, `lt`, `lte`, `in`, `not_in`.
- `McpRailsNlrai::FilterBuilder` — shared module that validates columns
  against the authorization allow-list, casts values via the column's
  ActiveRecord type (ISO-8601 strings → Time on datetime columns), and
  hands parameterized predicates to Arel.

### Changed
- `records.list` and `records.count` descriptions document the operator
  syntax. Scalar equality filters remain backward compatible.

## [0.2.0] — 2026-04-16

### Added
- HTTP transport via Rails Engine (`mount McpRailsNlrai::Engine => "/mcp"`).
  Exposes `POST/GET/DELETE /mcp` (Streamable HTTP) + `GET /mcp/health` (public).
- `BearerAuthMiddleware` — constant-time Bearer token check, `WWW-Authenticate`
  header on 401, every attempt logged via `AuditLog#log_security`.
- `OriginValidationMiddleware` — opt-in allow-list, defense in depth against
  DNS rebinding. Passthrough when `http.allowed_origins` is empty.
- `RequestContextMiddleware` — marks the request thread as HTTP-sourced so
  tools can adapt their behavior.
- `TransportFactory` — Mutex-protected singleton instantiating `MCP::Server` +
  `StreamableHTTPTransport` once per process.
- Configuration section `http:` with `enabled`, `allowed_origins`,
  `session_idle_timeout`, `stateless` keys.
- `export.markdown` now rejects `path:` when invoked over HTTP (no server-side
  disk writes from remote clients).

### Changed
- Engine routes live in `config/routes.rb` (Rails convention) to avoid
  triggering route finalization during gem load.
- Gemspec packages `config/**/*` so routes ship with the gem.

### Unchanged
- stdio transport (`exe/mcp-rails-nlrai-server`) is untouched — HTTP is additive.

## [0.1.0] — Initial release

### Added
- Gem skeleton, configuration layer with YAML loader and deny-by-default
  authorization
- ActiveRecord introspection (models, columns, associations)
- Path guard preventing directory traversal on export tools
- Audit log via MCP instrumentation hook (stderr + file)
- Read tools: `schema.list_models`, `schema.describe_model`, `records.list`,
  `records.get`, `records.search`, `records.count`, `export.markdown`,
  `audit.recent`
- Stdio executable `mcp-rails-nlrai-server`
- Rails install generator
- Documentation (architecture, security, tools reference, content-ops usage)
