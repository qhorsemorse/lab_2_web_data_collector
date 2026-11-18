# frozen_string_literal: true

require_relative "errors"
require_relative "pipeline"

module WebDataCollector
  # PipelineDSL — the small domain-specific language for describing
  # a web-data pipeline declaratively.
  #
  # Example (see dsl/books_pipeline.rb):
  #   pipeline "Books catalog" do
  #     source "https://books.toscrape.com/"
  #     extract do
  #       field :name, selector: "h3 a", attribute: "title"
  #       field :price, selector: "p.price_color", type: :float
  #     end
  #     filter :price { |v| v.to_f > 0 }
  #     save_to :sqlite, table: "books"
  #     export :json, path: "output/books.json"
  #   end
  #
  # The DSL is implemented exclusively with explicit Ruby methods,
  # blocks and configuration objects — there is no eval of arbitrary
  # strings (see the security note in the lab manual, §4.5).
  module PipelineDSL
    class Builder
      # Registers a new pipeline. The block is evaluated in the
      # builder context, so the keywords source/extract/field/filter/
      # save_to/export resolve as methods of this object.
      def pipeline(name, &block)
        raise PipelineError,
              "only one pipeline can be defined per file" if @pipeline
        @pipeline = Pipeline.new(name)
        yield if block
        @pipeline
      end

      # source "https://example.com/products"
      def source(url)
        p = require_pipeline!
        p.source_url = url.to_s
      end

      # extract do
      #   field :name, selector: ".product-title"
      # end
      def extract(&block)
        require_pipeline!
        raise PipelineError,
              "the extract block must contain field definitions" unless block
        inside_extract(&block)
      end

      # field :name, selector: ".t", attribute: "title", required: true, type: :string
      def field(name, selector: nil, attribute: nil, required: true, type: :string)
        require_pipeline!
        raise PipelineError,
              "field #{name.inspect} must be declared inside the extract block" \
              unless @inside_extract
        @pipeline.add_field(name, selector,
                            attribute: attribute, required: required, type: type)
      end

      # filter :price do |value|
      #   value.to_s.to_f > 0
      # end
      #
      # The block receives the VALUE of the given field for the current
      # item; an item passes the filter only when the block returns true.
      # Multiple filters are ANDed in the order they are declared.
      def filter(field_name, &block)
        require_pipeline!
        @pipeline.add_filter(field_name, &block)
      end

      # save_to :sqlite, table: "products"
      def save_to(adapter, table: nil)
        require_pipeline!
        raise PipelineError,
              "unsupported storage adapter #{adapter.inspect}; only :sqlite is supported" \
              unless adapter.to_sym == :sqlite
        @pipeline.storage = { adapter: :sqlite, table: table }
        @pipeline
      end

      # export :json, path: "output/products.json"
      def export(format, path: nil)
        require_pipeline!
        @pipeline.export_spec = { format: format, path: path }
        @pipeline
      end

      # The built pipeline (call this instead of relying on the return
      # value when using the API programmatically).
      def build
        raise PipelineError, "no pipeline defined in DSL" if @pipeline.nil?
        @pipeline
      end

      private

      def require_pipeline!
        if @pipeline.nil?
          raise PipelineError,
                "DSL keyword called before 'pipeline' — start with: pipeline \"Name\" do ... end"
        end
        @pipeline
      end

      def inside_extract(&block)
        was = @inside_extract
        @inside_extract = true
        instance_eval(&block)
      ensure
        @inside_extract = was
      end
    end

    class << self
      # Builds a pipeline from a DSL file. The file is executed with
      # instance_eval (an explicit file, not a runtime string) and must
      # declare exactly one pipeline.
      # @param file [String, Pathname]
      # @return [Pipeline]
      # @raise [PipelineError]
      def build_from_file(file)
        file = file.to_s
        unless File.file?(file)
          raise PipelineError, "DSL file not found: #{file}"
        end

        builder = Builder.new
        builder.instance_eval(File.read(file), file, 1)
        builder.build
      rescue PipelineError
        raise
      rescue StandardError => e
        raise PipelineError, "failed to load DSL file #{file}: #{e.class}: #{e.message}"
      end

      # Builds a pipeline from an in-memory DSL source (used by tests).
      def build_from_string(source, description = "(string)")
        builder = Builder.new
        builder.instance_eval(source, description)
        builder.build
      end
    end
  end
end
