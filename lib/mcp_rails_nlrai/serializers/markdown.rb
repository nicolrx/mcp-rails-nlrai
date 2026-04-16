# frozen_string_literal: true

require "yaml"

module McpRailsNlrai
  module Serializers
    # Converts a Record hash into a Markdown file with YAML frontmatter.
    # Intended for export.markdown which writes to a path-guarded location.
    #
    # Conventions:
    # - Frontmatter contains all scalar attributes (strings, numbers, bool,
    #   dates). Associations go below under their own sections.
    # - The "body" is picked from the first of these fields, in order:
    #   content, body, html, text, description. Other long-text fields are
    #   emitted as additional sections.
    # - HTML is written as-is inside a fenced block; the consumer decides
    #   whether to further convert it. A phase 2 task may add reverse-
    #   markdown conversion.
    class Markdown
      BODY_CANDIDATES = %w[content body html text description].freeze
      FRONTMATTER_SKIP_LONG_THRESHOLD = 500

      def call(record_hash)
        attrs = record_hash.reject { |k, _| k.to_s.start_with?("_") }
        frontmatter, sections = split(attrs)
        frontmatter["_model"] = record_hash["_model"] if record_hash["_model"]
        frontmatter["_primary_key_value"] = record_hash["_primary_key_value"] if record_hash.key?("_primary_key_value")

        io = +"---\n"
        io << YAML.dump(frontmatter).sub(/^---\n/, "")
        io << "---\n\n"
        sections.each do |title, body|
          io << "## #{title}\n\n"
          io << body.to_s
          io << "\n\n"
        end

        if (associations = record_hash["_associations"])
          io << render_associations(associations)
        end

        io
      end

      private

      def split(attrs)
        frontmatter = {}
        sections = {}
        body_taken = false

        # First pass: pick the main body from the preferred candidates.
        BODY_CANDIDATES.each do |key|
          next unless attrs.key?(key) && long_text?(attrs[key])

          sections["Body"] = attrs[key]
          attrs = attrs.reject { |k, _| k == key }
          body_taken = true
          break
        end

        attrs.each do |key, value|
          if long_text?(value)
            sections[humanize(key)] = value
          else
            frontmatter[key] = value
          end
        end

        # If we didn't identify a body, the first long section becomes one.
        if !body_taken && sections.any?
          first_key = sections.keys.first
          sections = { "Body" => sections.delete(first_key) }.merge(sections)
        end

        [frontmatter, sections]
      end

      def long_text?(value)
        value.is_a?(String) && value.length >= FRONTMATTER_SKIP_LONG_THRESHOLD
      end

      def humanize(key)
        key.to_s.tr("_", " ").capitalize
      end

      def render_associations(associations)
        out = +"## Associations\n\n"
        associations.each do |name, value|
          out << "### #{name}\n\n"
          out << "```yaml\n"
          out << YAML.dump(value).sub(/^---\n/, "")
          out << "```\n\n"
        end
        out
      end
    end
  end
end
