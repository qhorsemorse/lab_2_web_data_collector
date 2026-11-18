# frozen_string_literal: true

require_relative "test_helper"

class TestItem < WebDataCollector::TestCase
  include WebDataCollector

  def test_stores_and_returns_attributes
    item = Item.new(name: "Alice in Wonderland", price: 10.5,
                    url: "https://example.com/books/1")
    assert_equal "Alice in Wonderland", item[:name]
    assert_equal 10.5, item[:price]
    assert_equal "https://example.com/books/1", item[:url]
  end

  def test_strips_string_keys_to_symbols
    item = Item.new("name" => "Book", "price" => 4)
    assert_equal "Book", item[:name]
    assert_equal 4, item[:price]
    assert_includes item.keys, :name
  end

  def test_adds_timestamp_automatically
    item = Item.new(name: "x")
    assert item.value?(:collected_at)
  end

  def test_value_access_and_missing_keys
    item = Item.new(name: "x")
    assert_nil item[:unknown]
    assert item.value?(:name)
    refute item.value?(:unknown)
    item[:empty] = nil
    refute item.value?(:empty)
  end

  def test_assignment_updates_value
    item = Item.new(name: "a")
    item[:price] = 5
    assert_equal 5, item[:price]
    item[:price] = 6.2
    assert_equal 6.2, item[:price]
  end

  def test_to_h_and_to_export_are_copies
    item = Item.new(name: "a", url: "u")
    h = item.to_h
    h[:name] = "changed"
    assert_equal "a", item[:name]
    assert_equal item.to_h, item.to_export
  end

  def test_equality_by_attributes
    a = Item.new(name: "x", price: 1)
    b = Item.new(name: "x", price: 1)
    c = Item.new(name: "y", price: 1)
    assert_equal a, b
    refute_equal a, c
  end

  def test_copy_constructor
    original = Item.new(name: "x", price: 2)
    copy = Item.new(original)
    assert_equal original, copy
    copy[:price] = 99
    assert_equal 2, original[:price]
  end

  def test_inspect_is_readable
    item = Item.new(name: "Tale", price: 1.5, url: "u")
    s = item.to_s
    assert_includes s, "Tale"
    assert_includes s, "WebDataCollector::Item"
  end
end
