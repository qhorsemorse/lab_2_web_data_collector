# frozen_string_literal: true

require "mechanize"
require "nokogiri"
require "uri"
require_relative "errors"
require_relative "item"
require_relative "item_collection"

module WebDataCollector
  # SimpleWebsiteParser fetches a page and turns the matching HTML
  # fragments into Item objects.
  #
  # Configuration (from YAML or from a DSL pipeline):
  #   source: { url:, timeout:, user_agent:, max_items: }
  #   parser: { item_selector:, fields: { name: { selector:, attribute:,
  #            type:, required: } } }
  #
  # Error policy: network/HTTP problems raise SourceError; a page without
  # matching elements raises ParseError (controlled failure, never a
  # crash). Items missing *required* fields are skipped with a warning.
  class SimpleWebsiteParser
    attr_reader :config, :logger

    # @param config [Hash] must contain :source and :parser sections
    # @param logger [Logger, nil]
    def initialize(config, logger = nil)
      @config = config.to_h
      @logger = logger || Logger.new($stdout)
    end

    # Fetches the configured page and parses it.
    # @return [ItemCollection]
    # @raise [SourceError] on network / HTTP failures
    # @raise [ParseError]  when the page structure does not match selectors
    def parse
      @logger.info "Fetching #{config.fetch(:source)[:url]}"
      page = fetch
      parse_html(page.content, page.uri.to_s)
    end

    # Downloads the page with Mechanize.
    # @return [Mechanize::Page]
    # @raise [SourceError]
    def fetch
      agent = Mechanize.new
      timeout = (config.dig(:source, :timeout) || 15).to_i
      agent.open_timeout = timeout
      agent.read_timeout = timeout
      agent.follow_redirect = true
      agent.user_agent = config.dig(:source, :user_agent) if config.dig(:source, :user_agent)

      begin
        agent.get(config.fetch(:source)[:url])
      rescue StandardError => e
        # any transport-level failure (DNS, TLS, refused, HTTP error,
        # timeout, ...) is reported as a controlled SourceError
        raise SourceError, "cannot fetch source page (#{e.class}): #{e.message}"
      end
    end

    # Parses raw HTML (public so tests can run without network).
    # @param html     [String] HTML document
    # @param base_url [String] absolute URL the document was fetched from
    # @return [ItemCollection]
    # @raise [ParseError, ConfigError]
    def parse_html(html, base_url = nil)
      doc = Nokogiri::HTML(html)
      parser_cfg = config.fetch(:parser) || {}
      item_selector = parser_cfg[:item_selector]
      fields = parser_cfg[:fields] || {}

      raise ParseError, "parser.item_selector is not specified" if item_selector.to_s.strip.empty?
      raise ParseError, "parser.fields is empty — nothing to extract" if fields.empty?

      nodes = doc.css(item_selector)
      if nodes.empty?
        raise ParseError,
              "no elements match the item selector #{item_selector.inspect} — " \
              "the page structure may have changed"
      end

      limit = (config.dig(:source, :max_items) || 0).to_i
      nodes = nodes.first(limit) if limit.positive?

      items = ItemCollection.new
      skipped = 0

      nodes.each_with_index do |node, idx|
        values = {}
        missing = []

        fields.each do |name, spec|
          spec = spec.is_a?(Hash) ? spec.to_h : {}
          spec = spec.transform_keys { |k| k.to_sym } if spec.is_a?(Hash)
          selector = spec[:selector].to_s.strip
          next if selector.empty?         # optional field without selector -> skip

          el = node.css(selector).first
          if el.nil?
            missing << name if spec.fetch(:required, true)
            next
          end

          value = spec[:attribute] ? el[spec[:attribute].to_s] : el.text
          value = value.to_s.strip if value.is_a?(String)

          # Resolve relative URLs (e.g. href="catalogue/...") to absolute.
          if spec[:attribute].to_s == "href" && base_url
            value = URI.join(base_url, value).to_s
          end

          value = normalize(value, spec[:type])
          values[name.to_sym] = value
        end

        if missing.any?
          skipped += 1
          @logger.warn "Record ##{idx + 1} skipped: missing required field(s): #{missing.join(', ')}"
          next
        end

        items.add(Item.new(values))
      end

      @logger.info "Parsed #{items.size} of #{nodes.size} records" \
                   " (selector #{item_selector.inspect})" \
                   + (skipped.zero? ? "" : ", skipped #{skipped} broken records")
      items
    end

    private

    # Applies the declared type: :float strips currency symbols/spaces
    # ("£51.77" -> 51.77), :integer -> Integer, otherwise String.
    # (YAML config delivers types as strings, hence to_sym.)
    def normalize(value, type)
      case type.to_s.to_sym
      when :float
        return nil if value.nil?
        value.to_s.gsub(/[^0-9.\-]/, "").to_f
      when :integer
        return nil if value.nil?
        value.to_s.gsub(/[^0-9\-]/, "").to_i
      else
        value
      end
    end
  end
end
