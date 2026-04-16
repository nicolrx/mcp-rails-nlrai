# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Read
      class AuditRecent < Base
        tool_name "audit.recent"
        title "Recent audit log entries"
        description <<~DESC.strip
          Return the last N entries from the audit log. Useful to review
          what an agent has done, investigate authorization denials, and
          confirm a destructive action actually took place. The log lives
          on the server's filesystem and is not modifiable through MCP.
        DESC
        input_schema(
          properties: {
            limit: { type: "integer", minimum: 1, maximum: 500 }
          },
          additionalProperties: false
        )
        output_schema(
          properties: {
            entries: { type: "array" },
            returned: { type: "integer" },
            path: { type: "string" }
          },
          required: %w[entries returned]
        )
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false,
          title: "Recent audit log entries"
        )

        def self.call(limit: 50, server_context:)
          safely(server_context: server_context) do
            entries = audit_log.tail(limit: limit)
            json_response(
              {
                entries: entries,
                returned: entries.size,
                path: configuration.audit_path
              },
              summary: "Last #{entries.size} audit entry/ies"
            )
          end
        end
      end
    end
  end
end
