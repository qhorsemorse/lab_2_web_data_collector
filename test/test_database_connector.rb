# frozen_string_literal: true

require_relative "test_helper"

class TestDatabaseConnector < WebDataCollector::TestCase
  include WebDataCollector

  def make_connector(dir, table: "items", unique_field: :url)
    DatabaseConnector.new(
      { adapter: :sqlite, path: File.join(dir, "db.sqlite3"),
        table: table, unique_field: unique_field },
      quiet_logger
    )
  end

  def sample_items
    ItemCollection.new([
      Item.new(name: "One", price: 1.0, url: "https://e.com/1"),
      Item.new(name: "Two", price: 2.5, url: "https://e.com/2"),
      Item.new(name: "Three with 'quote' & \"stuff\"", price: 9.99,
               url: "https://e.com/3")
    ])
  end

  def test_creates_db_and_saves_items
    Dir.mktmpdir do |dir|
      conn = make_connector(dir)
      inserted = conn.save(sample_items)
      assert_equal 3, inserted
      assert File.file?(File.join(dir, "db.sqlite3"))
      assert_equal 3, conn.count
    end
  end

  def test_rerun_does_not_duplicate_records
    Dir.mktmpdir do |dir|
      conn = make_connector(dir)
      conn.save(sample_items)
      new_items = conn.save(sample_items) # same urls again
      assert_equal 0, new_items
      assert_equal 3, conn.count
    end
  end

  def test_batch_internal_duplicates_saved_once
    Dir.mktmpdir do |dir|
      conn = make_connector(dir)
      batch = ItemCollection.new([
        Item.new(name: "A", url: "u"),
        Item.new(name: "A2", url: "u"),   # duplicate url inside the batch
        Item.new(name: "B", url: "w")
      ])
      assert_equal 2, conn.save(batch)
      assert_equal 2, conn.count
    end
  end

  def test_reads_items_back_with_attributes
    Dir.mktmpdir do |dir|
      conn = make_connector(dir)
      conn.save(sample_items)
      stored = conn.all
      assert_kind_of ItemCollection, stored
      assert_equal 3, stored.size
      assert_equal "One", stored[0][:name]
      stored.each { |i| assert i[:collected_at] }
      assert_includes stored.map { |i| i[:name] },
                      "Three with 'quote' & \"stuff\""
    end
  end

  def test_items_without_unique_key_are_still_stored
    Dir.mktmpdir do |dir|
      conn = make_connector(dir)
      batch = ItemCollection.new([
        Item.new(name: "no url"),
        Item.new(name: "also no url")
      ])
      assert_equal 2, conn.save(batch)
      assert_equal 2, conn.count
    end
  end

  def test_count_on_missing_table_is_zero
    Dir.mktmpdir do |dir|
      conn = make_connector(dir)
      assert_equal 0, conn.count
      assert_equal 0, conn.all.size
      refute conn.exists?("x")
    end
  end

  def test_exists_by_unique_field
    Dir.mktmpdir do |dir|
      conn = make_connector(dir)
      conn.save(sample_items)
      assert conn.exists?("https://e.com/2")
      refute conn.exists?("https://e.com/nope")
    end
  end

  def test_adds_new_columns_when_schema_grows
    Dir.mktmpdir do |dir|
      conn = make_connector(dir)
      conn.save(ItemCollection.new([Item.new(name: "A", url: "u1")]))
      conn.save(ItemCollection.new([Item.new(name: "B", url: "u2", review: "great")]))
      stored = conn.all
      assert_equal 2, stored.size
      assert_equal "great", stored[1][:review]
    end
  end

  def test_unsafe_table_name_rejected
    Dir.mktmpdir do |dir|
      conn = DatabaseConnector.new({ path: File.join(dir, "d.sqlite3"),
                                     table: "items; DROP TABLE x; --" },
                                   quiet_logger)
      assert_raises(DatabaseError) do
        conn.save(ItemCollection.new([Item.new(name: "x", url: "u")]))
      end
    end
  end
end
