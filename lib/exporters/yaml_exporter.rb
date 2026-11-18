# frozen_string_literal: true

require "yaml"
require_relative "json_exporter"

module WebDataCollector
  # YAML exporter.
  class YamlExporter < Exporter
    private

    def render(items)
      YAML.dump(items.to_export)
    end
  end
end
