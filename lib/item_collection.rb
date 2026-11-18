# frozen_string_literal: true

module WebDataCollector
  # ItemCollection is an ordered, validated set of Item objects.
  #
  # It implements the operations required by the lab:
  #   * adding items (with type validation);
  #   * counting / emptiness checks;
  #   * iteration (via Enumerable: map, select, find, reduce, ...);
  #   * searching by an arbitrary condition;
  #   * filtering and sorting (returning new ItemCollection objects);
  #   * conversion to an export-ready array of hashes;
  #   * duplicate handling (by attribute, e.g. :url).
  class ItemCollection
    include Enumerable

    # @param items [nil, Array, ItemCollection] optional initial items
    def initialize(items = nil)
      @items = []
      (items || []).each { |item| add(item) }
    end

    # --- Iteration (required by Enumerable) ----------------------------

    def each(&block)
      @items.each(&block)
    end

    # --- Mutation -----------------------------------------------------

    # Adds an item, raising ArgumentError for objects that are no Items.
    # @return [self] for chaining
    def add(item)
      unless item.is_a?(Item)
        raise ArgumentError,
              "expected a WebDataCollector::Item, got #{item.class}: #{item.inspect[0..80]}"
      end
      @items << item
      self
    end
    alias << add
    alias push add

    def clear
      @items.clear
      self
    end

    # --- Size ---------------------------------------------------------

    def size
      @items.size
    end
    alias length size
    alias count size

    def empty?
      @items.size.zero?
    end

    # --- Access -------------------------------------------------------

    def [](index)
      @items[index]
    end

    def first(n = nil)
      n.nil? ? @items.first : @items.first(n)
    end

    def last
      @items.last
    end

    def to_a
      @items.dup
    end

    def include?(item)
      @items.include?(item)
    end

    # --- Search & iteration (Enumerable gives map/select/find/reduce/...)

    # Finds the first item matching the given condition.
    # @param key [Symbol, nil] optional attribute to test
    def find(key = nil, &block)
      if key && block.nil?
        @items.find { |i| i[key] }
      elsif key
        @items.find { |i| block.call(i[key]) }
      else
        @items.find(&block)
      end
    end

    # --- Filtering ----------------------------------------------------

    # Keeps items matching the condition (optionally applied to one field).
    def filter(key = nil, &block)
      raise ArgumentError, "filter requires a block" unless block
      new = ItemCollection.new
      if key
        @items.each { |i| new.add(i) if block.call(i[key]) }
      else
        @items.each { |i| new.add(i) if block.call(i) }
      end
      new
    end
    alias select_items filter

    def reject(key = nil, &block)
      raise ArgumentError, "reject requires a block" unless block
      new = ItemCollection.new
      if key
        @items.each { |i| new.add(i) unless block.call(i[key]) }
      else
        @items.each { |i| new.add(i) unless block.call(i) }
      end
      new
    end

    # --- Sorting ------------------------------------------------------

    # Returns a sorted *copy*; +attr+ sorts by the item field, otherwise
    # the block receives the whole item.
    def sort!(attr = nil, &block)
      if attr && block.nil?
        @items.sort_by! { |i| i[attr] }
      else
        @items.sort_by!(&block)
      end
      self
    end

    def sort_by(attr = nil, &block)
      if attr && block.nil?
        ItemCollection.new(@items.sort_by { |i| i[attr] })
      else
        ItemCollection.new(@items.sort_by { |i| block.call(i) })
      end
    end

    def min(by = nil, &block)
      by ? @items.min_by { |i| i[by] } : @items.min(&block)
    end

    def max(by = nil, &block)
      by ? @items.max_by { |i| i[by] } : @items.max(&block)
    end

    # --- Duplicates ---------------------------------------------------

    # Removes duplicates by the given attribute (default :url).
    # Returns a new collection, first occurrence wins.
    def uniq_by(attr = :url)
      seen = {}
      new = ItemCollection.new
      @items.each do |item|
        key = item[attr]
        next if key && seen[key]
        seen[key] = true
        new.add(item)
      end
      new
    end

    def duplicate_keys(attr = :url)
      counts = Hash.new(0)
      @items.each { |i| k = i[attr]; counts[k] += 1 unless k.nil? }
      counts.select { |_, c| c > 1 }.keys
    end

    # --- Validation ---------------------------------------------------

    # Every item must contain the given keys with non-blank values.
    # Returns the collection of violating items (empty when OK).
    def items_missing(*keys)
      keys = keys.flatten.map(&:to_sym)
      @items.select { |i| keys.any? { |k| !i.value?(k) } }
    end

    # Checks that the collection (and each item) is usable;
    # raises ArgumentError when invariants are broken.
    def validate!
      @items.each do |item|
        unless item.is_a?(Item)
          raise ArgumentError, "collection contains non-Item object: #{item.class}"
        end
      end
      self
    end

    # --- Export-ready conversion --------------------------------------

    # Array of plain hashes — the shape consumed by the exporters.
    def to_export
      @items.map(&:to_h)
    end
  end
end
