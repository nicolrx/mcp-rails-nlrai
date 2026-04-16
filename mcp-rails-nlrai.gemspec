# frozen_string_literal: true

require_relative "lib/mcp_rails_nlrai/version"

Gem::Specification.new do |spec|
  spec.name = "mcp-rails-nlrai"
  spec.version = McpRailsNlrai::VERSION
  spec.authors = ["Nicolas Leroux"]
  spec.email = ["nicolas@lalanguefrancaise.com"]

  spec.summary = "Secure MCP server exposing ActiveRecord models for AI agents"
  spec.description = <<~DESC
    mcp-rails-nlrai is a Rails engine that exposes ActiveRecord models through
    the Model Context Protocol (MCP). It is designed for Rails apps that want
    to give AI agents safe, auditable read (and later write) access to their
    data layer. Security is opt-in, field-level deny lists are first-class,
    and destructive operations require explicit user confirmation.
  DESC
  spec.homepage = "https://github.com/nicolrx/mcp-rails-nlrai"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir[
    "lib/**/*",
    "config/**/*",
    "exe/*",
    "docs/**/*",
    "README.md",
    "CHANGELOG.md",
    "LICENSE.txt",
    "mcp-rails-nlrai.gemspec"
  ].reject { |f| File.directory?(f) }

  spec.bindir = "exe"
  spec.executables = ["mcp-rails-nlrai-server"]
  spec.require_paths = ["lib"]

  spec.add_dependency "mcp", ">= 0.13", "< 1.0"
  spec.add_dependency "activerecord", ">= 7.0"
  spec.add_dependency "activesupport", ">= 7.0"
  spec.add_dependency "railties", ">= 7.0"

  spec.add_development_dependency "minitest", "~> 5.20"
  spec.add_development_dependency "rake", "~> 13.0"
  spec.add_development_dependency "sqlite3", "~> 2.0"
end
