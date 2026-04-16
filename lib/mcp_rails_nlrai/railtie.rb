# frozen_string_literal: true

require "rails/railtie"

module McpRailsNlrai
  # Rails integration. Keeps the gem aware of the app without forcing the
  # boot order — the executable still manually loads the environment before
  # starting the stdio transport.
  class Railtie < ::Rails::Railtie
    initializer "mcp_rails_nlrai.autoload" do |app|
      config_path = app.root.join("config", "mcp_rails_nlrai.yml")
      McpRailsNlrai.configuration = Configuration.load(
        path: config_path.to_s,
        app_root: app.root.to_s
      ) if File.exist?(config_path)
    rescue ConfigurationError => e
      warn "[mcp-rails-nlrai] #{e.message} — skipping eager configuration load"
    end

    generators do
      require_relative "../generators/mcp_rails_nlrai/install_generator"
    end
  end
end
