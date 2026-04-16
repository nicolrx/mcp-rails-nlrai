# frozen_string_literal: true

require "active_support/security_utils"
require "json"

module McpRailsNlrai
  module Http
    # Rack middleware that validates `Authorization: Bearer <key>` against
    # the configured api_key using a constant-time compare. Every attempt
    # (success or failure) is recorded via AuditLog#log_security.
    #
    # The health endpoint is exempt — callers upstream should dispatch it
    # before reaching this middleware.
    class BearerAuthMiddleware
      HEADER = "HTTP_AUTHORIZATION"
      SCHEME = "Bearer "

      def initialize(app, audit:, expected_key:)
        @app = app
        @audit = audit
        @expected_key = expected_key
      end

      def call(env)
        return misconfigured(env) if @expected_key.nil? || @expected_key.to_s.empty?

        raw = env[HEADER]
        return unauthorized(env, "missing_header") unless raw&.start_with?(SCHEME)

        token = raw.delete_prefix(SCHEME).strip
        if ActiveSupport::SecurityUtils.secure_compare(token, @expected_key)
          @audit.log_security("auth_success", context(env))
          @app.call(env)
        else
          unauthorized(env, "invalid_token")
        end
      end

      private

      def misconfigured(env)
        @audit.log_security("auth_failure", context(env).merge(reason: "server_misconfigured"))
        body = JSON.generate(error: "server_misconfigured",
                             message: "mcp-rails-nlrai has no api_key configured")
        [500, response_headers, [body]]
      end

      def unauthorized(env, reason)
        @audit.log_security("auth_failure", context(env).merge(reason: reason))
        body = JSON.generate(error: "unauthorized", reason: reason)
        headers = response_headers.merge("WWW-Authenticate" => 'Bearer realm="mcp-rails-nlrai"')
        [401, headers, [body]]
      end

      def response_headers
        { "Content-Type" => "application/json" }
      end

      def context(env)
        {
          ip: client_ip(env),
          user_agent: env["HTTP_USER_AGENT"],
          path: env["PATH_INFO"],
          method: env["REQUEST_METHOD"]
        }
      end

      def client_ip(env)
        forwarded = env["HTTP_X_FORWARDED_FOR"]
        return forwarded.split(",").first.strip if forwarded && !forwarded.empty?

        env["REMOTE_ADDR"]
      end
    end
  end
end
