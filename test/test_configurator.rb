# frozen_string_literal: true

require_relative "test_helper"

class TestConfigurator < WebDataCollector::TestCase
  include WebDataCollector

  def write_yml(path, content)
    File.write(path, content)
  end

  VALID_YML = <<~YML
    application:
      name: test
      log_level: info
    source:
      url: "https://books.toscrape.com/"
      timeout: 10
    database:
      adapter: sqlite
      path: "data/t.sqlite3"
      table: items
    output:
      directory: "output"
      format: json
    parser:
      item_selector: "article.product_pod"
      fields:
        name:
          selector: "h3 a"
  YML

  def test_loads_valid_config
    Dir.mktmpdir do |dir|
      file = File.join(dir, "settings.yml")
      write_yml(file, VALID_YML)
      cfg = Configurator.new(file, root: dir).load!
      assert_equal "https://books.toscrape.com/", cfg[:source][:url]
      # YAML values stay as loaded (strings); symbols are used via to_sym
      assert_equal :sqlite, cfg[:database][:adapter].to_sym
      assert_equal :json, cfg[:output][:format].to_sym
    end
  end

  def test_missing_file_raises
    assert_raises(ConfigError) do
      Configurator.new("/nonexistent/nope.yml").load!
    end
  end

  def test_missing_required_parameter_raises
    Dir.mktmpdir do |dir|
      file = File.join(dir, "s.yml")
      write_yml(file, VALID_YML.sub("url: \"https://books.toscrape.com/\"", ""))
      err = assert_raises(ConfigError) { Configurator.new(file, root: dir).load! }
      assert_match(/source\.url/, err.message)
    end
  end

  def test_invalid_url_raises
    Dir.mktmpdir do |dir|
      file = File.join(dir, "s.yml")
      write_yml(file, VALID_YML.sub("https://books.toscrape.com/", "ftp://bad"))
      err = assert_raises(ConfigError) { Configurator.new(file, root: dir).load! }
      assert_match(/http/, err.message)
    end
  end

  def test_bad_log_level_raises
    Dir.mktmpdir do |dir|
      file = File.join(dir, "s.yml")
      write_yml(file, VALID_YML.sub("log_level: info", "log_level: noisy"))
      assert_raises(ConfigError) { Configurator.new(file, root: dir).load! }
    end
  end

  def test_bad_export_format_raises
    Dir.mktmpdir do |dir|
      file = File.join(dir, "s.yml")
      write_yml(file, VALID_YML.sub("format: json", "format: docx"))
      err = assert_raises(ConfigError) { Configurator.new(file, root: dir).load! }
      assert_match(/output\.format/, err.message)
    end
  end

  def test_bad_field_selector_raises
    Dir.mktmpdir do |dir|
      file = File.join(dir, "s.yml")
      write_yml(file, VALID_YML.sub("selector: \"h3 a\"", "selector: \"\""))
      assert_raises(ConfigError) { Configurator.new(file, root: dir).load! }
    end
  end

  def test_unvalidated_access_raises
    c = Configurator.new("nowhere.yml")
    assert_raises(ConfigError) { c[:source] }
  end

  def test_resolves_absolute_paths
    Dir.mktmpdir do |dir|
      file = File.join(dir, "s.yml")
      write_yml(file, VALID_YML)
      cfg = Configurator.new(file, root: dir)
      cfg.load!
      assert_equal File.join(dir, "data", "t.sqlite3"), cfg.db_path.to_s
      assert File.directory?(dir) && cfg.output_dir.to_s.start_with?(dir)
    end
  end
end
