# frozen_string_literal: true

require "rails/generators"
require "rails/generators/base"

module McpRailsNlrai
  module Generators
    class InstallGenerator < ::Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)

      desc "Install mcp-rails-nlrai: create config file, audit log dir, export dir, and Claude Code snippet."

      def create_config_file
        template "mcp_rails_nlrai.yml.erb", "config/mcp_rails_nlrai.yml"
      end

      def create_export_dir
        empty_directory "tmp/mcp_exports"
        create_file "tmp/mcp_exports/.keep"
      end

      def ensure_gitignore
        append_to_file ".gitignore" do
          <<~IGNORE

            # mcp-rails-nlrai
            /tmp/mcp_exports/
            /log/mcp_rails_nlrai_audit.log
          IGNORE
        end
      end

      def create_readme
        template "README_AFTER_INSTALL.md.erb", "config/mcp_rails_nlrai.README.md"
      end

      def print_next_steps
        say "\n" + ("=" * 60), :green
        say "mcp-rails-nlrai installed.", :green
        say ("=" * 60), :green
        say <<~MSG

          Next steps:

            1. Set the API key environment variable for this app:
                 export MCP_RAILS_NLRAI_API_KEY="$(openssl rand -hex 32)"

            2. Review config/mcp_rails_nlrai.yml and uncomment the models
               you want to expose. Remember: deny by default. Check the
               `fields.deny` list for any model containing credentials,
               tokens, or user PII.

            3. Add this server to ~/.claude.json under mcpServers:

                 {
                   "mcpServers": {
                     "#{application_name}-mcp": {
                       "command": "bundle",
                       "args": ["exec", "mcp-rails-nlrai-server"],
                       "cwd": "#{destination_root}",
                       "env": {
                         "RAILS_ENV": "development",
                         "MCP_RAILS_NLRAI_API_KEY": "<your key>"
                       }
                     }
                   }
                 }

            4. See config/mcp_rails_nlrai.README.md for details.
        MSG
      end

      private

      def application_name
        Rails.application.class.module_parent_name.underscore.dasherize
      rescue StandardError
        "my-app"
      end
    end
  end
end
