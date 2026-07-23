# frozen_string_literal: true

require "yaml"
require "erb"
require "pathname"

module McpRailsNlrai
  # Configuration loaded from config/mcp_rails_nlrai.yml in the host app.
  #
  # Deny-by-default: a model that is not declared is not exposed. A field
  # that is not in the allow list (or is in the deny list) is never returned.
  #
  # Structure (see generator template for full reference):
  #
  #   auth:
  #     api_key: <%= ENV["MCP_RAILS_NLRAI_API_KEY"] %>
  #
  #   models:
  #     Article:
  #       read: true
  #       write: [create, update]
  #       fields:
  #         deny: [internal_notes]
  #
  #   export:
  #     paths:
  #       - tmp/mcp_exports
  #
  #   audit_log:
  #     path: log/mcp_rails_nlrai_audit.log
  #
  class Configuration
    DEFAULT_EXPORT_DIR = "tmp/mcp_exports"
    DEFAULT_AUDIT_PATH = "log/mcp_rails_nlrai_audit.log"
    DEFAULT_PENDING_TTL = 300
    DEFAULT_MAX_LIMIT = 200
    DEFAULT_SESSION_IDLE_TIMEOUT = 1800

    attr_reader :app_root, :raw, :models, :export_paths, :audit_path,
                :api_key, :pending_ttl, :max_limit, :server_name,
                :http_allowed_origins, :http_allowed_hosts, :session_idle_timeout

    # @param path [String, Pathname, nil] Path to the YAML config. If nil,
    #   looks for config/mcp_rails_nlrai.yml under app_root.
    # @param app_root [String, Pathname] Absolute path to the host Rails app.
    def self.load(path: nil, app_root: Dir.pwd)
      config_path = path || File.join(app_root, "config", "mcp_rails_nlrai.yml")
      raise ConfigurationError, "Config file not found at #{config_path}" unless File.exist?(config_path)

      rendered = ERB.new(File.read(config_path)).result
      raw = YAML.safe_load(rendered, aliases: true, permitted_classes: [Symbol])
      raise ConfigurationError, "Config file is empty" if raw.nil? || raw.empty?

      new(raw: raw, app_root: app_root)
    end

    def initialize(raw:, app_root:)
      @raw = raw.with_indifferent_access
      @app_root = Pathname.new(app_root).expand_path
      parse!
    end

    # @return [ModelConfig, nil]
    def model(name)
      @models[name.to_s]
    end

    def model?(name)
      @models.key?(name.to_s)
    end

    def allowed_models
      @models.keys
    end

    def audit_log_enabled?
      @audit_enabled
    end

    def audit_include_payloads?
      @audit_include_payloads
    end

    def http_enabled?
      @http_enabled
    end

    def http_stateless?
      @http_stateless
    end

    def http_verbose_health?
      @http_verbose_health
    end

    private

    def parse!
      @server_name = (@raw[:server_name] || "mcp-rails-nlrai").to_s
      @api_key = @raw.dig(:auth, :api_key)
      @max_limit = (@raw.dig(:limits, :max_records_per_list) || DEFAULT_MAX_LIMIT).to_i
      @pending_ttl = (@raw.dig(:pending_actions, :ttl_seconds) || DEFAULT_PENDING_TTL).to_i

      parse_models!
      parse_export!
      parse_audit!
      parse_http!
    end

    def parse_models!
      raw_models = @raw[:models] || {}
      @models = raw_models.each_with_object({}) do |(name, cfg), acc|
        acc[name.to_s] = ModelConfig.new(name: name.to_s, raw: cfg)
      end.freeze
    end

    def parse_export!
      paths = Array(@raw.dig(:export, :paths))
      paths = [DEFAULT_EXPORT_DIR] if paths.empty?
      @export_paths = paths.map do |p|
        Pathname.new(p).absolute? ? Pathname.new(p) : @app_root.join(p)
      end.map { |p| p.expand_path.to_s }.freeze
    end

    def parse_audit!
      audit = @raw[:audit_log] || {}
      @audit_enabled = audit.fetch(:enabled, true)
      path = audit[:path] || DEFAULT_AUDIT_PATH
      @audit_path = Pathname.new(path).absolute? ? path : @app_root.join(path).to_s
      @audit_include_payloads = audit.fetch(:include_payloads, true)
    end

    def parse_http!
      http = @raw[:http] || {}
      @http_enabled = http.fetch(:enabled, false) == true
      @http_allowed_origins = Array(http[:allowed_origins]).map(&:to_s).freeze
      # Host names this server answers on (public domain, proxy alias…).
      # Consumed by the MCP transport's DNS-rebinding check, which otherwise
      # only accepts loopback.
      @http_allowed_hosts = Array(http[:allowed_hosts]).map { |h| h.to_s.strip.downcase }.reject(&:empty?).freeze
      timeout = http.key?(:session_idle_timeout) ? http[:session_idle_timeout] : DEFAULT_SESSION_IDLE_TIMEOUT
      @session_idle_timeout = timeout.nil? ? nil : timeout.to_i
      @http_stateless = http.fetch(:stateless, false) == true
      @http_verbose_health = http.fetch(:verbose_health, false) == true
    end
  end

  # Per-model configuration derived from one entry under `models:`.
  #
  # - read: true/false (defaults to false if not declared)
  # - write: array of allowed actions [:create, :update, :destroy]
  # - fields.allow: either :all (default) or an array of column names
  # - fields.deny: array of column names always removed from serialization
  # - searchable: explicit allowlist of string columns for records.search
  #   (defaults to all string/text columns not in fields.deny)
  #
  class ModelConfig
    WRITE_ACTIONS = %i[create update destroy].freeze

    attr_reader :name, :raw

    def initialize(name:, raw:)
      @name = name.to_s
      @raw = (raw || {}).with_indifferent_access
    end

    def read?
      @raw[:read] == true
    end

    def write_actions
      list = @raw[:write]
      return [] unless list

      return WRITE_ACTIONS if list == true

      Array(list).map(&:to_sym) & WRITE_ACTIONS
    end

    def write?(action)
      write_actions.include?(action.to_sym)
    end

    def allowed_fields
      allow = @raw.dig(:fields, :allow)
      return :all if allow.nil? || allow == "all" || allow == :all || allow == true

      Array(allow).map(&:to_s)
    end

    def denied_fields
      Array(@raw.dig(:fields, :deny)).map(&:to_s)
    end

    def searchable_fields
      list = @raw[:searchable]
      return nil if list.nil?

      Array(list).map(&:to_s)
    end

    # Resolve the AR class at runtime. Returns nil if not constantizable.
    def ar_class
      @ar_class ||= @name.safe_constantize
    end
  end
end
