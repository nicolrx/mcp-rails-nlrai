# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Read
      # GROUP BY for agents: turns "top N by number of X" into one call
      # instead of one records.count per candidate row.
      class AggregateRecords < Base
        FUNCTIONS = %w[count sum avg min max].freeze
        ORDER_TARGETS = %w[value key].freeze
        # Guard rail: grouping on a high-cardinality column would drag the
        # whole distinct set into Ruby. Filter first instead.
        MAX_GROUPS = 10_000

        tool_name "records.aggregate"
        title "Aggregate records"
        description <<~DESC.strip
          Group records by one column and aggregate them, in a single call.
          Typical use: rank rows by how many child records point at them
          (e.g. group PostRead by post_id, function count, order "value desc")
          instead of issuing one records.count per candidate.

          `function` is one of count, sum, avg, min, max; every function
          except count requires `field`. `filters` uses the same DSL as
          records.list and is applied before grouping. `order` is one of
          "value desc" (default), "value asc", "key asc", "key desc".
          Only whitelisted columns may be grouped or aggregated, and the
          returned group count is clamped to configuration.max_records_per_list.
        DESC
        input_schema(
          properties: {
            model: { type: "string" },
            group_by: { type: "string", description: "Column to group on" },
            function: {
              type: "string",
              enum: FUNCTIONS,
              description: "Aggregate function (default: count)"
            },
            field: {
              type: "string",
              description: "Column to aggregate; required for sum, avg, min, max"
            },
            filters: {
              type: "object",
              description: "Same filter DSL as records.list, applied before grouping",
              additionalProperties: true
            },
            order: {
              type: "string",
              description: "One of 'value desc' (default), 'value asc', 'key asc', 'key desc'"
            },
            limit: { type: "integer", minimum: 1 }
          },
          required: %w[model group_by],
          additionalProperties: false
        )
        output_schema(
          properties: {
            model: { type: "string" },
            group_by: { type: "string" },
            function: { type: "string" },
            field: { type: %w[string null] },
            groups: { type: "array" },
            returned: { type: "integer" },
            limit: { type: "integer" },
            total_groups: { type: "integer" }
          },
          required: %w[model group_by function groups returned limit total_groups]
        )
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false,
          title: "Aggregate records"
        )

        def self.call(model:, group_by:, function: "count", field: nil, filters: nil,
                      order: nil, limit: nil, server_context:)
          safely(server_context: server_context) do
            mc = authorization.authorize_read!(model)
            safe = authorization.safe_read_fields(mc)

            fn = function.to_s.downcase
            unless FUNCTIONS.include?(fn)
              raise InvalidInputError, "Unknown aggregate function '#{fn}' (allowed: #{FUNCTIONS.join(', ')})"
            end

            group_column = group_by.to_s
            raise InvalidInputError, "Group column not allowed: #{group_column}" unless safe.include?(group_column)

            aggregate_column = nil
            unless fn == "count"
              raise InvalidInputError, "Function '#{fn}' requires 'field'" if field.nil?

              aggregate_column = field.to_s
              raise InvalidInputError, "Aggregate field not allowed: #{aggregate_column}" unless safe.include?(aggregate_column)
            end

            effective_limit = (limit || 25).to_i.clamp(1, configuration.max_limit)

            scope = mc.ar_class.all
            scope = FilterBuilder.apply(scope, mc, filters, authorization) if filters
            scope = scope.group(mc.ar_class.arel_table[group_column])

            grouped = fn == "count" ? scope.count : scope.public_send(fn, aggregate_column)
            if grouped.size > MAX_GROUPS
              raise InvalidInputError,
                    "Grouping on #{group_column} yields #{grouped.size} groups (max #{MAX_GROUPS}). " \
                    "Narrow the set with filters first."
            end

            rows = grouped.map { |key, value| { key: normalize(key), value: normalize(value) } }
            total_groups = rows.size
            rows = sort_rows(rows, order).first(effective_limit)

            json_response(
              {
                model: mc.name,
                group_by: group_column,
                function: fn,
                field: aggregate_column,
                groups: rows,
                returned: rows.size,
                limit: effective_limit,
                total_groups: total_groups
              },
              summary: "Top #{rows.size} #{mc.name}.#{group_column} by #{fn} (#{total_groups} group(s) total)"
            )
          end
        end

        # Nils always sort last, whatever the direction: an unset group is
        # never the answer to "which one is the biggest?".
        def self.sort_rows(rows, order)
          target, direction = parse_order(order)
          present, missing = rows.partition { |row| !row[target].nil? }
          sorted = present.sort { |a, b| (a[target] <=> b[target]) || 0 }
          sorted = sorted.reverse if direction == "desc"
          sorted + missing
        end

        def self.parse_order(order)
          return [:value, "desc"] if order.nil?

          tokens = order.to_s.strip.split(/\s+/, 2)
          target = tokens[0].to_s.downcase
          direction = (tokens[1] || "asc").downcase

          raise InvalidInputError, "Order target must be one of #{ORDER_TARGETS.join(', ')}" unless ORDER_TARGETS.include?(target)
          raise InvalidInputError, "Order direction must be asc or desc" unless %w[asc desc].include?(direction)

          [target.to_sym, direction]
        end

        def self.normalize(value)
          case value
          when Time, DateTime then value.utc.iso8601(3)
          when Date then value.iso8601
          when BigDecimal then value.to_f
          else value
          end
        end

        private_class_method :sort_rows, :parse_order, :normalize
      end
    end
  end
end
