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

        transport_class = MCP::Server::Transports::StreamableHTTPTransport
        transport_class.new(@server, **transport_kwargs(config, supported_keywords(transport_class)))
      end

      # Keyword arguments accepted by the installed mcp version. The gemspec
      # spans versions whose transport signature differs, and an unknown
      # keyword is an ArgumentError, so every optional key is gated on this.
      def supported_keywords(transport_class)
        transport_class.instance_method(:initialize).parameters
                       .select { |type, _| %i[key keyreq].include?(type) }
                       .map(&:last)
      end

      # Session options, plus the DNS-rebinding stance.
      #
      # mcp >= 0.25 validates the Host header and accepts loopback only,
      # unless `allowed_hosts:` says otherwise. Declaring `http.allowed_hosts`
      # keeps that protection on for the real domain. Leaving it empty turns
      # the transport check off rather than 403-ing every request to a
      # remote deployment: the endpoint is already gated by the bearer token
      # and by OriginValidationMiddleware.
      def transport_kwargs(config, supported)
        kwargs = { stateless: config.http_stateless? }
        kwargs[:session_idle_timeout] = config.session_idle_timeout unless config.http_stateless?

        hosts = config.http_allowed_hosts
        if hosts.any? && supported.include?(:allowed_hosts)
          kwargs[:allowed_hosts] = hosts
          origins = config.http_allowed_origins
          kwargs[:allowed_origins] = origins if origins.any? && supported.include?(:allowed_origins)
        elsif hosts.empty? && supported.include?(:dns_rebinding_protection)
          kwargs[:dns_rebinding_protection] = false
        end

        kwargs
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
