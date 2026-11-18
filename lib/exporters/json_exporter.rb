# frozen_string_literal: true

require "json"
require "fileutils"
require_relative "../errors"
require_relative "../item_collection"

module WebDataCollector
  # Base class for exporters: turns an ItemCollection into a file.
  class Exporter
    attr_reader :format, :logger

    # @param format [Symbol] export format name
    # @param logger [Logger, nil]
    def initialize(format, logger = nil)
      @format = format
      @logger = logger || Logger.new($stdout)
    end

    # Writes items to path. Returns the absolute path written.
    # @param items [ItemCollection, Array]
    # @param path  [String, Pathname]
    # @return [String]
    # @raise [ExportError]
    def export(items, path)
      items = items.is_a?(ItemCollection) ? items : ItemCollection.new(items)
      raise ExportError, "nothing to export (empty collection)" if items.empty?

      path = path.to_s
      dir = File.dirname(path)
      FileUtils.mkdir_p(dir) unless File.directory?(dir)

      begin
        File.open(path, "w") { |f| f.write(render(items)) }
      rescue StandardError => e
        raise ExportError, "cannot write #{path}: #{e.class}: #{e.message}"
      end

      @logger.info "Exported #{items.size} record(s) as #{format} -> #{path}"
      File.expand_path(path)
    end

    private

    # Subclasses implement this: ItemCollection -> String.
    def render(_items)
      raise NotImplementedError
    end
  end

  # JSON exporter (recommended default format for the lab).
  class JsonExporter < Exporter
    private

    def render(items)
      JSON.pretty_generate(items.to_export)
    end
  end
end
