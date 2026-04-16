# frozen_string_literal: true

require "json"

module McpRailsNlrai
  module Http
    # Rack middleware that rejects browser requests with an Origin header
    # outside the configured allow-list. Defense in depth against DNS
    # rebinding attacks recommended by the MCP spec.
    #
    # Behavior:
    # - Origin header absent → passthrough (CLI clients like Claude Code CLI
    #   do not send Origin).
    # - Origin present and allowed_origins empty → passthrough (opt-in).
    # - Origin present and matches allow-list (or "*") → passthrough.
    # - Origin present and not in allow-list → 403.
    class OriginValidationMiddleware
      def initialize(app, allowed_origins:)
        @app = app
        @allowed_origins = Array(allowed_origins).map(&:to_s)
      end

      def call(env)
        origin = env["HTTP_ORIGIN"]
        return @app.call(env) if origin.nil? || origin.empty?
        return @app.call(env) if @allowed_origins.empty?
        return @app.call(env) if @allowed_origins.include?("*")
        return @app.call(env) if @allowed_origins.include?(origin)

        body = JSON.generate(error: "forbidden_origin", origin: origin)
        [403, { "Content-Type" => "application/json" }, [body]]
      end
    end
  end
end
