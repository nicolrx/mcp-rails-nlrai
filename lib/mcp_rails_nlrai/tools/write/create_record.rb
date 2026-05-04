# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Write
      class CreateRecord < Base
        tool_name "records.create"
        title "Create a record"
        description <<~DESC.strip
          Insert a new record for the given model. The model must have
          `write: true` (or include `:create`) in mcp_rails_nlrai.yml.
          Attributes are filtered to the safe (non-denied) field set
          before assignment. The created record is returned with the
          same serialization rules as `records.get`. Confirmation is
          expected to happen client-side before this tool is invoked;
          every call is recorded in the audit log via around_request.
        DESC
        input_schema(
          properties: {
            model: { type: "string" },
            attributes: {
              type: "object",
              description: "Attributes to assign on the new record. Denied fields are dropped silently."
            }
          },
          required: %w[model attributes],
          additionalProperties: false
        )
        output_schema(
          properties: { record: { type: "object" } },
          required: ["record"]
        )
        annotations(
          read_only_hint: false,
          destructive_hint: false,
          idempotent_hint: false,
          open_world_hint: false,
          title: "Create a record"
        )

        def self.call(model:, attributes:, server_context:)
          safely(server_context: server_context) do
            mc = authorization.authorize_write!(model, :create)
            safe_attrs = filter_writable(mc, attributes)
            record = mc.ar_class.create!(safe_attrs)
            serialized = serializer.call(record, mc)
            json_response(
              { record: serialized },
              summary: "Created #{model}##{record.id}"
            )
          end
        end

        def self.filter_writable(model_config, attrs)
          raise InvalidInputError, "attributes must be a Hash" unless attrs.is_a?(Hash)

          safe = authorization.safe_read_fields(model_config).to_set
          attrs.each_with_object({}) do |(k, v), acc|
            key = k.to_s
            acc[key] = v if safe.include?(key) && key != model_config.ar_class.primary_key
          end
        end
      end
    end
  end
end
