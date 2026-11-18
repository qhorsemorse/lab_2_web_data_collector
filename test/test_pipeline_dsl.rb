# frozen_string_literal: true

require_relative "test_helper"

class TestPipelineDsl < WebDataCollector::TestCase
  include WebDataCollector

  DSL_DIR = File.expand_path("../dsl", __dir__)
  BOOKS_PIPELINE = File.join(DSL_DIR, "books_pipeline.rb")

  DSL_OK = <<~RUBY
    pipeline "Demo" do
      source "https://example.com/catalog"
      extract do
        field :name, selector: ".t", attribute: "title"
        field :price, selector: ".p", type: :float
      end
      filter :price do |v|
        v.to_f > 0
      end
      save_to :sqlite, table: "demo_items"
      export :json, path: "output/demo.json"
    end
  RUBY

  # --- building ---------------------------------------------------------

  def test_builds_config_with_all_parameters
    p = PipelineDSL.build_from_string(DSL_OK)
    assert_equal "Demo", p.name
    assert_equal "https://example.com/catalog", p.source_url
    assert_equal %i[name price], p.field_names
    name = p.fields.find { |f| f.name == :name }
    assert_equal ".t", name.selector
    assert_equal "title", name.attribute
    price = p.fields.find { |f| f.name == :price }
    assert_equal :float, price.type
    assert p.filters.key?(:price)
    assert_equal({ adapter: :sqlite, table: "demo_items" }, p.storage)
    assert_equal({ format: :json, path: "output/demo.json" }, p.export_spec)
  end

  def test_loads_shipped_books_pipeline_file
    p = PipelineDSL.build_from_file(BOOKS_PIPELINE)
    assert_equal "Books catalog", p.name
    assert_equal "https://books.toscrape.com/", p.source_url
    assert_equal %i[name price availability url], p.field_names
    assert_equal({ adapter: :sqlite, table: "books_dsl" }, p.storage)
    assert_equal "output/books_dsl.json", p.export_spec[:path]
    assert_equal %i[availability price], p.filters.keys
  end

  # --- builder-level errors (invalid DSL usage) --------------------------

  def test_keyword_before_pipeline_raises
    src = "source \"https://x.com/\""
    assert_raises(PipelineError) { PipelineDSL.build_from_string(src) }
  end

  def test_field_outside_extract_raises
    src = <<~RUBY
      pipeline "Bad" do
        field :name, selector: ".t"
      end
    RUBY
    err = assert_raises(PipelineError) { PipelineDSL.build_from_string(src) }
    assert_match(/extract/, err.message)
  end

  def test_field_without_selector_raises
    src = <<~RUBY
      pipeline "Bad" do
        extract do
          field :name, selector: nil
        end
      end
    RUBY
    assert_raises(PipelineError) { PipelineDSL.build_from_string(src) }
  end

  def test_unsupported_storage_raises
    src = <<~RUBY
      pipeline "Bad" do
        source "https://x.com/"
        save_to :mongodb
      end
    RUBY
    err = assert_raises(PipelineError) { PipelineDSL.build_from_string(src) }
    assert_match(/mongodb/, err.message)
  end

  def test_second_pipeline_raises
    src = <<~RUBY
      pipeline "A" do
        source "https://x.com/"
      end
      pipeline "B" do
        source "https://y.com/"
      end
    RUBY
    assert_raises(PipelineError) { PipelineDSL.build_from_string(src) }
  end

  def test_missing_dsl_file_raises
    err = assert_raises(PipelineError) do
      PipelineDSL.build_from_file("/definitely/missing.rb")
    end
    assert_match(/not found/, err.message)
  end

  # --- validation errors (invalid pipeline description) -------------------

  def test_validate_requires_source
    p = Pipeline.new("X")
    p.add_field(:a, ".s")
    p.storage = { adapter: :sqlite, table: "t" }
    p.export_spec = { format: :json, path: "output/x.json" }
    err = assert_raises(PipelineValidationError) { p.validate! }
    assert_match(/source/, err.message)
  end

  def test_validate_requires_fields
    p = Pipeline.new("X")
    p.source_url = "https://x.com"
    p.storage = { adapter: :sqlite, table: "t" }
    p.export_spec = { format: :json, path: "output/x.json" }
    err = assert_raises(PipelineValidationError) { p.validate! }
    assert_match(/fields/i, err.message)
  end

  def test_validate_rejects_unknown_filter_field
    p = Pipeline.new("X")
    p.source_url = "https://x.com"
    p.add_field(:a, ".s")
    p.add_filter(:b) { |v| true }
    p.storage = { adapter: :sqlite, table: "t" }
    p.export_spec = { format: :json, path: "output/x.json" }
    err = assert_raises(PipelineValidationError) { p.validate! }
    assert_match(/not_a_field|unknown field :b/, err.message)
  end

  def test_validate_rejects_unsupported_export_format
    p = Pipeline.new("X")
    p.source_url = "https://x.com"
    p.add_field(:a, ".s")
    p.storage = { adapter: :sqlite, table: "t" }
    p.export_spec = { format: :docx, path: "output/x.docx" }
    err = assert_raises(PipelineValidationError) { p.validate! }
    assert_match(/export format/, err.message)
  end

  def test_validate_rejects_bad_table_name
    p = Pipeline.new("X")
    p.source_url = "https://x.com"
    p.add_field(:a, ".s")
    p.storage = { adapter: :sqlite, table: "bad name!" }
    p.export_spec = { format: :json, path: "output/x.json" }
    err = assert_raises(PipelineValidationError) { p.validate! }
    assert_match(/table/i, err.message)
  end

  def test_valid_pipeline_passes_validation
    p = Pipeline.new("X")
    p.source_url = "https://x.com"
    p.add_field(:a, ".s")
    p.storage = { adapter: :sqlite, table: "t" }
    p.export_spec = { format: :json, path: "output/x.json" }
    assert_same p, p.validate!
  end

  # --- runner ------------------------------------------------------------

  def build_runner(dir, collection, parser_error: nil)
    parser = FakeParser.new(collection).tap do |p|
      p.fail_with(parser_error) if parser_error
    end
    connector = FakeConnector.new(1)
    config = Configurator.from_hash(app_config(dir), root: dir)
    [PipelineRunner.new(config, quiet_logger,
                        parser: parser, connector: connector), connector]
  end

  def test_runner_filters_saves_and_exports
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "output"))
      col = items_from_fixture
      runner, connector = build_runner(dir, col)

      p = Pipeline.new("Test pipeline")
      p.source_url = "https://books.toscrape.com/"
      %i[name price availability url].each do |f|
        p.add_field(f, ".dummy")
      end
      p.add_filter(:availability) { |v| v.to_s.include?("In stock") }
      p.storage = { adapter: :sqlite, table: "t" }
      p.export_spec = { format: :json, path: File.join(dir, "output", "p.json") }

      result = runner.run_pipeline(p)
      assert result.success, "expected success, got: #{result.error}"
      assert_equal 3, result.fetched
      assert result.exported
      assert File.file?(File.join(dir, "output", "p.json"))
      exported = JSON.parse(File.read(File.join(dir, "output", "p.json")))
      assert_equal 2, exported.size            # filtered to In stock only
      saved = connector.saved_collections.first
      assert_equal 2, saved.size               # connector got filtered items
    end
  end

  def test_runner_reports_failed_source_stage
    Dir.mktmpdir do |dir|
      runner, _ = build_runner(dir, ItemCollection.new,
                               parser_error: SourceError.new("boom"))
      p = Pipeline.new("T")
      p.source_url = "https://x.com/"
      p.add_field(:a, ".s")
      p.storage = { adapter: :sqlite, table: "t" }
      p.export_spec = { format: :json, path: File.join(dir, "x.json") }
      result = runner.run_pipeline(p)
      refute result.success
      assert_match(/boom/, result.error)
    end
  end

  def test_runner_reports_failed_validation
    Dir.mktmpdir do |dir|
      runner, _ = build_runner(dir, ItemCollection.new)
      p = Pipeline.new("T")
      result = runner.run_pipeline(p) # no source/fields/storage/export
      refute result.success
      assert_match(/validation/, result.error)
    end
  end

  def test_run_file_with_missing_file
    Dir.mktmpdir do |dir|
      runner, _ = build_runner(dir, ItemCollection.new)
      result = runner.run_file("/nonexistent/pipeline.rb")
      refute result.success
      assert_match(/not found/, result.error)
    end
  end
end
