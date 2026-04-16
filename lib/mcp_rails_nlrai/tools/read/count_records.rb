# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Read
      class CountRecords < Base
        tool_name "records.count"
        title "Count records"
        description <<~DESC.strip
          Count records for a model. Filters accept either a scalar value
          (exact equality) or an operator hash for range and set matching
          (e.g. `{ "created_at": { "gte": "2026-04-01", "lt": "2026-05-01" } }`).
          Supported operators: eq, ne, gt, gte, lt, lte, in, not_in. Only
          whitelisted columns may appear as filter keys. Use this before
          records.list to decide whether a broader query is viable.
        DESC
        input_schema(
          properties: {
            model: { type: "string" },
            filters: {
              type: "object",
              description: "Hash of column => scalar (equality) or column => { op: value } " \
                           "with op in eq, ne, gt, gte, lt, lte, in, not_in",
              additionalProperties: true
            }
          },
          required: ["model"],
          additionalProperties: false
        )
        output_schema(
          properties: { count: { type: "integer" } },
          required: ["count"]
        )
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false,
          title: "Count records"
        )

        def self.call(model:, filters: nil, server_context:)
          safely(server_context: server_context) do
            mc = authorization.authorize_read!(model)
            scope = mc.ar_class.all
            scope = FilterBuilder.apply(scope, mc, filters, authorization) if filters
            count = scope.count
            json_response({ count: count }, summary: "#{count} #{model} record(s)")
          end
        end
      end
    end
  end
end
