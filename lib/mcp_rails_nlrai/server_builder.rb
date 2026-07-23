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
      Tools::Read::AggregateRecords,
      Tools::Read::ExportMarkdown,
      Tools::Read::AuditRecent
    ].freeze

    WRITE_TOOLS = [
      Tools::Write::CreateRecord,
      Tools::Write::UpdateRecord
    ].freeze

    module_function

    def build(extra_tools: [])
      config = McpRailsNlrai.configuration
      raise ConfigurationError, "McpRailsNlrai is not configured" unless config

      install_hooks!(config)

      tools = READ_TOOLS.dup
      tools.concat(WRITE_TOOLS) if any_writable?(config)
      tools.concat(Array(extra_tools))

      MCP::Server.new(
        name: config.server_name,
        title: "MCP Rails NLRAI — #{config.server_name}",
        version: McpRailsNlrai::VERSION,
        instructions: build_instructions(config),
        tools: tools
      )
    end

    def any_writable?(config)
      config.allowed_models.any? do |name|
        mc = config.model(name)
        mc && %i[create update destroy].any? { |a| mc.write?(a) }
      end
    end

    def build_instructions(config)
      models = config.allowed_models.sort
      writable = config.allowed_models.select do |name|
        mc = config.model(name)
        mc && %i[create update destroy].any? { |a| mc.write?(a) }
      end.sort

      base = <<~TEXT.strip
        This MCP server exposes a subset of the host Rails app's
        ActiveRecord models. #{models.size} model(s) exposed:
        #{models.join(', ')}

        Use schema.list_models and schema.describe_model to discover the
        schema before querying. Use records.search for text-based lookups
        and records.list / records.get for structured access.

        For "top N by number of X" questions use records.aggregate
        (group_by + count) rather than looping over records.count. Pass
        `select` to records.list / records.get / records.search to return
        only the columns you need instead of full rows.
      TEXT

      if writable.any?
        base + "\n\n" + <<~WRITE.strip
          Write tools (records.create, records.update) are enabled for
          #{writable.size} model(s): #{writable.join(', ')}. Confirmation
          is expected to happen client-side before any write call. Every
          write is recorded in the audit log.
        WRITE
      else
        base + "\n\n" + <<~RO.strip
          No models are configured for write access. The server is
          effectively read-only.
        RO
      end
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
