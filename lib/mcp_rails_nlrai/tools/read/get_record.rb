# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Read
      class GetRecord < Base
        tool_name "records.get"
        title "Get one record"
        description <<~DESC.strip
          Fetch a single record by primary key. Pass `include` to load
          named associations; only associations whose target class is
          itself exposed (with `read: true`) will be returned. Sensitive
          fields are removed from both the main record and associations.
        DESC
        input_schema(
          properties: {
            model: { type: "string" },
            id: {
              description: "Primary key value (integer or string)"
            },
            include: {
              type: "array",
              items: { type: "string" },
              description: "Association names to include alongside the record"
            }
          },
          required: %w[model id],
          additionalProperties: false
        )
        output_schema(
          properties: { record: { type: "object" } },
          required: ["record"]
        )
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false,
          title: "Get one record"
        )

        def self.call(model:, id:, include: nil, server_context:)
          safely(server_context: server_context) do
            mc = authorization.authorize_read!(model)
            record = mc.ar_class.find(id)
            serialized = serializer.call(record, mc, include_associations: include)
            json_response({ record: serialized }, summary: "Loaded #{model}##{id}")
          end
        end
      end
    end
  end
end
