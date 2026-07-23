# frozen_string_literal: true

require "mcp"
require "active_support"
require "active_support/core_ext/hash/indifferent_access"
require "active_support/core_ext/string/inflections"

require_relative "mcp_rails_nlrai/version"
require_relative "mcp_rails_nlrai/errors"
require_relative "mcp_rails_nlrai/configuration"
require_relative "mcp_rails_nlrai/introspection"
require_relative "mcp_rails_nlrai/authorization"
require_relative "mcp_rails_nlrai/filter_builder"
require_relative "mcp_rails_nlrai/path_guard"
require_relative "mcp_rails_nlrai/audit_log"
require_relative "mcp_rails_nlrai/serializers/record"
require_relative "mcp_rails_nlrai/serializers/markdown"
require_relative "mcp_rails_nlrai/tools/base"
require_relative "mcp_rails_nlrai/tools/read/list_models"
require_relative "mcp_rails_nlrai/tools/read/describe_model"
require_relative "mcp_rails_nlrai/tools/read/list_records"
require_relative "mcp_rails_nlrai/tools/read/get_record"
require_relative "mcp_rails_nlrai/tools/read/search_records"
require_relative "mcp_rails_nlrai/tools/read/count_records"
require_relative "mcp_rails_nlrai/tools/read/aggregate_records"
require_relative "mcp_rails_nlrai/tools/read/export_markdown"
require_relative "mcp_rails_nlrai/tools/read/audit_recent"
require_relative "mcp_rails_nlrai/tools/write/create_record"
require_relative "mcp_rails_nlrai/tools/write/update_record"
require_relative "mcp_rails_nlrai/server_builder"

if defined?(Rails::Engine)
  require_relative "mcp_rails_nlrai/http/bearer_auth_middleware"
  require_relative "mcp_rails_nlrai/http/origin_validation_middleware"
  require_relative "mcp_rails_nlrai/http/request_context_middleware"
  require_relative "mcp_rails_nlrai/http/transport_factory"
  require_relative "mcp_rails_nlrai/http/rack_app"
  require_relative "mcp_rails_nlrai/engine"
elsif defined?(Rails::Railtie)
  require_relative "mcp_rails_nlrai/railtie"
end

module McpRailsNlrai
  class << self
    # Current process-wide configuration. Set by the executable at boot.
    attr_accessor :configuration

    def configure
      self.configuration ||= Configuration.new
      yield configuration if block_given?
      configuration
    end

    def reset!
      self.configuration = nil
    end
  end
end
