# frozen_string_literal: true

require "set"

module McpRailsNlrai
  # Translates the MCP filter DSL into Arel predicates applied to an
  # ActiveRecord scope. Supports two shapes per column:
  #
  # - scalar value → column = value (backward compatible)
  # - operator hash → one predicate per operator key
  #
  # Allowed operators: eq, ne, gt, gte, lt, lte, in, not_in.
  #
  # Every column goes through the authorization allow-list first; values
  # are routed through Rails' attribute type casting so ISO-8601 strings
  # on datetime columns are converted to Time, and then handed to Arel
  # which always parameterizes them.
  class FilterBuilder
    SCALAR_OPERATORS = %w[eq ne gt gte lt lte].freeze
    ARRAY_OPERATORS = %w[in not_in].freeze
    ALLOWED_OPERATORS = (SCALAR_OPERATORS + ARRAY_OPERATORS).freeze
    ARRAY_OPERATOR_MAX_SIZE = 1000

    def self.apply(scope, model_config, filters, authorization)
      return scope if filters.nil? || filters.empty?

      safe = authorization.safe_read_fields(model_config).to_set
      table = model_config.ar_class.arel_table

      filters.each do |raw_column, raw_value|
        column = raw_column.to_s
        raise InvalidInputError, "Filter field not allowed: #{column}" unless safe.include?(column)

        arel_col = table[column]
        predicates_for(arel_col, column, raw_value, model_config).each do |predicate|
          scope = scope.where(predicate)
        end
      end

      scope
    end

    def self.predicates_for(arel_col, column, raw_value, model_config)
      if raw_value.is_a?(Hash)
        raise InvalidInputError, "Filter for #{column} cannot be an empty hash" if raw_value.empty?

        raw_value.map do |raw_op, raw_v|
          op = raw_op.to_s.downcase
          unless ALLOWED_OPERATORS.include?(op)
            raise InvalidInputError,
                  "Unknown filter operator '#{op}' for #{column} (allowed: #{ALLOWED_OPERATORS.join(', ')})"
          end

          if ARRAY_OPERATORS.include?(op)
            raise InvalidInputError, "Filter operator '#{op}' requires an array for #{column}" unless raw_v.is_a?(Array)

            if raw_v.size > ARRAY_OPERATOR_MAX_SIZE
              raise InvalidInputError,
                    "Filter operator '#{op}' for #{column} exceeds max array size " \
                    "(#{raw_v.size} > #{ARRAY_OPERATOR_MAX_SIZE})"
            end
          end

          casted = cast_value(model_config, column, raw_v)
          build_predicate(arel_col, op, casted)
        end
      else
        [arel_col.eq(cast_value(model_config, column, raw_value))]
      end
    end

    def self.build_predicate(arel_col, op, value)
      case op
      when "eq" then arel_col.eq(value)
      when "ne" then arel_col.not_eq(value)
      when "gt" then arel_col.gt(value)
      when "gte" then arel_col.gteq(value)
      when "lt" then arel_col.lt(value)
      when "lte" then arel_col.lteq(value)
      when "in" then arel_col.in(value)
      when "not_in" then arel_col.not_in(value)
      end
    end

    def self.cast_value(model_config, column, value)
      type = model_config.ar_class.type_for_attribute(column)
      return value unless type

      if value.is_a?(Array)
        value.map { |v| type.cast(v) }
      else
        type.cast(value)
      end
    rescue StandardError
      value
    end

    private_class_method :predicates_for, :build_predicate, :cast_value
  end
end
