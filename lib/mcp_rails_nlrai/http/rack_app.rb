# frozen_string_literal: true

require "rack"
require "json"

module McpRailsNlrai
  module Http
    # Composes the middleware stack that fronts the StreamableHTTPTransport.
    #
    # Order (outer → inner):
    #   1. OriginValidationMiddleware
    #   2. BearerAuthMiddleware
    #   3. RequestContextMiddleware
    #   4. StreamableHTTPTransport (terminal Rack app)
    module RackApp
      module_function

      # @return [#call] A Rack-compatible application.
      def build
        config = McpRailsNlrai.configuration
        raise ConfigurationError, "McpRailsNlrai is not configured" unless config

        audit = TransportFactory.audit_log
        transport = TransportFactory.transport
        allowed_origins = config.http_allowed_origins
        expected_key = config.api_key

        Rack::Builder.new do
          use McpRailsNlrai::Http::OriginValidationMiddleware,
              allowed_origins: allowed_origins
          use McpRailsNlrai::Http::BearerAuthMiddleware,
              audit: audit,
              expected_key: expected_key
          use McpRailsNlrai::Http::RequestContextMiddleware, transport: :http
          run transport
        end
      end

      # Public healthcheck. Mounted by the Engine ahead of the main app so
      # it bypasses auth and origin validation.
      #
      # By default returns `{ "ok": true }` only — no version, no server
      # name, no model count. Operators who want detail for internal
      # dashboards can opt in via `http.verbose_health: true`. Verbose
      # output is a fingerprinting vector on public endpoints.
      def health_app
        lambda do |_env|
          config = McpRailsNlrai.configuration
          body = if config&.http_verbose_health?
                   JSON.generate(
                     ok: true,
                     version: McpRailsNlrai::VERSION,
                     server_name: config.server_name,
                     models_exposed: config.allowed_models.size
                   )
                 else
                   JSON.generate(ok: true)
                 end
          [200, { "Content-Type" => "application/json" }, [body]]
        end
      end
    end
  end
end
