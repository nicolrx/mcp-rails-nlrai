# mcp-rails-nlrai

A Rails engine that exposes your ActiveRecord models to
[Model Context Protocol](https://modelcontextprotocol.io) clients — most
notably Claude Code, but any MCP-capable agent or IDE will work.

Point an AI agent at your Rails app and it can browse, search, filter,
and export records through a safe, auditable interface — no admin panel,
no ad-hoc API, no DB password handed to the agent.

## Why

Most "give the AI access to my data" solutions are either too open
(`ActiveRecord::Base.connection.execute(sql)`) or too closed
(hand-written JSON endpoints, one per query). This gem sits in the
middle:

- **Deny by default.** A model is invisible to clients until you list it
  in `config/mcp_rails_nlrai.yml`. Field-level allow/deny on top.
- **Read tools, then write tools.** Phase 1 ships eight read tools.
  Phase 2 adds `create`/`update`/`destroy` gated behind MCP elicitation
  and typed confirmation phrases for destructive calls.
- **Two transports.** stdio for local dev (launched as a subprocess by
  the MCP client), Streamable HTTP over a mounted Rails Engine for
  remote access to staging/production.
- **Audited.** Every call — success, failure, authz denial — is one JSON
  line in `log/mcp_rails_nlrai_audit.log`.

## Requirements

- Ruby ≥ 3.2
- Rails ≥ 7.0
- PostgreSQL (required — `records.search` uses `ILIKE`)

## Install

### 1. Add the gem

```ruby
# Gemfile
gem "mcp-rails-nlrai",
    git: "https://github.com/nicolrx/mcp-rails-nlrai.git",
    branch: "main",
    require: "mcp_rails_nlrai"
```

```bash
bundle install
```

### 2. Run the install generator

```bash
bin/rails generate mcp_rails_nlrai:install
```

This creates:

- `config/mcp_rails_nlrai.yml` — the authorization config (commit it).
- `config/mcp_rails_nlrai.README.md` — the threat model reminder.
- Appends `tmp/mcp_exports` and `log/mcp_rails_nlrai_audit.log` to
  `.gitignore`.

### 3. Generate an API key

```bash
echo "MCP_RAILS_NLRAI_API_KEY=$(openssl rand -hex 32)" >> config/application.yml
```

(adapt to your env var setup — Figaro, dotenv, Rails credentials,
Heroku `config:set`, Kamal secrets, …)

### 4. Expose your first model

Open `config/mcp_rails_nlrai.yml` and uncomment something like:

```yaml
server_name: my-app-mcp

auth:
  api_key: <%= ENV["MCP_RAILS_NLRAI_API_KEY"] %>

limits:
  max_records_per_list: 200

audit_log:
  enabled: true
  path: log/mcp_rails_nlrai_audit.log

export:
  paths:
    - tmp/mcp_exports

models:
  Article:
    read: true
    write: false
    fields:
      allow: all
      deny:
        - internal_notes
    searchable:
      - title
      - body

  User:
    read: true
    write: false
    fields:
      deny:
        - encrypted_password
        - reset_password_token
        - confirmation_token
        - remember_token
        - current_sign_in_ip
        - last_sign_in_ip
    searchable:
      - email
```

Rule of thumb: if dumping a column to a gist would embarrass you, add
it to `fields.deny`. For every new model, review every column.

## Connect a client

You've got two options: stdio for local development (Claude Code launches
the server as a subprocess) or HTTP for remote access (server runs inside
your Rails app).

### Option A — stdio (local dev)

Add this to `~/.claude.json`:

```json
{
  "mcpServers": {
    "my-app-mcp": {
      "command": "bundle",
      "args": ["exec", "mcp-rails-nlrai-server"],
      "cwd": "/absolute/path/to/your/rails/app",
      "env": {
        "RAILS_ENV": "development",
        "MCP_RAILS_NLRAI_API_KEY": "<same key as above>"
      }
    }
  }
}
```

Restart Claude Code. The server boots your Rails app, opens a DB
connection, and serves JSON-RPC on stdin/stdout.

### Option B — HTTP (remote / production)

Mount the engine in `config/routes.rb`:

```ruby
Rails.application.routes.draw do
  mount McpRailsNlrai::Engine => "/mcp"
  # ...
end
```

Enable HTTP in `config/mcp_rails_nlrai.yml`:

```yaml
http:
  enabled: true
  # Host names this server answers on. Declare your public domain: mcp >= 0.25
  # validates the Host header and accepts loopback only unless it is listed.
  # Leaving this empty disables that transport check (bearer auth and
  # OriginValidationMiddleware still apply).
  allowed_hosts: ["my-app.example.com"]
  # Leave empty for CLI clients. Add origins to harden browser-based use.
  allowed_origins: []
  # If you run behind a proxy that buffers SSE (Cloudflare, some CDNs),
  # enable stateless mode. You lose server-initiated notifications but
  # reads work fine.
  stateless: false
```

Deploy. Then register the server in `~/.claude.json`:

```json
{
  "mcpServers": {
    "my-app-mcp": {
      "type": "http",
      "url": "https://my-app.example.com/mcp",
      "headers": {
        "Authorization": "Bearer <MCP_RAILS_NLRAI_API_KEY>"
      }
    }
  }
}
```

Health check: `GET /mcp/health` returns `{"ok": true}` (unauthenticated,
safe for load balancers). Enable `http.verbose_health: true` only on
private dashboards — verbose output leaks gem version and model count.

### Production hardening

Before exposing the mount on the public internet:

- **Rate-limit the mount.** Bearer auth is constant-time and the token
  is 256 bits (`openssl rand -hex 32`) so brute force is infeasible, but
  the gem does not rate-limit by itself. Front it with
  [Rack::Attack](https://github.com/rack/rack-attack), Cloudflare, or
  your WAF so `/mcp/*` gets throttled by IP.
- **Declare `http.allowed_hosts`.** With the public domain listed, the
  transport's DNS-rebinding check stays on and only that Host is served.
  An empty list turns the check off — the deployment keeps working, but
  one protection layer less.
- **Configure `http.allowed_origins`** if any MCP client reaches the
  server from a browser context. Leaving the list empty is fine for CLI
  clients (they don't send `Origin`) but opens DNS-rebinding risk for
  browser-based clients.
- **Rotate the API key** on a schedule and whenever a machine that had
  it is decommissioned. Every failed auth attempt is audited in
  `log/mcp_rails_nlrai_audit.log` — ship that log to your SIEM.
- **Review every column of every exposed model** before declaring
  `read: true`. Deny-by-default stops model leaks; `fields.deny` stops
  column leaks. Misconfigured `fields.allow: all` on a `User` table is
  the likeliest real-world failure mode.

### Verify

Ask the agent:

> "List the models exposed via the MCP server."

It should call `schema.list_models` and return the models you declared.

## Tools

Phase 1 (shipping):

| Tool | Purpose |
|------|---------|
| `schema.list_models` | What's exposed, with read/write flags |
| `schema.describe_model` | Columns, types, associations for one model |
| `records.list` | Paginated list with filters, ordering, includes |
| `records.get` | Single record by primary key |
| `records.search` | Full-text search over declared `searchable` columns |
| `records.count` | Count with filters (same operators as `list`) |
| `records.aggregate` | GROUP BY one column with count/sum/avg/min/max |
| `export.markdown` | Serialize a record to a markdown file in an allow-listed path |
| `audit.recent` | Tail the audit log — useful for debugging authz denials |

`records.list`, `records.get` and `records.search` accept `select` to
choose the returned columns. The projection is pushed down to SQL, so
large text columns are never read:

```json
{ "model": "Post", "filters": { "video_id": null }, "select": ["id", "title", "slug"] }
```

`records.aggregate` answers "top N by number of X" in one call instead of
one `records.count` per candidate:

```json
{ "model": "PostRead", "group_by": "post_id", "function": "count",
  "order": "value desc", "limit": 30 }
```

Returns `groups: [{ "key": 1, "value": 2398 }, …]` plus `total_groups`.
Grouping on a column with more than 10 000 distinct values is refused —
narrow it with `filters` first.

Filter operators for `records.list` / `records.count` / `records.aggregate`:

```json
{
  "published": true,
  "created_at": { "gte": "2026-01-01", "lt": "2026-02-01" },
  "category_id": { "in": [1, 2, 3] }
}
```

Supported: `eq`, `ne`, `gt`, `gte`, `lt`, `lte`, `in`, `not_in`.

Full reference: [`docs/TOOLS_REFERENCE.md`](docs/TOOLS_REFERENCE.md).

## Security

- **Every model is invisible until declared.** Forgetting to uncomment
  `Article` is safer than forgetting to deny a column.
- **Field-level deny lists always win**, even if the agent names the
  column explicitly.
- **HTTP transport requires a Bearer token**, compared constant-time.
  Failed attempts are audited.
- **`export.markdown` rejects paths outside `export.paths`**; `..` and
  symlinks are normalized before the check. Over HTTP, `path:` is
  rejected entirely (no server-side disk writes from remote clients).
- **Errors sent to clients are generic** (`code: invalid_input`). Stack
  traces and SQL go to the audit log.

Full threat model: [`docs/SECURITY.md`](docs/SECURITY.md).

## Configuration reference

Full annotated config: [`lib/generators/mcp_rails_nlrai/templates/mcp_rails_nlrai.yml.erb`](lib/generators/mcp_rails_nlrai/templates/mcp_rails_nlrai.yml.erb).

Key sections:

| Key | What it does |
|-----|--------------|
| `server_name` | Name advertised in MCP `initialize` — shown in the client UI |
| `auth.api_key` | Bearer token for HTTP. Ignored on stdio (process isolation). |
| `http.enabled` | Turn on Streamable HTTP. Requires the engine mount. |
| `http.stateless` | Disable session tracking. Use when behind SSE-buffering proxies. |
| `limits.max_records_per_list` | Hard cap for `records.list`, clamps user-requested limits |
| `audit_log.path` | Where the JSONL audit log goes |
| `export.paths` | Allow-list for `export.markdown` (relative to Rails root) |
| `models.<Name>.read` | Enable read tools for this model |
| `models.<Name>.fields.allow` / `deny` | Column allow/deny — `deny` always wins |
| `models.<Name>.searchable` | Columns exposed to `records.search` |

## Upgrading

Pin a tag or branch in your Gemfile and run `bundle update mcp-rails-nlrai`.
New versions may add config keys with sensible defaults — the
changelog calls out migrations when required.

## Status

- **Phase 1 (read tools):** shipping. See the `records.*`, `schema.*`,
  `export.markdown`, `audit.recent` tools above.
- **Phase 2 (write tools):** planned. `records.create / update / destroy`
  gated behind MCP
  [elicitation](https://modelcontextprotocol.io/specification/2025-06-18/server/elicitation)
  and, for destructive calls, a typed confirmation phrase.

## Documentation

- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — how the layers fit together.
- [`docs/SECURITY.md`](docs/SECURITY.md) — threat model, controls,
  what the gem does and does not protect against.
- [`docs/TOOLS_REFERENCE.md`](docs/TOOLS_REFERENCE.md) — every tool, its
  inputs, outputs, and failure modes.

## License

MIT.
