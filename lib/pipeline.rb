# frozen_string_literal: true

require_relative "errors"

module WebDataCollector
  # Pipeline is a plain configuration object describing a data
  # processing pipeline: source URL, extracted fields, filters,
  # storage and export. It is BUILT by the DSL (PipelineDSL) and
  # EXECUTED by the PipelineRunner using part I components.
  #
  # The separation "build the description" -> "validate" ->
  # "execute" is what makes the DSL safe: nothing is executed while
  # the DSL file is being loaded.
  class Pipeline
    # Description of one extracted field.
    FieldSpec = Struct.new(:name, :selector, :attribute, :required, :type) do
      def hash
        { name: name, selector: selector, attribute: attribute,
          required: required, type: type }
      end
    end

    attr_accessor :name, :source_url, :fields, :filters, :storage, :export_spec
    attr_reader :errors

    def initialize(name)
      @name = name.to_s
      @source_url = nil
      @fields = []
      @filters = {}   # Symbol field name => Proc(value) -> true/false
      @storage = nil  # { adapter: :sqlite, table: "..." }
      @export_spec = nil # { format: :json, path: "output/x.json" }
      @errors = []
    end

    # --- Building ------------------------------------------------------

    def add_field(name, selector, attribute: nil, required: true, type: :string)
      raise PipelineError, "field name must be a symbol, got #{name.inspect}" \
        unless name.is_a?(Symbol)
      raise PipelineError, "field #{name}: selector must be a non-empty string" \
        unless selector.is_a?(String) && !selector.strip.empty?

      @fields << FieldSpec.new(name, selector.strip, attribute, required, type)
      self
    end

    def add_filter(field_name, &block)
      raise PipelineError, "filter requires a block (the condition)" unless block
      @filters[field_name.to_sym] = block
      self
    end

    def field_name?(name)
      @fields.any? { |f| f.name == name.to_sym }
    end

    def field_names
      @fields.map(&:name)
    end

    # --- Validation (runs before execution, §4.5) -----------------------

    # Collects all problems at once. Empty array => the pipeline is valid.
    def validate!
      @errors = []
      e = @errors

      e << "pipeline has no name" if @name.strip.empty?

      if @source_url.nil?
        e << "source is not defined (call source \"https://...\")"
      elsif !@source_url.to_s.match?(%r{\Ahttps?://}i)
        e << "source URL is invalid: #{@source_url.inspect} (expected http:// or https://)"
      end

      e << "no fields defined (add at least one field inside the extract block)" \
        if @fields.empty?

      @fields.each do |f|
        e << "field #{f.name}: selector is empty" if f.selector.to_s.strip.empty?
      end

      if @storage.nil?
        e << "save_to is not defined"
      else
        e << "unsupported storage adapter: #{@storage[:adapter].inspect} (only :sqlite is supported)" \
          unless @storage[:adapter] == :sqlite
        table = @storage[:table]
        e << "save_to: table name is required" if table.to_s.empty?
        e << "save_to: invalid table name #{table.inspect}" \
          if table.to_s !~ /\A[A-Za-z_][A-Za-z0-9_]*\z/
      end

      if @export_spec
        fmt = @export_spec[:format]
        unless %i[json csv yaml].include?(fmt)
          e << "unsupported export format: #{fmt.inspect} (supported: json, csv, yaml)"
        end
        path = @export_spec[:path].to_s
        if path.strip.empty?
          e << "export: path is required"
        else
          parent = File.dirname(path)
          unless parent.empty? || File.directory?(parent)
            e << "export: invalid path #{path.inspect} (directory #{parent.inspect} is missing or not a directory)"
          end
        end
      else
        e << "export is not defined"
      end

      @filters.each_key do |field_name|
        e << "filter references unknown field #{field_name.inspect} " \
             "(declare it inside the extract block)" unless field_name?(field_name)
      end

      raise PipelineValidationError,
            "pipeline '#{name}' is invalid:\n  - #{e.join("\n  - ")}" if e.any?

      self
    end

    # --- Introspection ---------------------------------------------------

    def to_h
      {
        name: name,
        source: source_url,
        fields: fields.map(&:hash),
        filters: filters.keys,
        storage: storage,
        export: export_spec
      }
    end

    def to_s
      "#<WebDataCollector::Pipeline #{name.inspect} url=#{source_url.inspect} " \
      "fields=#{field_names.inspect} filters=#{filters.keys.inspect} " \
      "storage=#{storage.inspect} export=#{export_spec.inspect}>"
    end
    alias inspect to_s
  end
end
