# frozen_string_literal: true

module McpRailsNlrai
  module Tools
    module Read
      class ExportMarkdown < Base
        tool_name "export.markdown"
        title "Export a record to markdown"
        description <<~DESC.strip
          Serialize a record as a markdown file with YAML frontmatter and
          optionally write it to disk. The destination path must resolve
          inside one of the directories declared in `export.paths` of the
          config. Includes named associations.

          If `path` is omitted, the markdown content is returned in the
          response text without writing to disk.
        DESC
        input_schema(
          properties: {
            model: { type: "string" },
            id: { description: "Primary key value" },
            include: {
              type: "array",
              items: { type: "string" },
              description: "Association names to include"
            },
            path: {
              type: "string",
              description: "Optional destination path. Must be inside export.paths."
            }
          },
          required: %w[model id],
          additionalProperties: false
        )
        output_schema(
          properties: {
            path: { type: "string" },
            bytes_written: { type: "integer" },
            content: { type: "string" }
          }
        )
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false,
          title: "Export to markdown"
        )

        def self.call(model:, id:, include: nil, path: nil, server_context:)
          safely(server_context: server_context) do
            if path && Thread.current[:mcp_rails_nlrai_transport] == :http
              raise InvalidInputError,
                    "export.markdown: 'path' is not allowed over HTTP transport. " \
                    "Omit 'path' to receive the content in the response."
            end

            mc = authorization.authorize_read!(model)
            record = mc.ar_class.find(id)
            hash = serializer.call(record, mc, include_associations: include)
            content = markdown_serializer.call(hash)

            if path
              resolved = path_guard.resolve!(path)
              path_guard.ensure_parent!(resolved)
              File.write(resolved, content)
              json_response(
                {
                  path: resolved.to_s,
                  bytes_written: content.bytesize
                },
                summary: "Wrote #{content.bytesize} bytes to #{resolved}"
              )
            else
              MCP::Tool::Response.new(
                [
                  { type: "text", text: "Markdown export for #{model}##{id} (not persisted)" },
                  { type: "text", text: content }
                ],
                structured_content: { content: content }
              )
            end
          end
        end
      end
    end
  end
end
