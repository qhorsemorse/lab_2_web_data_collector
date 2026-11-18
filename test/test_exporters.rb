# frozen_string_literal: true

require_relative "test_helper"

class TestExporters < WebDataCollector::TestCase
  include WebDataCollector

  def items
    ItemCollection.new([
      Item.new(name: "Alpha", price: 1.5, url: "https://e.com/1"),
      Item.new(name: "Beta with \"q\"", price: 2.5, url: "https://e.com/2")
    ])
  end

  def test_json_export_roundtrip
    Dir.mktmpdir do |dir|
      path = File.join(dir, "out", "x.json")
      JsonExporter.new(:json, quiet_logger).export(items, path)
      parsed = JSON.parse(File.read(path))
      assert_equal 2, parsed.size
      # JSON round-trip converts symbol keys to strings
      assert_equal "Alpha", parsed.first["name"]
      assert_equal 1.5, parsed.first["price"]
    end
  end

  def test_csv_export_has_header_and_rows
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.csv")
      CsvExporter.new(:csv, quiet_logger).export(items, path)
      rows = CSV.read(path)
      assert_equal ["name", "price", "url", "collected_at"], rows.first
      assert_equal "Beta with \"q\"", rows[2][0]
    end
  end

  def test_yaml_export_roundtrip
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.yaml")
      YamlExporter.new(:yaml, quiet_logger).export(items, path)
      parsed = YAML.load_file(path)
      assert_equal 2, parsed.size
      assert_equal "Alpha", parsed.first[:name]
    end
  end

  def test_export_rejects_empty_collection
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.json")
      assert_raises(ExportError) do
        JsonExporter.new(:json, quiet_logger).export(ItemCollection.new, path)
      end
    end
  end

  def test_factory_returns_exporter_for_supported_formats
    %i[json csv yaml].each do |fmt|
      exp = ExporterFactory.for(fmt, quiet_logger)
      assert_equal fmt, exp.format
    end
  end

  def test_factory_rejects_unknown_format
    err = assert_raises(ExportError) { ExporterFactory.for(:docx, quiet_logger) }
    assert_match(/unsupported export format/, err.message)
  end
end
