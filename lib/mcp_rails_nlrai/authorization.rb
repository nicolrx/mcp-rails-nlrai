# frozen_string_literal: true

module McpRailsNlrai
  # Single source of truth for "can this operation happen?" Every tool
  # routes through this class before touching ActiveRecord.
  #
  # The authorization layer does NOT trust annotations, client claims, or
  # anything the LLM may have constructed. It validates each request
  # independently against the loaded Configuration.
  class Authorization
    def initialize(configuration)
      @config = configuration
    end

    # Ensure the given model is declared and readable. Returns the
    # ModelConfig on success; raises AuthorizationError on failure.
    def authorize_read!(model_name)
      mc = @config.model(model_name)
      raise AuthorizationError, "Model not exposed: #{model_name}" unless mc
      raise AuthorizationError, "Read not allowed on #{model_name}" unless mc.read?

      ensure_class!(mc)
      mc
    end

    # Ensure the given action is allowed for the model. Used by write tools
    # (deferred to phase 2 but we expose the method now so the surface is
    # stable).
    def authorize_write!(model_name, action)
      mc = @config.model(model_name)
      raise AuthorizationError, "Model not exposed: #{model_name}" unless mc
      raise AuthorizationError, "Write #{action} not allowed on #{model_name}" unless mc.write?(action)

      ensure_class!(mc)
      mc
    end

    # Filter a hash of attributes to only those that are safe to expose.
    #
    # @param model_config [ModelConfig]
    # @param attrs [Hash]
    # @return [Hash] filtered attributes
    def filter_read_fields(model_config, attrs)
      safe = safe_field_set(model_config)
      attrs.each_with_object({}) do |(k, v), acc|
        key = k.to_s
        acc[key] = v if safe.include?(key)
      end
    end

    # @return [Array<String>] column names safe to read for this model
    def safe_read_fields(model_config)
      safe_field_set(model_config).to_a
    end

    private

    def ensure_class!(model_config)
      return model_config.ar_class if model_config.ar_class

      raise AuthorizationError, "Model #{model_config.name} cannot be resolved as an ActiveRecord class"
    end

    def safe_field_set(model_config)
      klass = model_config.ar_class
      all = klass.columns_hash.keys.map(&:to_s)
      allow = model_config.allowed_fields
      retained = (allow == :all ? all : (all & allow))
      (retained - model_config.denied_fields).to_set
    end
  end
end
