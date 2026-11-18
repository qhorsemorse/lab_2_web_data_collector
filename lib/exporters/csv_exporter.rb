# frozen_string_literal: true

require "csv"
require_relative "json_exporter"

module WebDataCollector
  # CSV exporter. The header is the union of all item keys
  # (first-seen order), so heterogeneous items still round-trip.
  class CsvExporter < Exporter
    private

    def render(items)
      rows = items.to_export
      headers = rows.flat_map { |r| r.keys.map(&:to_s) }.uniq
      CSV.generate do |csv|
        csv << headers
        rows.each do |row|
          csv << headers.map { |h| row[h.to_sym] }
        end
      end
    end
  end
end
