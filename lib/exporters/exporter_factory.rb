# frozen_string_literal: true

require_relative "../errors"
require_relative "json_exporter"
require_relative "csv_exporter"
require_relative "yaml_exporter"

module WebDataCollector
  # Creates the right exporter for a format name.
  module ExporterFactory
    EXPORTERS = {
      json: ->(logger) { JsonExporter.new(:json, logger) },
      csv:  ->(logger) { CsvExporter.new(:csv, logger) },
      yaml: ->(logger) { YamlExporter.new(:yaml, logger) }
    }.freeze

    module_function

    def supported
      EXPORTERS.keys
    end

    # @raise [ExportError] for unsupported formats
    def for(format, logger = nil)
      factory = EXPORTERS[format.to_sym]
      unless factory
        raise ExportError,
              "unsupported export format #{format.inspect}; " \
              "supported: #{supported.join(', ')}"
      end
      factory.call(logger)
    end
  end
end
