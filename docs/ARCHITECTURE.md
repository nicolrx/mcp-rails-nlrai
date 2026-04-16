# Architecture

## Where the gem sits in the stack

```
┌──────────────────────┐    stdio JSON-RPC    ┌──────────────────────────┐
│ MCP client           │ ───────────────────▶ │ exe/mcp-rails-nlrai-server│
│ (Claude Code, etc.)  │ ◀─────────────────── │  • loads Rails env        │
└──────────────────────┘                      │  • loads config YAML       │
                                              │  • builds MCP::Server      │
                                              └────────────┬───────────────┘
                                                           │
                                                           ▼
                                              ┌──────────────────────────┐
                                              │ Host Rails app            │
                                              │  • ActiveRecord models    │
                                              │  • DB, cache, redis, …    │
                                              └──────────────────────────┘
```

The executable runs as a subprocess of the MCP client. It boots the host
Rails environment in-process, so ActiveRecord queries run against the
same database and with the same code paths as `rails console`.

## Layers inside the gem

```
lib/mcp_rails_nlrai/
├── configuration.rb      — YAML loader + ModelConfig per allowed model
├── introspection.rb      — schema/columns/associations discovery
├── authorization.rb      — deny-by-default checks + field filtering
├── path_guard.rb         — realpath-based allowlist for file writes
├── audit_log.rb          — thread-safe JSON-line audit writer
├── serializers/
│   ├── record.rb         — AR record → Hash (types normalized, fields filtered)
│   └── markdown.rb       — Hash → markdown with YAML frontmatter
├── tools/
│   ├── base.rb           — MCP::Tool subclass + helpers (json_response, safely)
│   └── read/             — the 8 read tools (see TOOLS_REFERENCE.md)
├── server_builder.rb     — composes MCP::Server + installs hooks
└── railtie.rb            — Rails integration (generator registration, autoload)
```

## Request flow

1. Claude Code sends a JSON-RPC call on stdin: `tools/call` with
   `{ name: "records.list", arguments: { … } }`.
2. `MCP::Server` dispatches to the matching `McpRailsNlrai::Tools::Read::*`
   class. The `around_request` hook stamps a monotonic start time.
3. The tool's `call` wraps its body in `safely(server_context:)` which
   rescues the `McpRailsNlrai::Error` hierarchy and `ActiveRecord::RecordNotFound`,
   converting them into structured MCP error responses instead of crashing
   the process.
4. The tool calls `authorization.authorize_read!(model)`. If the model
   isn't in the config (or `read: true` is missing), an
   `AuthorizationError` is raised and logged to the security channel.
5. The tool queries ActiveRecord, runs each record through the record
   serializer (which strips denied fields), and returns a `MCP::Tool::Response`.
6. The `around_request` hook computes the duration and writes one JSON
   line to the audit log: method, tool name, duration, success/error,
   and the (sanitized) arguments.

## Configuration lifecycle

Configuration is loaded exactly twice during a server's lifetime:

- Once at `require config/environment` time, by the Railtie — this gives
  the rest of the app read access to `McpRailsNlrai.configuration` if it
  wants to reference allowed models elsewhere.
- Once by the executable, immediately before building the server. This
  is the authoritative copy: `McpRailsNlrai.configuration = …`.

If the YAML file is missing or malformed, the Railtie swallows the error
(so `rails console` still boots) but the executable fails loudly.

## Tool base class

All tools inherit from `McpRailsNlrai::Tools::Base < MCP::Tool`. The base
class exposes four helpers that are memoized per-request keyed on
`configuration.object_id`:

- `authorization` — the `Authorization` instance
- `introspection` — the `Introspection` instance
- `path_guard` — the `PathGuard` with `export.paths` loaded
- `audit_log` — the `AuditLog` with the file path set
- `serializer` / `markdown_serializer` — the two serializers

This means hot-swapping the configuration in tests is as simple as
reassigning `McpRailsNlrai.configuration`.

## Stdio discipline

The executable wraps `require config/environment` in a block that
redirects `$stdout` to `$stderr`. This prevents Rails initializers,
gem banners, or accidental `puts` calls from injecting non-JSON bytes
into the protocol stream.

After boot, any code path that writes to `$stdout` corrupts the protocol
and kills the session. The audit log, the startup banner, and exceptions
all route to stderr (which the MCP client captures but does not parse).

## Hooks

`ServerBuilder.install_hooks!` wires two global MCP hooks:

- **`around_request`** — measures duration, writes one audit entry per
  call, regardless of success or failure. This is the only place the
  audit log is appended to for regular traffic.
- **`exception_reporter`** — writes a separate `security` audit entry
  when an exception propagates past the tool's `safely` wrapper. Used to
  catch unexpected crashes that the tool didn't handle itself.

## Extension points

- **Extra tools.** `ServerBuilder.build(extra_tools: [MyTool])` appends
  tool classes to the default list. Used by phase-2 write tools and by
  app-specific tools.
- **Configuration object.** The gem never reaches into `Rails.application`
  at runtime — all app-specific behavior flows through the Configuration
  object. A host app can override field deny lists, export paths, and
  audit paths without patching the gem.

## What the gem deliberately does not do

- It does not authenticate the MCP client. Stdio transport inherits
  process isolation from the launching shell (the client spawned the
  server as a child process under a specific user). The API key in the
  config is for the future HTTP transport.
- It does not enforce rate limits. If an agent runs `records.list` in a
  hot loop, you will see it in the audit log — but the server won't stop
  it. Treat the `limits.max_records_per_list` as a correctness bound,
  not a rate limit.
- It does not log to Sentry or any external system. Audit is local file
  only by design — an MCP server often holds credentials that should not
  leave the machine.
