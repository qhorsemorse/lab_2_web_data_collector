# frozen_string_literal: true

# Common test bootstrap: loads all lib files (no network needed).
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "logger"
require "json"
require "yaml"
require "csv"

require "errors"
require "item"
require "item_collection"
require "configurator"
require "logger_factory"
require "simple_website_parser"
require "database_connector"
require "exporters/exporter_factory"
require "engine"
require "pipeline"
require "pipeline_dsl"
require "pipeline_runner"

module WebDataCollector
  # A fragment of a catalog page modelled on books.toscrape.com:
  # 3 valid records + 1 broken record (missing required price field).
  CATALOG_FIXTURE = <<~HTML
    <!DOCTYPE html>
    <html lang="en">
    <head><title>Catalog page</title></head>
    <body>
    <div class="page_inner">
      <ul class="active">

        <li>
          <article class="product_pod">
            <div class="image_container">
              <a href="catalogue/a-light-in-the-attic_1000/index.html">
                <img src="media/cache/2c/2cdad67c44b002e7ead0cc35693c0e8b.jpg"
                     alt="A Light in the Attic" class="thumbnail">
              </a>
            </div>
            <p class="star-rating Three"><i class="icon-star"></i></p>
            <h3><a href="catalogue/a-light-in-the-attic_1000/index.html"
                   title="A Light in the Attic">A Light in the ...</a></h3>
            <div class="product_price">
              <p class="price_color">&#163;51.77</p>
              <p class="instock availability"><i class="icon-ok"></i> In stock </p>
            </div>
          </article>
        </li>

        <li>
          <article class="product_pod">
            <div class="image_container">
              <a href="catalogue/the-requiem-red_1001/index.html">
                <img src="media/cache/2c/req.jpg" alt="The Requiem Red" class="thumbnail">
              </a>
            </div>
            <p class="star-rating One"><i class="icon-star"></i></p>
            <h3><a href="catalogue/the-requiem-red_1001/index.html"
                   title="The Requiem Red">The Requiem Red</a></h3>
            <div class="product_price">
              <p class="price_color">&#163;6.95</p>
              <p class="instock availability">Out of stock</p>
            </div>
          </article>
        </li>

        <li>
          <article class="product_pod">
            <div class="image_container">
              <a href="catalogue/this-side-that-side_1002/index.html">
                <img src="media/cache/2c/tts.jpg" alt="This Side, That Side" class="thumbnail">
              </a>
            </div>
            <p class="star-rating Four"><i class="icon-star"></i></p>
            <h3><a href="catalogue/this-side-that-side_1002/index.html"
                   title="This Side, That Side (cursed) &amp; Other Tales">This Side, That Side</a></h3>
            <div class="product_price">
              <p class="price_color">&#163;53.74</p>
              <p class="instock availability"><i class="icon-ok"></i> In stock</p>
            </div>
          </article>
        </li>

        <li>
          <article class="product_pod">
            <h3><a href="catalogue/broken-record_1003/index.html"
                   title="Broken Record">Broken Record</a></h3>
            <div class="product_price">
              <p class="instock availability">In stock</p>
            </div>
          </article>
        </li>

      </ul>
    </div>
    </body>
    </html>
  HTML

  CATALOG_CONFIG = {
    source: { url: "https://books.toscrape.com/", timeout: 10 },
    parser: {
      item_selector: "article.product_pod",
      fields: {
        name: { selector: "h3 a", attribute: "title" },
        price: { selector: "p.price_color", type: :float },
        availability: { selector: "p.instock.availability" },
        url: { selector: "a", attribute: "href" }
      }
    }
  }.freeze
end

class FakeParser
  # Test double for SimpleWebsiteParser.
  attr_reader :parsed_with

  def initialize(collection, captured: nil)
    @collection = collection
    @error = nil
    @captured = captured
  end

  def parse
    captured << :parse if @captured
    raise @error if @error
    @collection
  end

  def fail_with(error)
    @error = error
    self
  end
end

class FakeConnector
  # Test double for DatabaseConnector.
  attr_reader :saved_collections, :closed

  def initialize(saved = 1)
    @saved = saved
    @error = nil
    @saved_collections = []
    @closed = false
  end

  def save(items)
    raise @error if @error
    @saved_collections << items
    @saved
  end

  def fail_with(error)
    @error = error
    self
  end

  def close!
    @closed = true
    self
  end
end

class WebDataCollector::TestCase < Minitest::Test
  def quiet_logger
    logger = Logger.new(File::NULL)
    logger.level = Logger::FATAL
    logger
  end

  def app_config(tmpdir)
    {
      application: { name: "test_app", log_level: :info },
      source: { url: "https://books.toscrape.com/", timeout: 10 },
      database: { adapter: :sqlite,
                  path: File.join(tmpdir, "data", "test.sqlite3"),
                  table: "items", unique_field: :url },
      parser: { item_selector: "article.product_pod",
                fields: WebDataCollector::CATALOG_CONFIG[:parser][:fields] },
      output: { directory: File.join(tmpdir, "output"), format: :json,
                file_name: "items.json" }
    }
  end

  def items_from_fixture
    WebDataCollector::SimpleWebsiteParser
      .new(WebDataCollector::CATALOG_CONFIG, quiet_logger)
      .parse_html(WebDataCollector::CATALOG_FIXTURE, "https://books.toscrape.com/")
  end
end
