# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Read
      class ListRecords < Base
        tool_name "records.list"
        title "List records"
        description <<~DESC.strip
          Paginated list of records for one model. Filters accept either a
          scalar value (exact equality, e.g. `{ "category_id": 3 }`) or an
          operator hash for range and set matching
          (e.g. `{ "created_at": { "gte": "2026-04-01", "lt": "2026-05-01" } }`).
          Supported operators: eq, ne, gt, gte, lt, lte, in, not_in. Only
          whitelisted columns may appear as filter keys. For textual search
          use records.search. The returned limit is clamped to
          configuration.max_records_per_list.
        DESC
        input_schema(
          properties: {
            model: { type: "string" },
            filters: {
              type: "object",
              description: "Hash of column => scalar (equality) or column => { op: value } " \
                           "with op in eq, ne, gt, gte, lt, lte, in, not_in",
              additionalProperties: true
            },
            order: {
              type: "string",
              description: "Column name, optionally suffixed with ' desc' or ' asc'"
            },
            limit: { type: "integer", minimum: 1 },
            offset: { type: "integer", minimum: 0 },
            select: {
              type: "array",
              items: { type: "string" },
              description: "Columns to return. Omit for the full record; pass e.g. " \
                           "[\"id\", \"title\"] to skip large text columns."
            }
          },
          required: ["model"],
          additionalProperties: false
        )
        output_schema(
          properties: {
            records: { type: "array" },
            returned: { type: "integer" },
            limit: { type: "integer" },
            offset: { type: "integer" }
          },
          required: %w[records returned limit offset]
        )
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false,
          title: "List records"
        )

        def self.call(model:, filters: nil, order: nil, limit: nil, offset: 0, select: nil, server_context:)
          safely(server_context: server_context) do
            mc = authorization.authorize_read!(model)
            fields = selected_fields(mc, select)
            max = configuration.max_limit
            effective_limit = (limit || 25).to_i.clamp(1, max)
            effective_offset = offset.to_i.clamp(0, 10_000_000)

            scope = mc.ar_class.all
            scope = FilterBuilder.apply(scope, mc, filters, authorization) if filters
            scope = apply_order(scope, mc, order) if order
            scope = scope.select(select_columns(mc, fields)) if fields
            records = scope.limit(effective_limit).offset(effective_offset).to_a

            serialized = records.map { |r| serializer.call(r, mc, select: fields) }
            json_response(
              {
                records: serialized,
                returned: serialized.size,
                limit: effective_limit,
                offset: effective_offset
              },
              summary: "Returned #{serialized.size} #{model} record(s)"
            )
          end
        end

        def self.apply_order(scope, model_config, order)
          tokens = order.to_s.strip.split(/\s+/, 2)
          column = tokens[0].to_s
          direction = (tokens[1] || "asc").downcase
          raise InvalidInputError, "Order direction must be asc or desc" unless %w[asc desc].include?(direction)

          safe = authorization.safe_read_fields(model_config)
          raise InvalidInputError, "Order column not allowed: #{column}" unless safe.include?(column)

          scope.order(column => direction.to_sym)
        end
      end
    end
  end
end
