# frozen_string_literal: true

require "json"

module McpRailsNlrai
  module Tools
    # Shared helpers for all mcp-rails-nlrai tools. Every tool inherits from
    # this class and gains:
    # - a config/authorization/introspection accessor pattern
    # - standardized error → MCP::Tool::Response conversion
    # - a text+structured_content response helper
    class Base < MCP::Tool
      class << self
        # Convenience: subclass must still call `tool_name`, `description`,
        # `input_schema`, `output_schema`, `annotations` from MCP::Tool.

        # Wrap a tool body. Captures McpRailsNlrai errors and turns them
        # into safe tool errors (no internal detail leaked to the client).
        # Unknown exceptions are logged to the audit file with full detail
        # and returned to the client as a generic internal_error so stack
        # traces and SQL fragments never cross the wire.
        def safely(server_context:)
          yield
        rescue AuthorizationError => e
          error_response(code: "authorization", message: e.message)
        rescue PathViolationError => e
          error_response(code: "path_violation", message: e.message)
        rescue InvalidInputError => e
          error_response(code: "invalid_input", message: e.message)
        rescue ToolError => e
          error_response(code: "tool_error", message: e.message)
        rescue ActiveRecord::RecordNotFound => e
          error_response(code: "not_found", message: e.message)
        rescue StandardError => e
          audit_log.log_security(
            "tool_exception",
            exception_class: e.class.name,
            message: e.message,
            backtrace: Array(e.backtrace).first(10)
          )
          error_response(
            code: "internal_error",
            message: "An internal error occurred. See the server audit log for details."
          )
        end

        # Build a structured text+JSON MCP response.
        def json_response(payload, summary: nil)
          text = summary || default_summary(payload)
          MCP::Tool::Response.new(
            [
              { type: "text", text: text },
              { type: "text", text: JSON.pretty_generate(payload) }
            ],
            structured_content: payload
          )
        end

        def error_response(code:, message:)
          payload = { error: code, message: message }
          MCP::Tool::Response.new(
            [{ type: "text", text: "Error (#{code}): #{message}" }],
            error: true,
            structured_content: payload
          )
        end

        def configuration
          McpRailsNlrai.configuration || raise(ConfigurationError, "McpRailsNlrai is not configured")
        end

        # Validate a `select` projection against the read allow-list.
        # Returns nil when no projection was asked for (full record).
        def selected_fields(model_config, select)
          return nil if select.nil?

          requested = Array(select).map(&:to_s)
          raise InvalidInputError, "select cannot be empty" if requested.empty?

          unknown = requested - authorization.safe_read_fields(model_config)
          raise InvalidInputError, "Fields not readable: #{unknown.join(', ')}" if unknown.any?

          requested
        end

        # Columns to pull from the database for a projection: the selected
        # ones plus the primary key, which the serializer always echoes.
        def select_columns(model_config, fields)
          table = model_config.ar_class.arel_table
          (fields | [model_config.ar_class.primary_key.to_s]).map { |c| table[c] }
        end

        def authorization
          @authorization_for ||= {}
          @authorization_for[configuration.object_id] ||= Authorization.new(configuration)
        end

        def introspection
          @introspection_for ||= {}
          @introspection_for[configuration.object_id] ||= Introspection.new(configuration)
        end

        def path_guard
          @path_guard_for ||= {}
          @path_guard_for[configuration.object_id] ||= PathGuard.new(configuration.export_paths)
        end

        def audit_log
          @audit_log_for ||= {}
          @audit_log_for[configuration.object_id] ||= AuditLog.new(
            path: configuration.audit_path,
            enabled: configuration.audit_log_enabled?,
            include_payloads: configuration.audit_include_payloads?
          )
        end

        def serializer
          @serializer_for ||= {}
          @serializer_for[configuration.object_id] ||= Serializers::Record.new(authorization)
        end

        def markdown_serializer
          @markdown_for ||= {}
          @markdown_for[configuration.object_id] ||= Serializers::Markdown.new
        end

        # Reset memoized helpers (used in tests where configuration changes).
        def reset_memoized_helpers!
          @authorization_for = nil
          @introspection_for = nil
          @path_guard_for = nil
          @audit_log_for = nil
          @serializer_for = nil
          @markdown_for = nil
        end

        private

        def default_summary(payload)
          case payload
          when Hash
            if payload.key?(:error)
              "#{payload[:error]}: #{payload[:message]}"
            elsif payload.key?(:records)
              "#{payload[:records].size} record(s) returned"
            elsif payload.key?(:count)
              "count: #{payload[:count]}"
            elsif payload.key?(:models)
              "#{payload[:models].size} model(s) exposed"
            else
              "ok"
            end
          else
            "ok"
          end
        end
      end
    end
  end
end
