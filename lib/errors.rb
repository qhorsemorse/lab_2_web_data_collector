# frozen_string_literal: true

module WebDataCollector
  # Base class for all application errors.
  class Error < StandardError; end

  # Raised when configuration is missing, malformed or insecure.
  class ConfigError < Error; end

  # Raised when the source page cannot be fetched (network, timeout, HTTP error).
  class SourceError < Error; end

  # Raised when HTML structure does not match the documented selectors.
  class ParseError < Error; end

  # Raised on SQLite problems.
  class DatabaseError < Error; end

  # Raised on export problems (unsupported format, bad path, IO failure).
  class ExportError < Error; end

  # Base class for DSL / pipeline errors.
  class PipelineError < Error; end

  # Raised when a pipeline description fails validation (before execution).
  class PipelineValidationError < PipelineError; end
end
