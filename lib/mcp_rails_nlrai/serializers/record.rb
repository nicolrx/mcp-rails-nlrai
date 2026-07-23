# frozen_string_literal: true

module McpRailsNlrai
  module Serializers
    # Converts an ActiveRecord instance into a plain hash, passing through
    # the authorization layer to strip denied fields and handle typed
    # columns (dates, decimals, JSON).
    class Record
      def initialize(authorization)
        @authorization = authorization
      end

      # @param record [ActiveRecord::Base]
      # @param model_config [ModelConfig]
      # @param include_associations [Array<String>, nil]
      # @param select [Array<String>, nil] projection; already validated
      #   against the read allow-list by the calling tool
      # @return [Hash]
      def call(record, model_config, include_associations: nil, select: nil)
        attrs = @authorization.filter_read_fields(model_config, record.attributes)
        attrs = attrs.slice(*Array(select).map(&:to_s)) if select
        out = attrs.transform_values { |v| normalize(v) }
        out["_model"] = model_config.name
        out["_primary_key_value"] = record.send(record.class.primary_key)

        if include_associations
          out["_associations"] = {}
          Array(include_associations).each do |assoc_name|
            assoc_hash = load_association(record, model_config, assoc_name)
            out["_associations"][assoc_name.to_s] = assoc_hash if assoc_hash
          end
        end

        out
      end

      private

      def normalize(value)
        case value
        when Time, DateTime
          value.utc.iso8601(3)
        when Date
          value.iso8601
        when BigDecimal
          value.to_s("F")
        when Hash, Array
          value
        else
          value
        end
      end

      def load_association(record, model_config, assoc_name)
        reflection = record.class.reflect_on_association(assoc_name.to_sym)
        return nil unless reflection

        # Only load associations whose target is itself exposed.
        target_name = reflection.class_name
        target_config = McpRailsNlrai.configuration.model(target_name)
        return { _error: "target model #{target_name} not exposed" } unless target_config&.read?

        begin
          loaded = record.send(reflection.name)
        rescue StandardError
          return { _error: "could not load association" }
        end

        if reflection.collection?
          Array(loaded).map do |item|
            @authorization.filter_read_fields(target_config, item.attributes).transform_values { |v| normalize(v) }
          end
        elsif loaded
          @authorization.filter_read_fields(target_config, loaded.attributes).transform_values { |v| normalize(v) }
        end
      end
    end
  end
end
