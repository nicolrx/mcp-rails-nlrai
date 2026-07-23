# Tools reference — Phase 1 (read)

Every tool returns an `MCP::Tool::Response` with two parts:

- **`content`** — one or two human-readable text entries (short summary
  first, optional full payload second).
- **`structured_content`** — a JSON object conforming to the `output_schema`
  declared on the tool. This is the authoritative payload for
  programmatic consumption.

On failure, the response sets `error: true`, `content` is a single text
entry with a generic message, and `structured_content` carries:

```json
{ "error": true, "code": "<code>", "message": "<safe text>" }
```

where `<code>` is one of `authorization_denied`, `path_violation`,
`invalid_input`, `not_found`, `tool_error`.

---

## schema.list_models

**Title:** List exposed models
**Annotations:** read-only, idempotent, closed-world

**Input:** none.

**Output:**
```jsonc
{
  "models": [
    {
      "name": "Article",
      "table_name": "articles",
      "read": true,
      "write_actions": [],
      "primary_key": "id"
    },
    …
  ],
  "total": 12
}
```

Use this as the first call in any session to see what's available.

---

## schema.describe_model

**Title:** Describe a model
**Annotations:** read-only, idempotent, closed-world

**Input:**
```jsonc
{ "name": "Article" }   // required
```

**Output:**
```jsonc
{
  "name": "Article",
  "table_name": "articles",
  "primary_key": "id",
  "read": true,
  "write_actions": [],
  "columns": [
    { "name": "id", "type": "integer", "sql_type": "bigint",
      "null": false, "default": null, "primary": true },
    …
  ],
  "associations": [
    { "name": "category", "macro": "belongs_to", "class_name": "Category",
      "foreign_key": "category_id", "polymorphic": false, "through": null },
    …
  ],
  "validations": [
    { "attribute": "title", "kind": "PresenceValidator", "options": {} },
    …
  ],
  "denied_fields": ["internal_notes"]
}
```

Denied fields are shown in the schema so agents know they exist but
won't be returned — that helps them make better plans.

**Failure modes:**
- `authorization_denied` — model not in config or `read: false`.

---

## records.list

**Title:** List records
**Annotations:** read-only, idempotent, closed-world

**Input:**
```jsonc
{
  "model": "Article",             // required
  "filters": {                    // optional
    "category_id": 3,             // scalar → exact equality
    "published": true,
    "created_at": {               // operator hash → range / set matching
      "gte": "2026-04-01",
      "lt":  "2026-05-01"
    },
    "status": { "in": ["draft", "review"] }
  },
  "order": "created_at desc",     // optional
  "limit": 50,                    // optional, clamped to max_limit (default 200)
  "offset": 0,                    // optional
  "select": ["id", "title"]       // optional projection; omit for the full record
}
```

**Output:**
```jsonc
{
  "records": [ { "_model": "Article", "_primary_key_value": 1, "title": "…", … }, … ],
  "returned": 50,
  "limit": 50,
  "offset": 0
}
```

- Filter keys must be columns in `safe_read_fields` (allow-listed and
  not denied). Unknown columns → `invalid_input`.
- Operator hashes accept any combination of `eq`, `ne`, `gt`, `gte`,
  `lt`, `lte`, `in`, `not_in`. `in` / `not_in` require an array value.
  Unknown operators → `invalid_input`.
- Values are cast via the column's ActiveRecord attribute type before
  hitting Arel, so ISO-8601 strings on a datetime column are compared
  as timestamps (not as text).
- Order column must be allow-listed. Direction must be `asc` or `desc`.
- `select` restricts the returned columns and is pushed down to SQL, so
  large text columns are never read. Each requested column must be
  allow-listed; the primary key is always echoed as
  `_primary_key_value`. Also available on `records.get` and
  `records.search`.
- Limits above `limits.max_records_per_list` are silently reduced to
  the max and the effective value is returned.

Use `records.count` before a broad `records.list` to avoid surprises.

---

## records.get

**Title:** Get one record
**Annotations:** read-only, idempotent, closed-world

**Input:**
```jsonc
{
  "model": "Article",                 // required
  "id": 42,                           // required
  "include": ["category", "tags"],    // optional
  "select": ["id", "title"]           // optional projection
}
```

**Output:**
```jsonc
{
  "record": {
    "_model": "Article",
    "_primary_key_value": 42,
    "title": "…",
    …,
    "_associations": {
      "category": { "_model": "Category", "_primary_key_value": 3, … },
      "tags": [ { "_model": "Tag", "_primary_key_value": 1, … }, … ]
    }
  }
}
```

- Associations are only loaded if their target class is also exposed
  with `read: true`. A `has_many :users` on an exposed `Article` with
  User not exposed silently drops the association.
- Association records pass through the same field filter as the main
  record.

**Failure modes:**
- `authorization_denied` — model not exposed.
- `not_found` — no record with that primary key.

---

## records.search

**Title:** Search records
**Annotations:** read-only, idempotent, closed-world

**Input:**
```jsonc
{
  "model": "Article",                 // required
  "query": "subjonctif",              // required, min length 1
  "fields": ["title", "body"],        // optional, columns that are SEARCHED
  "select": ["id", "title"],          // optional, columns that are RETURNED
  "limit": 25                         // optional, clamped to max_limit
}
```

**Output:**
```jsonc
{
  "records": [ … ],
  "returned": 7,
  "fields_searched": ["title", "body"]
}
```

- Uses ILIKE on PostgreSQL (LIKE elsewhere) with escaped wildcards. The query `50%` will not match all
  records — it is escaped and matched as the literal string `50%`.
- If `fields` is omitted, the default is `searchable:` from the config,
  or all text/string columns not in `fields.deny`.
- Requires at least one searchable field — `invalid_input` otherwise.

**Failure modes:**
- `authorization_denied` — model not exposed.
- `invalid_input` — fields outside the searchable set, or no searchable
  fields at all.

---

## records.count

**Title:** Count records
**Annotations:** read-only, idempotent, closed-world

**Input:**
```jsonc
{
  "model": "Article",
  "filters": {                        // optional, same rules as records.list
    "published": true,
    "created_at": { "gte": "2026-04-01", "lt": "2026-05-01" }
  }
}
```

**Output:**
```jsonc
{ "count": 1284 }
```

Run this before `records.list` if you're unsure how broad a query will be.

---

## records.aggregate

**Title:** Aggregate records
**Annotations:** read-only, idempotent, closed-world

**Input:**
```jsonc
{
  "model": "PostRead",                // required
  "group_by": "post_id",              // required, must be a readable column
  "function": "count",                // optional: count (default), sum, avg, min, max
  "field": "seconds_spent",           // required for sum, avg, min, max
  "filters": {                        // optional, same rules as records.list
    "created_at": { "gte": "2026-01-01" }
  },
  "order": "value desc",              // optional: value desc (default), value asc, key asc, key desc
  "limit": 30                         // optional, clamped to limits.max_records_per_list
}
```

**Output:**
```jsonc
{
  "model": "PostRead",
  "group_by": "post_id",
  "function": "count",
  "field": null,
  "groups": [
    { "key": 1, "value": 2398 },
    { "key": 433, "value": 2172 }
  ],
  "returned": 30,
  "limit": 30,
  "total_groups": 387                 // full cardinality, not the page
}
```

Use this for every "top N by number of X" question: one call replaces one
`records.count` per candidate row. Chain it with a `records.list` that
uses `filters: { "id": { "in": [...] } }` and `select` to fetch the labels
of the winners without pulling their body columns.

Notes:
- `group_by` and `field` are validated against the read allow-list, so
  deny-listed columns can be neither grouped nor aggregated.
- Groups whose key is `NULL` always sort last, whatever the direction.
- Grouping that yields more than 10 000 distinct values is refused;
  narrow the set with `filters` first.

---

## export.markdown

**Title:** Export a record to markdown
**Annotations:** read-only, idempotent, closed-world

**Input:**
```jsonc
{
  "model": "Article",                          // required
  "id": 42,                                    // required
  "include": ["category"],                     // optional
  "path": "tmp/mcp_exports/article-42.md"      // optional
}
```

**Output (with path):**
```jsonc
{
  "path": "/abs/path/tmp/mcp_exports/article-42.md",
  "bytes_written": 4312
}
```

**Output (without path):** the markdown is returned as the second text
entry in `content`, and in `structured_content` as `{ "content": "…" }`.
Nothing is written to disk.

The markdown is composed as:

```markdown
---
# YAML frontmatter: short scalar columns (name, type, created_at…)
model: Article
id: 42
title: "Le subjonctif passé"
created_at: 2026-04-01T12:00:00Z
---

# Le subjonctif passé

<body column rendered as the main content>

## internal_summary

<any long text column rendered as a section>
```

Columns longer than 500 characters (see
`Serializers::Markdown::FRONTMATTER_SKIP_LONG_THRESHOLD`) are moved out
of frontmatter into sections to keep YAML parseable.

**Failure modes:**
- `authorization_denied` — model not exposed.
- `not_found` — record missing.
- `path_violation` — path outside `export.paths` (traversal, symlink
  escape, or missing allowlist entry).

---

## audit.recent

**Title:** Recent audit log entries
**Annotations:** read-only, idempotent, closed-world

**Input:**
```jsonc
{ "limit": 50 }   // optional, default 50, max 500
```

**Output:**
```jsonc
{
  "entries": [
    {
      "ts": "2026-04-16T10:12:03Z",
      "event": "request",
      "method": "tools/call",
      "tool": "records.list",
      "duration_ms": 12.3,
      "error": null,
      "args": { "model": "Article", "limit": 50 }
    },
    …
  ],
  "returned": 50,
  "path": "/abs/path/log/mcp_rails_nlrai_audit.log"
}
```

Use this to inspect recent activity — especially authorization denials
(`event: "security"`) and write actions (phase 2).

---

## Annotations semantics

All phase-1 tools declare:

- `read_only_hint: true`
- `destructive_hint: false`
- `idempotent_hint: true`
- `open_world_hint: false`

These are hints to the client. A well-behaved client will still log
every call; a poorly-behaved client might ignore them. The server
enforces security independently — the annotations are for UX, not
security.

Phase-2 write tools will set:

- `records.create` / `records.update`: `destructive_hint: false`,
  `idempotent_hint: false` (create) / `true` (update with primary key).
- `records.destroy`: `destructive_hint: true`, `idempotent_hint: false`.

All write tools will additionally trigger MCP elicitation — the
annotation is advisory, the elicitation is enforced.
