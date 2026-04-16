# frozen_string_literal: true

require "pathname"

module McpRailsNlrai
  # Prevents directory traversal attacks on export tools. Any path passed
  # by a tool must resolve (after symlink expansion) to a subdirectory of
  # one of the paths declared in `export.paths`.
  #
  # This class is aggressive by design:
  # - `..` segments are normalized
  # - symlinks are resolved via Pathname#realpath when the target exists
  # - when the target file does not yet exist, the nearest existing ancestor
  #   is realpathed and the final segment re-attached
  # - the resolved path must be == or descend from an allowed root
  class PathGuard
    def initialize(allowed_roots)
      @roots = Array(allowed_roots).map do |root|
        Pathname.new(root).expand_path
      end.freeze
    end

    attr_reader :roots

    # Given an input path (absolute or relative to cwd), ensure it is safe
    # to write to. Returns the canonicalized absolute Pathname on success,
    # raises PathViolationError otherwise.
    #
    # @param input [String]
    # @return [Pathname]
    def resolve!(input)
      raise PathViolationError, "Path cannot be empty" if input.to_s.strip.empty?
      raise PathViolationError, "Null byte in path" if input.include?("\0")

      candidate = Pathname.new(input).expand_path
      resolved = safe_canonicalize(candidate)

      unless under_allowed_root?(resolved)
        raise PathViolationError, "Path #{resolved} is outside allowed roots"
      end

      resolved
    end

    # True if the given path is already resolved and inside an allowed root.
    def safe?(input)
      resolve!(input)
      true
    rescue PathViolationError
      false
    end

    # Create the parent directory of `resolved` if needed, still bounded.
    def ensure_parent!(resolved)
      parent = resolved.parent
      return if parent.directory?

      # Re-check that the parent is still under an allowed root before mkdir.
      raise PathViolationError, "Parent #{parent} is outside allowed roots" unless under_allowed_root?(parent)

      parent.mkpath
    end

    private

    # Resolve symlinks and .. segments. If the path doesn't exist yet,
    # climb up until we find an existing ancestor, realpath that, and
    # re-append the missing tail. This prevents crafting paths like
    # "tmp/../../../etc/passwd" that don't yet exist.
    def safe_canonicalize(pathname)
      return pathname.realpath if pathname.exist?

      existing = pathname
      tail = []
      until existing.exist? || existing.root?
        tail.unshift(existing.basename)
        existing = existing.parent
      end

      raise PathViolationError, "No existing ancestor for #{pathname}" unless existing.exist?

      existing.realpath.join(*tail)
    end

    def under_allowed_root?(pathname)
      pathname_str = pathname.to_s
      @roots.any? do |root|
        root_str = root.exist? ? root.realpath.to_s : root.to_s
        # Match exact root OR path that begins with "root/"
        pathname_str == root_str || pathname_str.start_with?("#{root_str}/")
      end
    end
  end
end
