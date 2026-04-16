# frozen_string_literal: true

require "mcp/server/transports/streamable_http_transport"

module McpRailsNlrai
  module Http
    # Lazy, thread-safe singleton that builds the MCP::Server + its
    # StreamableHTTPTransport once per process. Subsequent Puma threads
    # share the same transport — session state lives inside the transport
    # under its own Mutex.
    module TransportFactory
      @mutex = Mutex.new

      module_function

      def transport
        @mutex.synchronize do
          @transport ||= build_transport!
        end
      end

      def audit_log
        @mutex.synchronize do
          @audit_log ||= build_audit_log!
        end
      end

      # Test hook: drop the cached server/transport so the next call
      # rebuilds from the current configuration.
      def reset!
        @mutex.synchronize do
          @transport = nil
          @audit_log = nil
          @server = nil
        end
      end

      def build_transport!
        config = require_configuration!
        @server = ServerBuilder.build

        kwargs = { stateless: config.http_stateless? }
        kwargs[:session_idle_timeout] = config.session_idle_timeout unless config.http_stateless?

        MCP::Server::Transports::StreamableHTTPTransport.new(@server, **kwargs)
      end

      def build_audit_log!
        config = require_configuration!
        AuditLog.new(
          path: config.audit_path,
          enabled: config.audit_log_enabled?,
          include_payloads: config.audit_include_payloads?
        )
      end

      def require_configuration!
        config = McpRailsNlrai.configuration
        raise ConfigurationError, "McpRailsNlrai is not configured" unless config

        config
      end
    end
  end
end
