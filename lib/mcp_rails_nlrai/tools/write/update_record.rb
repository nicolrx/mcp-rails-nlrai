# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Write
      class UpdateRecord < Base
        tool_name "records.update"
        title "Update a record"
        description <<~DESC.strip
          Update an existing record by primary key. The model must have
          `write: true` (or include `:update`) in mcp_rails_nlrai.yml.
          Attributes are filtered to the safe (non-denied) field set
          before assignment. The updated record is returned. Confirmation
          is expected to happen client-side before this tool is invoked;
          every call is recorded in the audit log via around_request.
        DESC
        input_schema(
          properties: {
            model: { type: "string" },
            id: { description: "Primary key value (integer or string)" },
            attributes: {
              type: "object",
              description: "Attributes to assign. Denied and primary-key fields are dropped silently."
            }
          },
          required: %w[model id attributes],
          additionalProperties: false
        )
        output_schema(
          properties: { record: { type: "object" } },
          required: ["record"]
        )
        annotations(
          read_only_hint: false,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false,
          title: "Update a record"
        )

        def self.call(model:, id:, attributes:, server_context:)
          safely(server_context: server_context) do
            mc = authorization.authorize_write!(model, :update)
            record = mc.ar_class.find(id)
            safe_attrs = filter_writable(mc, attributes)
            record.update!(safe_attrs)
            serialized = serializer.call(record, mc)
            json_response(
              { record: serialized },
              summary: "Updated #{model}##{record.id}"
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
