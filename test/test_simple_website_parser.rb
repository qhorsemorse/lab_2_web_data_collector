# frozen_string_literal: true

require_relative "test_helper"

class TestSimpleWebsiteParser < WebDataCollector::TestCase
  include WebDataCollector

  def parser
    SimpleWebsiteParser.new(CATALOG_CONFIG, quiet_logger)
  end

  def test_parses_fixture_into_items
    col = parser.parse_html(CATALOG_FIXTURE, "https://books.toscrape.com/")
    assert_kind_of ItemCollection, col
    assert_equal 3, col.size # 4th record has no price -> skipped
  end

  def test_extracts_fields_of_first_record
    col = parser.parse_html(CATALOG_FIXTURE, "https://books.toscrape.com/")
    first = col[0]
    assert_equal "A Light in the Attic", first[:name]
    assert_equal 51.77, first[:price]
    assert_equal "In stock", first[:availability]
    assert_equal "https://books.toscrape.com/catalogue/a-light-in-the-attic_1000/index.html",
                 first[:url]
  end

  def test_normalizes_price_and_keeps_it_numeric
    col = parser.parse_html(CATALOG_FIXTURE, "https://books.toscrape.com/")
    assert_kind_of Float, col[0][:price]
    assert_operator col[0][:price], :>, 0
  end

  def test_skips_record_missing_required_field
    col = parser.parse_html(CATALOG_FIXTURE, "https://books.toscrape.com/")
    names = col.map { |i| i[:name] }
    refute_includes names, "Broken Record"
  end

  def test_optional_field_is_allowed_to_be_missing
    cfg = CATALOG_CONFIG.dup
    fields = cfg[:parser][:fields].dup
    fields.delete(:availability)
    fields[:availability] = { selector: "p.instock.availability", required: false }
    cfg[:parser] = cfg[:parser].dup
    cfg[:parser][:fields] = fields
    col = SimpleWebsiteParser.new(cfg, quiet_logger)
          .parse_html("<html><body><article class='product_pod'>" \
                      "<h3><a title='Solo'>Solo</a></h3>" \
                      "<p class='price_color'>\u00a312.00</p>" \
                      "</article></body></html>")
    assert_equal 1, col.size
    assert_nil col[0][:availability]
    assert_equal 12.0, col[0][:price]
  end

  def test_raises_parse_error_when_no_elements_match
    assert_raises(ParseError) do
      parser.parse_html("<html><body><p>nothing here</p></body></html>",
                        "https://x.com/")
    end
  end

  def test_raises_parse_error_when_fields_missing
    cfg = CATALOG_CONFIG.dup
    cfg[:parser] = { item_selector: "article.product_pod", fields: {} }
    p = SimpleWebsiteParser.new(cfg, quiet_logger)
    assert_raises(ParseError) { p.parse_html(CATALOG_FIXTURE) }
  end

  def test_raises_parse_error_when_item_selector_missing
    cfg = CATALOG_CONFIG.dup
    cfg[:parser] = CATALOG_CONFIG[:parser].dup
    cfg[:parser][:item_selector] = "   "
    p = SimpleWebsiteParser.new(cfg, quiet_logger)
    assert_raises(ParseError) { p.parse_html(CATALOG_FIXTURE) }
  end

  def test_respects_max_items
    cfg = CATALOG_CONFIG.dup
    cfg[:source] = CATALOG_CONFIG[:source].dup
    cfg[:source][:max_items] = 2
    p = SimpleWebsiteParser.new(cfg, quiet_logger)
    col = p.parse_html(CATALOG_FIXTURE, "https://books.toscrape.com/")
    assert_equal 2, col.size
  end

  def test_base_url_not_required
    col = parser.parse_html(CATALOG_FIXTURE)
    assert_equal 3, col.size
    assert_equal "catalogue/a-light-in-the-attic_1000/index.html", col[0][:url]
  end
end
