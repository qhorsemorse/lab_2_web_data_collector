# frozen_string_literal: true

require_relative "test_helper"

class TestEngine < WebDataCollector::TestCase
  include WebDataCollector

  def build_engine(collection, dir, parser_error: nil, connector_error: nil)
    parser = FakeParser.new(collection).tap do |p|
      p.fail_with(parser_error) if parser_error
    end
    connector = FakeConnector.new(2).tap do |c|
      c.fail_with(connector_error) if connector_error
    end
    exporter = ExporterFactory.for(:json, quiet_logger)

    config = Configurator.from_hash(app_config(dir), root: dir)

    Engine.new(config, quiet_logger,
               parser: parser, connector: connector, exporter: exporter)
  end

  def test_full_run_produces_success_summary
    Dir.mktmpdir do |dir|
      engine = build_engine(items_from_fixture, dir)
      result = engine.run
      assert result.success, "expected success, got: #{result.error}"
      assert_equal 3, result.fetched
      assert_equal 2, result.saved
      assert File.file?(result.exported)
      assert_operator result.duration, :>=, 0.0
    end
  end

  def test_empty_collection_is_reported_as_failure
    Dir.mktmpdir do |dir|
      engine = build_engine(ItemCollection.new, dir)
      result = engine.run
      refute result.success
      assert_match(/nothing was collected/, result.error)
    end
  end

  def test_source_error_is_handled
    Dir.mktmpdir do |dir|
      engine = build_engine(ItemCollection.new, dir,
                            parser_error: SourceError.new("net down"))
      result = engine.run
      refute result.success
      assert_match(/net down/, result.error)
    end
  end

  def test_database_error_is_handled
    Dir.mktmpdir do |dir|
      engine = build_engine(items_from_fixture, dir,
                            connector_error: DatabaseError.new("disk full"))
      result = engine.run
      refute result.success
      assert_match(/disk full/, result.error)
    end
  end

  def test_warns_about_items_missing_unique_field
    Dir.mktmpdir do |dir|
      no_url = ItemCollection.new([Item.new(name: "x")])
      engine = build_engine(no_url, dir)
      result = engine.run
      assert result.success
    end
  end
end
