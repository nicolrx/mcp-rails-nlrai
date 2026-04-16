# frozen_string_literal: true

module McpRailsNlrai
  class Error < StandardError; end

  # Raised when the config file is missing, malformed, or refers to models
  # that cannot be resolved.
  class ConfigurationError < Error; end

  # Raised when a tool attempts an action not allowed by the authorization
  # layer (model not allowlisted, field denied, action not permitted).
  class AuthorizationError < Error; end

  # Raised when an export path falls outside the configured allowlist.
  class PathViolationError < Error; end

  # Raised when a tool receives input that fails validation beyond what the
  # JSON schema can express (e.g., unknown model, invalid UUID format).
  class InvalidInputError < Error; end

  # Raised for conditions that the tool cannot recover from and that should
  # bubble up as generic tool errors to the MCP client.
  class ToolError < Error; end
end
