# frozen_string_literal: true

module McpRailsNlrai
  # Runtime introspection of ActiveRecord models. Used by schema tools to
  # describe models, and by authorization to filter fields.
  class Introspection
    def initialize(configuration)
      @config = configuration
    end

    # @return [Array<Hash>] One entry per allowlisted model with basic info.
    def list_models
      @config.allowed_models.sort.filter_map do |name|
        mc = @config.model(name)
        klass = mc.ar_class
        next nil unless klass

        {
          name: name,
          table_name: klass.table_name,
          read: mc.read?,
          write_actions: mc.write_actions,
          primary_key: klass.primary_key,
          record_count_hint: safe_count(klass)
        }
      end
    end

    # Full description of a single model, with columns, associations and
    # validations, filtered through the field deny list.
    #
    # @param name [String]
    # @return [Hash]
    def describe(name)
      mc = @config.model(name)
      raise AuthorizationError, "Model not exposed: #{name}" unless mc&.read?

      klass = mc.ar_class
      raise InvalidInputError, "Model #{name} cannot be resolved" unless klass

      {
        name: name,
        table_name: klass.table_name,
        primary_key: klass.primary_key,
        read: mc.read?,
        write_actions: mc.write_actions,
        columns: filtered_columns(klass, mc),
        associations: associations(klass, mc),
        validations: validations(klass, mc),
        scopes: [] # reserved for phase 2
      }
    end

    # List of column names that are safe to serialize for this model.
    #
    # @param klass [Class]
    # @param model_config [ModelConfig]
    # @return [Array<String>]
    def safe_columns(klass, model_config)
      all = klass.columns_hash.keys.map(&:to_s)
      allow = model_config.allowed_fields
      retained = (allow == :all ? all : (all & allow))
      retained - model_config.denied_fields
    end

    # Text/string columns that can be used by records.search.
    #
    # @return [Array<String>]
    def searchable_columns(klass, model_config)
      explicit = model_config.searchable_fields
      safe = safe_columns(klass, model_config)
      candidates = if explicit
                     explicit & safe
                   else
                     klass.columns.select { |c| %i[string text].include?(c.type) }.map(&:name)
                   end
      candidates & safe
    end

    private

    def filtered_columns(klass, model_config)
      safe = safe_columns(klass, model_config)
      klass.columns.filter_map do |col|
        next nil unless safe.include?(col.name)

        {
          name: col.name,
          type: col.type.to_s,
          sql_type: col.sql_type,
          null: col.null,
          default: col.default,
          primary: col.name == klass.primary_key
        }
      end
    end

    def associations(klass, _model_config)
      klass.reflect_on_all_associations.map do |assoc|
        {
          name: assoc.name.to_s,
          macro: assoc.macro.to_s,
          class_name: safe_association_class(assoc),
          foreign_key: assoc.foreign_key,
          polymorphic: assoc.polymorphic? || false,
          through: assoc.options[:through]&.to_s
        }
      end
    end

    def validations(klass, model_config)
      safe = safe_columns(klass, model_config)
      klass.validators.filter_map do |v|
        attrs = v.attributes.map(&:to_s)
        visible = attrs & safe
        next nil if visible.empty?

        {
          kind: v.kind.to_s,
          attributes: visible,
          options: v.options.transform_keys(&:to_s).reject { |k, _| k == "if" || k == "unless" }
        }
      end
    end

    def safe_association_class(assoc)
      assoc.options[:class_name].to_s if assoc.options[:class_name]
    rescue StandardError
      nil
    end

    def safe_count(klass)
      klass.unscoped.limit(1).count
      :available
    rescue StandardError
      :unavailable
    end
  end
end
