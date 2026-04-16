# frozen_string_literal: true

module McpRailsNlrai
  # Composes an MCP::Server with the read tools and installs the
  # instrumentation hooks that wire the audit log.
  #
  # Usage:
  #   config = Configuration.load(app_root: Dir.pwd)
  #   McpRailsNlrai.configuration = config
  #   server = McpRailsNlrai::ServerBuilder.build
  #   MCP::Server::Transports::StdioTransport.new(server).open
  module ServerBuilder
    READ_TOOLS = [
      Tools::Read::ListModels,
      Tools::Read::DescribeModel,
      Tools::Read::ListRecords,
      Tools::Read::GetRecord,
      Tools::Read::SearchRecords,
      Tools::Read::CountRecords,
      Tools::Read::ExportMarkdown,
      Tools::Read::AuditRecent
    ].freeze

    module_function

    def build(extra_tools: [])
      config = McpRailsNlrai.configuration
      raise ConfigurationError, "McpRailsNlrai is not configured" unless config

      install_hooks!(config)

      MCP::Server.new(
        name: config.server_name,
        title: "MCP Rails NLRAI — #{config.server_name}",
        version: McpRailsNlrai::VERSION,
        instructions: build_instructions(config),
        tools: READ_TOOLS + Array(extra_tools)
      )
    end

    def build_instructions(config)
      models = config.allowed_models.sort
      <<~TEXT.strip
        This MCP server exposes read-only access to a subset of the host
        Rails app's ActiveRecord models. #{models.size} model(s) exposed:
        #{models.join(', ')}

        Use schema.list_models and schema.describe_model to discover the
        schema before querying. Use records.search for text-based lookups
        and records.list / records.get for structured access. Write
        operations (create, update, destroy) are not yet available in this
        version; they will be added in a later release with explicit user
        confirmation.
      TEXT
    end

    def install_hooks!(config)
      audit = AuditLog.new(
        path: config.audit_path,
        enabled: config.audit_log_enabled?,
        include_payloads: config.audit_include_payloads?
      )

      MCP.configure do |mcp|
        mcp.around_request = lambda do |data, &request_handler|
          t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          error = nil
          begin
            request_handler.call
          rescue StandardError => e
            error = e
            raise
          ensure
            duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0) * 1000).round(1)
            audit.log_request(data, duration_ms: duration_ms, error: error)
          end
        end

        mcp.exception_reporter = lambda do |exception, server_context|
          audit.log_security(
            "exception",
            exception_class: exception.class.name,
            message: exception.message,
            context_method: server_context.dig(:request, :method),
            context_tool: server_context.dig(:request, :tool_name)
          )
        end
      end
    end
  end
end
