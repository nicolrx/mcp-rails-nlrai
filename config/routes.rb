# frozen_string_literal: true

McpRailsNlrai::Engine.routes.draw do
  get "/health", to: McpRailsNlrai::Http::RackApp.health_app

  mcp_app = ->(env) { McpRailsNlrai::Http::RackApp.build.call(env) }
  match "/", to: mcp_app, via: %i[get post delete]
  match "/*path", to: mcp_app, via: %i[get post delete], format: false
end
