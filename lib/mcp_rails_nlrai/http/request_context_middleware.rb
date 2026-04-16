# frozen_string_literal: true

module McpRailsNlrai
  module Http
    # Rack middleware that marks the current request thread as coming from
    # the HTTP transport. Tools that behave differently over HTTP (e.g.
    # export.markdown refusing to write on the server filesystem) read this
    # via `Thread.current[:mcp_rails_nlrai_transport]`.
    #
    # Puma serves each request on a thread from its pool; clearing the
    # value in `ensure` prevents leakage to subsequent requests on the
    # same thread.
    class RequestContextMiddleware
      KEY = :mcp_rails_nlrai_transport

      def initialize(app, transport: :http)
        @app = app
        @transport = transport
      end

      def call(env)
        Thread.current[KEY] = @transport
        @app.call(env)
      ensure
        Thread.current[KEY] = nil
      end
    end
  end
end
