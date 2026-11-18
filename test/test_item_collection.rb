# frozen_string_literal: true

require_relative "test_helper"

class TestItemCollection < WebDataCollector::TestCase
  include WebDataCollector

  def setup
    @items = [
      Item.new(name: "Cheap", price: 5.0, url: "https://e.com/1"),
      Item.new(name: "Mid", price: 50.0, url: "https://e.com/2"),
      Item.new(name: "Expensive", price: 500.0, url: "https://e.com/3")
    ]
  end

  def test_add_and_validate_type
    col = ItemCollection.new
    col.add(@items[0])
    assert_raises(ArgumentError) { col.add("not an item") }
    assert_raises(ArgumentError) { col.add({ name: "hash" }) }
    assert_equal 1, col.size
  end

  def test_init_accepts_array_collection_or_nil
    assert_equal 0, ItemCollection.new.size
    assert_equal 3, ItemCollection.new(@items).size
    assert_equal 3, ItemCollection.new(ItemCollection.new(@items)).size
  end

  def test_size_empty_count
    assert @items[0] && ItemCollection.new.empty?
    col = ItemCollection.new(@items)
    assert_equal 3, col.size
    assert_equal 3, col.length
    assert_equal 3, col.count
    refute col.empty?
  end

  def test_index_and_first
    col = ItemCollection.new(@items)
    assert_equal @items[1][:name], col[1][:name]
    assert_equal 1, col.first(1).size
    assert_equal @items[0][:name], col.first[:name]
  end

  def test_iteration_via_enumerable
    col = ItemCollection.new(@items)
    names = col.map { |i| i[:name] }
    assert_equal %w[Cheap Mid Expensive], names
    assert col.any? { |i| i[:price] > 10 }
    assert_equal 555.0, col.sum { |i| i[:price] }
  end

  def test_find_with_key_or_block
  col = ItemCollection.new(@items)
  assert_equal @items[0][:name], col.find(:name)[:name]
  found = col.find { |i| i[:name] == "Expensive" }
  assert_equal @items[2], found
  end

  def test_filter_by_field_and_by_block
    col = ItemCollection.new(@items)
    cheap = col.filter(:price) { |v| v < 10 }
    assert_equal 1, cheap.size
    assert_equal "Cheap", cheap[0][:name]

    odd = col.filter { |i| i[:price] != 50.0 }
    assert_equal 2, odd.size
  end

  def test_reject
    col = ItemCollection.new(@items)
    kept = col.reject(:price) { |v| v < 10 }
    assert_equal 2, kept.size
  end

  def test_sort
    col = ItemCollection.new(@items)
    asc = col.sort_by(:price)
    assert_equal [5.0, 50.0, 500.0], asc.map { |i| i[:price] }

    desc = col.sort_by { |i| -i[:price] }
    assert_equal [500.0, 50.0, 5.0], desc.map { |i| i[:price] }
    sorted = ItemCollection.new
    sorted.add(@items[2]); sorted.add(@items[0])
    sorted.sort!(:price)
    assert_equal [5.0, 500.0], sorted.map { |i| i[:price] }
  end

  def test_min_max
    col = ItemCollection.new(@items)
    assert_equal "Cheap", col.min(:price)[:name]
    assert_equal "Expensive", col.max(:price)[:name]
  end

  def test_uniq_by_removes_duplicates_first_wins
    dup = ItemCollection.new
    dup.add(Item.new(name: "a", url: "u"))
    dup.add(Item.new(name: "a2", url: "u"))
    dup.add(Item.new(name: "b", url: "w"))
    uniq = dup.uniq_by(:url)
    assert_equal 2, uniq.size
    assert_equal "a", uniq[0][:name]
    assert_equal ["u"], dup.duplicate_keys(:url).select { |k| k == "u" }
  end

  def test_items_missing_reports_blank_required_fields
    col = ItemCollection.new
    col.add(Item.new(name: "ok", url: "u1"))
    col.add(Item.new(url: "u2"))            # no name
    col.add(Item.new(name: "  ", url: "u3")) # blank name
    missing = col.items_missing(:name)
    assert_equal 2, missing.size
  end

  def test_to_export_produces_array_of_hashes
    col = ItemCollection.new(@items)
    export = col.to_export
    assert_kind_of Array, export
    assert_kind_of Hash, export.first
    assert_equal 3, export.size
    assert_equal @items[0][:name], export.first[:name]
  end

  def test_clear_and_validate
    col = ItemCollection.new(@items)
    col.clear
    assert col.empty?
    col2 = ItemCollection.new(@items)
    assert_same col2, col2.validate!
  end

  def test_duplicated_items_are_detected
    col = ItemCollection.new
    col.add(Item.new(name: "x", url: "same"))
    col.add(Item.new(name: "x", url: "same"))
    assert_equal ["same"], col.duplicate_keys(:url)
  end
end
