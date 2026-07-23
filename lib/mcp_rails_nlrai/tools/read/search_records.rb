# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Read
      class SearchRecords < Base
        tool_name "records.search"
        title "Search records"
        description <<~DESC.strip
          Case-insensitive substring search across one or more text/string
          columns of a model. If `fields` is omitted, all searchable string
          columns declared in the config (or all text/string columns by
          default) are scanned. Database wildcards in the query are escaped.
        DESC
        input_schema(
          properties: {
            model: { type: "string" },
            query: { type: "string", minLength: 1 },
            fields: {
              type: "array",
              items: { type: "string" },
              description: "Optional subset of searchable columns (which columns are scanned)"
            },
            select: {
              type: "array",
              items: { type: "string" },
              description: "Columns to return (which columns come back). Omit for the full record."
            },
            limit: { type: "integer", minimum: 1 }
          },
          required: %w[model query],
          additionalProperties: false
        )
        output_schema(
          properties: {
            records: { type: "array" },
            returned: { type: "integer" },
            fields_searched: { type: "array", items: { type: "string" } }
          },
          required: %w[records returned fields_searched]
        )
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false,
          title: "Search records"
        )

        def self.call(model:, query:, fields: nil, select: nil, limit: nil, server_context:)
          safely(server_context: server_context) do
            mc = authorization.authorize_read!(model)
            projection = selected_fields(mc, select)
            effective_limit = (limit || 25).to_i.clamp(1, configuration.max_limit)

            searchable = introspection.searchable_columns(mc.ar_class, mc)
            if fields
              unknown = Array(fields).map(&:to_s) - searchable
              raise InvalidInputError, "Fields not searchable: #{unknown.join(', ')}" if unknown.any?

              searchable = Array(fields).map(&:to_s)
            end
            raise InvalidInputError, "No searchable fields for #{model}" if searchable.empty?

            pattern = "%#{escape_like(query)}%"
            operator = like_operator(mc.ar_class)
            conditions = searchable.map do |f|
              "#{mc.ar_class.quoted_table_name}.#{mc.ar_class.connection.quote_column_name(f)} #{operator} ?"
            end
            values = [conditions.join(" OR ")] + Array.new(searchable.size, pattern)
            scope = mc.ar_class.where(values)
            scope = scope.select(select_columns(mc, projection)) if projection
            records = scope.limit(effective_limit).to_a

            serialized = records.map { |r| serializer.call(r, mc, select: projection) }
            json_response(
              {
                records: serialized,
                returned: serialized.size,
                fields_searched: searchable
              },
              summary: "#{serialized.size} match(es) for \"#{query}\" in #{model}"
            )
          end
        end

        # ILIKE is Postgres-only; everywhere else LIKE is already
        # case-insensitive for ASCII.
        def self.like_operator(ar_class)
          ar_class.connection.adapter_name.to_s.match?(/postgres/i) ? "ILIKE" : "LIKE"
        end

        def self.escape_like(query)
          query.to_s.gsub("\\", "\\\\\\\\").gsub("%", "\\%").gsub("_", "\\_")
        end
      end
    end
  end
end
