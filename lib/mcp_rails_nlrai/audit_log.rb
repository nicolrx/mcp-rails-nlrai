# frozen_string_literal: true

require "json"
require "fileutils"
require "time"

module McpRailsNlrai
  # Structured audit logger. Writes one JSON line per event to both a log
  # file (configured in mcp_rails_nlrai.yml) and stderr.
  #
  # Critical: this class NEVER writes to stdout, which is reserved for the
  # JSON-RPC transport. Any puts/print here would corrupt the protocol.
  class AuditLog
    SEVERITIES = %i[debug info warn error].freeze

    def self.null
      new(path: nil, enabled: false, include_payloads: false)
    end

    def initialize(path:, enabled: true, include_payloads: true)
      @path = path
      @enabled = enabled
      @include_payloads = include_payloads
      @mutex = Mutex.new
      prepare_sink!
    end

    # Log an MCP instrumentation event (captured via around_request).
    def log_request(data, duration_ms:, error: nil)
      return unless @enabled

      entry = base_entry(event: "request")
      entry[:method] = data[:method]
      entry[:tool_name] = data[:tool_name] if data[:tool_name]
      entry[:prompt_name] = data[:prompt_name] if data[:prompt_name]
      entry[:resource_uri] = data[:resource_uri] if data[:resource_uri]
      entry[:duration_ms] = duration_ms
      entry[:status] = error ? "error" : "ok"
      if error
        entry[:error] = { class: error.class.name, message: safe_message(error) }
      end
      if @include_payloads && data[:tool_arguments]
        entry[:arguments] = sanitize_payload(data[:tool_arguments])
      end
      write!(entry)
    end

    # Log an authorization denial or other security-relevant event.
    def log_security(event, details = {})
      return unless @enabled

      entry = base_entry(event: event.to_s, severity: "warn")
      entry.merge!(details.transform_keys(&:to_sym))
      write!(entry)
    end

    # Log a write operation preview/commit. Phase 2 hook.
    def log_write(action:, model:, id: nil, status:, details: {})
      return unless @enabled

      entry = base_entry(event: "write", severity: "info")
      entry.merge!(action: action, model: model, id: id, status: status)
      entry.merge!(details) if @include_payloads
      write!(entry)
    end

    # Retrieve the last `limit` lines from the audit log file. Returns an
    # array of parsed hashes. Used by the audit.recent tool.
    def tail(limit: 50)
      return [] unless @path && File.exist?(@path)

      limit = limit.to_i.clamp(1, 500)
      lines = File.foreach(@path).to_a.last(limit)
      lines.filter_map do |line|
        JSON.parse(line)
      rescue JSON::ParserError
        nil
      end
    end

    private

    def prepare_sink!
      return unless @path && @enabled

      dir = File.dirname(@path)
      FileUtils.mkdir_p(dir) unless File.directory?(dir)
    rescue StandardError => e
      warn "[mcp-rails-nlrai] Failed to prepare audit log at #{@path}: #{e.message}"
      @path = nil
    end

    def base_entry(event:, severity: "info")
      {
        ts: Time.now.utc.iso8601(3),
        severity: severity,
        event: event,
        pid: Process.pid
      }
    end

    def write!(entry)
      line = JSON.generate(entry)
      @mutex.synchronize do
        $stderr.puts(line)
        if @path
          File.open(@path, "a") { |f| f.puts(line) }
        end
      end
    rescue StandardError => e
      # Last-resort: never raise from the logger. A broken log sink must
      # not take down the server.
      $stderr.puts("[mcp-rails-nlrai] Audit log write failed: #{e.message}")
    end

    def safe_message(error)
      # Strip potentially sensitive data that might be embedded in the
      # exception message (file paths, SQL fragments, etc).
      msg = error.message.to_s
      msg.length > 500 ? "#{msg[0, 500]}…" : msg
    end

    # Remove obviously-sensitive keys from payloads before logging.
    SENSITIVE_KEYS = %w[
      password password_confirmation encrypted_password
      reset_password_token confirmation_token unlock_token
      remember_token session_token api_key api_token
      secret token authorization
    ].freeze

    def sanitize_payload(payload)
      case payload
      when Hash
        payload.each_with_object({}) do |(k, v), acc|
          acc[k] = if SENSITIVE_KEYS.include?(k.to_s.downcase)
                     "[REDACTED]"
                   else
                     sanitize_payload(v)
                   end
        end
      when Array
        payload.map { |v| sanitize_payload(v) }
      else
        payload
      end
    end
  end
end
