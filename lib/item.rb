# frozen_string_literal: true

require "time"

module WebDataCollector
  # Item represents a single record collected from a web resource
  # (e.g. one book in the catalog).
  #
  # An item stores an arbitrary set of named attributes as a hash
  # (symbol keys), so the model easily adapts to the chosen source.
  # A `collected_at` timestamp is added automatically.
  class Item
    TIMESTAMP_KEY = :collected_at

    attr_reader :attributes

    # @param attrs [Hash, Item] initial attribute values (or another Item to copy)
    def initialize(attrs = {})
      attrs = attrs.attributes if attrs.is_a?(Item)
      @attributes = attrs.to_h.each_with_object({}) do |(k, v), h|
        h[k.to_sym] = v
      end
      @attributes[TIMESTAMP_KEY] ||= Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
    end

    # --- Value access -------------------------------------------------

    def [](key)
      @attributes.fetch(key.to_sym, nil)
    end

    def []=(key, value)
      @attributes[key.to_sym] = value
    end

    def key?(key)
      @attributes.key?(key.to_sym)
    end

    def keys
      @attributes.keys
    end

    # True when the value is present and not a blank string.
    def value?(key)
      v = self[key]
      !v.nil? && v.to_s.strip != ""
    end

    # --- Conversion ---------------------------------------------------

    def to_h
      @attributes.dup
    end

    # Hash form ready for exporters.
    def to_export
      to_h
    end

    def to_a
      keys.map { |k| self[k] }
    end

    # --- Comparisons --------------------------------------------------

    def ==(other)
      other.is_a?(Item) && @attributes == other.attributes
    end
    alias eql? ==

    def hash
      @attributes.hash
    end

    # --- Debugging ----------------------------------------------------

    def to_s
      summary = @attributes.reject { |k, _| k == TIMESTAMP_KEY }
                          .map { |k, v| "#{k}=#{v.inspect}" }
                          .join(", ")
      "#<WebDataCollector::Item #{summary}>"
    end
    alias inspect to_s
  end
end
