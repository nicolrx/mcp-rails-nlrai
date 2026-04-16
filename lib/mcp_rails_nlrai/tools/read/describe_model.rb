# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Read
      class DescribeModel < Base
        tool_name "schema.describe_model"
        title "Describe a model"
        description <<~DESC.strip
          Return the detailed schema of one exposed model: columns with
          their types, associations, validations, and the list of denied
          fields (from the config) that will not be returned by other
          tools. Useful to check what is safe to read or update.
        DESC
        input_schema(
          properties: {
            name: {
              type: "string",
              description: "ActiveRecord class name (e.g. 'Newsletter')"
            }
          },
          required: ["name"],
          additionalProperties: false
        )
        output_schema(
          properties: {
            name: { type: "string" },
            table_name: { type: "string" },
            primary_key: { type: "string" },
            read: { type: "boolean" },
            write_actions: { type: "array", items: { type: "string" } },
            columns: { type: "array" },
            associations: { type: "array" },
            validations: { type: "array" }
          },
          required: %w[name table_name columns associations]
        )
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false,
          title: "Describe a model"
        )

        def self.call(name:, server_context:)
          safely(server_context: server_context) do
            description = introspection.describe(name)
            json_response(description, summary: "#{name}: #{description[:columns].size} columns exposed")
          end
        end
      end
    end
  end
end
