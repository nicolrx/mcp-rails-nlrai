# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Read
      class ListModels < Base
        tool_name "schema.list_models"
        title "List exposed models"
        description <<~DESC.strip
          List every ActiveRecord model exposed through mcp-rails-nlrai for
          the current Rails app. Each entry includes the read flag, the
          write actions allowed (if any), the underlying table name, and
          the primary key. No sensitive data is returned.
        DESC
        input_schema(
          properties: {},
          additionalProperties: false
        )
        output_schema(
          properties: {
            models: {
              type: "array",
              items: {
                type: "object",
                properties: {
                  name: { type: "string" },
                  table_name: { type: "string" },
                  read: { type: "boolean" },
                  write_actions: { type: "array", items: { type: "string" } },
                  primary_key: { type: "string" },
                  record_count_hint: { type: "string" }
                },
                required: %w[name table_name read primary_key]
              }
            },
            total: { type: "integer" }
          },
          required: %w[models total]
        )
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false,
          title: "List exposed models"
        )

        def self.call(server_context:)
          safely(server_context: server_context) do
            entries = introspection.list_models
            json_response(
              { models: entries, total: entries.size },
              summary: "#{entries.size} model(s) exposed"
            )
          end
        end
      end
    end
  end
end
