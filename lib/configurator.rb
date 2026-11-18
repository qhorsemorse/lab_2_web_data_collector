# frozen_string_literal: true

require "yaml"
require "pathname"
require_relative "errors"

module WebDataCollector
  # Configurator centralizes loading, validation and access to
  # application configuration (YAML file).
  #
  # This is the "Configurator" component: the rest of the application
  # never reads the YAML file directly — it asks the Configurator.
  class Configurator
    LOG_LEVELS = %i[debug info warn error fatal].freeze
    EXPORT_FORMATS = %i[json csv yaml].freeze
    SUPPORTED_ADAPTERS = %i[sqlite].freeze

    REQUIRED = [
      [:application, :name],
      [:source, :url],
      [:database, :adapter],
      [:database, :path],
      [:database, :table],
      [:output, :directory],
      [:output, :format],
      [:parser, :item_selector],
      [:parser, :fields]
    ].freeze

    attr_reader :file

    # @param file [String, Pathname] path to the YAML configuration file
    # @param root [String, Pathname] project root used to resolve relative paths
    def initialize(file = "config/settings.yml", root: Dir.pwd)
      @file = Pathname.new(file.to_s).expand_path(root)
      @root = Pathname.new(root.to_s).expand_path
      @config = nil
    end

    # Loads and validates the configuration.
    # @raise [ConfigError] when the file is missing or parameters are invalid
    # @return [Hash] the validated configuration (symbol keys)
    def load!
      unless @file.file?
        raise ConfigError, "configuration file not found: #{@file}"
      end

      begin
        raw = YAML.safe_load(@file.read, permitted_classes: [Symbol])
      rescue Psych::SyntaxError => e
        raise ConfigError, "invalid YAML in #{@file}: #{e.message}"
      end

      @config = deep_symbolize(raw)
      validate!(@config)
      @config
    end

    # Builds a Configurator from an already-loaded hash (used by tests
    # and by the DSL runner when configuration is injected programmatically).
    def self.from_hash(hash, root:)
      cfg = allocate
      cfg.instance_variable_set(:@file, Pathname.new("(memory)")
                          .expand_path(root))
      cfg.instance_variable_set(:@root, Pathname.new(root.to_s).expand_path)
      cfg.instance_variable_set(:@config, deep_symbolize(hash))
      cfg
    end

    # The loaded configuration (call load! first).
    # @raise [ConfigError] when configuration was not loaded
    def [](key)
      ensure_loaded!
      @config[key.to_sym]
    end

    def to_h
      ensure_loaded!
      deep_dup(@config)
    end

    # --- Resolved, absolute paths -------------------------------------

    def db_path
      abs_path(@config[:database][:path])
    end

    def output_dir
      abs_path(@config[:output][:directory])
    end

    def log_dir
      abs_path(@config.dig(:application, :log_directory) || "logs")
    end

    def output_file_name
      @config[:output][:file_name] || "#{@config[:database][:table]}.#{@config[:output][:format]}"
    end

    def export_path
      File.join(output_dir.to_s, output_file_name)
    end

    # --- Validation ---------------------------------------------------

    private

    def ensure_loaded!
      raise ConfigError, "configuration was not loaded; call load! first" if @config.nil?
    end

    def abs_path(rel)
      p = Pathname.new(rel.to_s)
      p.root? || p.absolute? ? p : @root.join(p)
    end

    # Converts keys of a plain hash to symbols, recursively.
    def self.deep_symbolize(obj)
      case obj
      when Hash
        obj.each_with_object({}) { |(k, v), h| h[k.to_sym] = deep_symbolize(v) }
      when Array
        obj.map { |v| deep_symbolize(v) }
      else
        obj
      end
    end

    def deep_symbolize(obj)
      self.class.deep_symbolize(obj)
    end

    def deep_dup(hash)
      Marshal.load(Marshal.dump(hash))
    end

    def validate!(cfg)
      problems = []

      REQUIRED.each do |path|
        value = deep_dig(cfg, path)
        if value.nil? || (value.respond_to?(:empty?) && value.empty?)
          problems << "missing required parameter: #{path.join('.')}"
        end
      end

      if value = cfg.dig(:application, :log_level)
        unless LOG_LEVELS.include?(value.to_sym)
          problems << "application.log_level must be one of #{LOG_LEVELS.join(', ')} (got #{value.inspect})"
        end
      end

      if url = cfg.dig(:source, :url)
        unless url.to_s.match?(%r{\Ahttps?://}i)
          problems << "source.url must start with http:// or https:// (got #{url.inspect})"
        end
      end

      if (to = cfg.dig(:source, :timeout)) && !to.to_f.positive?
        problems << "source.timeout must be a positive number"
      end

      if adapter = cfg.dig(:database, :adapter)
        unless SUPPORTED_ADAPTERS.include?(adapter.to_sym)
          problems << "database.adapter must be one of #{SUPPORTED_ADAPTERS.join(', ')}"
        end
      end

      if fmt = cfg.dig(:output, :format)
        unless EXPORT_FORMATS.include?(fmt.to_sym)
          problems << "output.format must be one of #{EXPORT_FORMATS.join(', ')}"
        end
      end

      fields = cfg.dig(:parser, :fields)
      if fields.is_a?(Hash) && !fields.empty?
        fields.each do |name, spec|
          spec = spec.is_a?(Hash) ? spec : {}
          sel = spec[:selector]
          if sel.nil? || sel.to_s.strip.empty?
            problems << "parser.fields.#{name}: selector is required"
          end
        end
      end

      raise ConfigError, "invalid configuration:\n  - #{problems.join("\n  - ")}" if problems.any?

      cfg
    end

    def deep_dig(hash, path)
      path.reduce(hash) do |obj, key|
        obj.is_a?(Hash) ? obj[key] : nil
      end
    end
  end
end
