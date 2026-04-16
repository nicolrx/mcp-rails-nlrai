# frozen_string_literal: true

require "rails/engine"

module McpRailsNlrai
  # Rails Engine that exposes the MCP server over HTTP. Host apps mount
  # it with a single line in their routes.rb:
  #
  #   mount McpRailsNlrai::Engine => "/mcp"
  #
  # This adds:
  #   GET  /mcp/health → public healthcheck (no auth)
  #   *    /mcp(/*)    → Streamable HTTP transport (Bearer auth required)
  #
  # Stdio transport is unaffected — the executable does not require Rails
  # and bypasses the engine entirely.
  class Engine < ::Rails::Engine
    initializer "mcp_rails_nlrai.autoload" do |app|
      config_path = app.root.join("config", "mcp_rails_nlrai.yml")
      next unless File.exist?(config_path)

      McpRailsNlrai.configuration = Configuration.load(
        path: config_path.to_s,
        app_root: app.root.to_s
      )
    rescue ConfigurationError => e
      warn "[mcp-rails-nlrai] #{e.message} — skipping eager configuration load"
    end

    generators do
      require_relative "../generators/mcp_rails_nlrai/install_generator"
    end
  end
end
