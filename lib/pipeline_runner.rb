# frozen_string_literal: true

require "time"
require_relative "errors"
require_relative "pipeline"
require_relative "pipeline_dsl"
require_relative "simple_website_parser"
require_relative "database_connector"
require_relative "exporters/exporter_factory"
require_relative "engine" # for the RunResult value object

module WebDataCollector
  # PipelineRunner validates a Pipeline and executes it, reusing the
  # part I components (SimpleWebsiteParser, DatabaseConnector,
  # exporters) — the DSL does NOT duplicate their functionality.
  #
  # Execution order (lab manual §4.4):
  #   1. load DSL file          -> PipelineDSL.build_from_file
  #   2. build configuration    -> Pipeline object
  #   3. validate               -> Pipeline#validate!
  #   4. parse the source       -> SimpleWebsiteParser
  #   5. apply filters          -> ItemCollection#filter per declared filter
  #   6. save                   -> DatabaseConnector (SQLite)
  #   7. export                 -> ExporterFactory exporter
  #   8. log the result
  #
  # Errors of an individual stage are caught and reported in the
  # returned RunResult (and in the log) — the runner never crashes.
  class PipelineRunner
    attr_reader :config, :logger

    # @param config [Configurator, Hash] validated application configuration
    # @param logger [Logger]
    def initialize(config, logger, parser: nil, connector: nil, exporter: nil)
      @config = config.is_a?(Configurator) ? config.to_h : config.to_h
      @logger = logger
      @injected = { parser: parser, connector: connector, exporter: exporter }
      @stage_error = nil
    end

    # Runs a DSL file end-to-end.
    # @param file [String, Pathname] path to the .rb DSL file
    # @return [RunResult]
    def run_file(file)
      logger.info "=== DSL file: #{file} ==="
      begin
        pipeline = PipelineDSL.build_from_file(file.to_s)
      rescue PipelineError, PipelineValidationError => e
        return fail_stage("load/validate #{file}", e)
      end
      run_pipeline(pipeline)
    end

    # Runs an already-built Pipeline object.
    # @param pipeline [Pipeline]
    # @return [RunResult]
    def run_pipeline(pipeline)
      started = Time.now
      logger.info "=== DSL pipeline started: #{pipeline.name} ==="

      # --- 3. validation -------------------------------------------------
      begin
        pipeline.validate!
      rescue PipelineValidationError => e
        return fail_stage("validation", e)
      end

      logger.info "Source: #{pipeline.source_url}"
      logger.info "Fields: #{pipeline.field_names.join(', ')}" \
                  " (#{pipeline.fields.size} declared)"

      # --- 4. parse --------------------------------------------------------
      collection = stage("parsing the source") do
        parser = @injected[:parser] ||
                 SimpleWebsiteParser.new(parser_config(pipeline), logger)
        parser.parse
      end or return abort_result(started)

      total = collection.size
      logger.info "Collected #{total} item(s)"
      return abort_if_empty(total, started) if total.zero?

      # --- 5. filters ------------------------------------------------------
      applied = pipeline.filters
      applied.each do |field_name, condition|
        before = collection.size
        collection = collection.filter(field_name, &condition)
        logger.info "Filter #{field_name}: #{before} -> #{collection.size} items"
      end

      # --- 6. save ----------------------------------------------------------
      saved = stage("saving to database") do
        connector = @injected[:connector] ||
                    DatabaseConnector.new(connector_config(pipeline), logger)
        connector.save(collection)
      end or return abort_result(started)

      # --- 7. export ---------------------------------------------------------
      exported = stage("exporting results") do
        exporter = @injected[:exporter] ||
                   ExporterFactory.for(pipeline.export_spec[:format], logger)
        path = relative_to_root(pipeline.export_spec[:path])
        exporter.export(collection, path)
      end or return abort_result(started)

      duration = Time.now - started
      logger.info "DSL pipeline '#{pipeline.name}' finished: " \
                  "fetched=#{total} saved=#{saved} exported=#{exported} " \
                  "duration=#{format('%.2fs', duration)}"
      RunResult.new(success: true, fetched: total, saved: saved,
                    exported: exported, duration: duration)
    end

    private

    # Wraps one execution stage: on failure the error is logged, stored
    # in @stage_error and nil is returned (the caller aborts with it).
    def stage(name)
      yield
    rescue PipelineError, SourceError, ParseError, DatabaseError, ExportError => e
      @stage_error = "stage '#{name}' failed: #{e.message}"
      logger.error(@stage_error)
      nil
    end

    def fail_stage(stage_name, error)
      logger.error("#{stage_name}: #{error.message}")
      RunResult.new(success: false, error: "#{stage_name}: #{error.message}")
    end

    def abort_result(started)
      RunResult.new(success: false, duration: Time.now - started,
                    error: "pipeline aborted — #{@stage_error}")
    end

    def abort_if_empty(total, started)
      logger.warn "Pipeline collected 0 items — nothing to save or export"
      RunResult.new(success: false, fetched: 0, duration: Time.now - started,
                    error: "0 items collected")
    end

    # The parser gets: the pipeline's source URL + the app's politeness
    # settings (timeout, user agent, item container selector) and the
    # pipeline's own field definitions.
    def parser_config(pipeline)
      {
        source: {
          url: pipeline.source_url,
          timeout: @config.dig(:source, :timeout) || 15,
          user_agent: @config.dig(:source, :user_agent),
          max_items: @config.dig(:source, :max_items)
        },
        parser: {
          item_selector: @config.dig(:parser, :item_selector),
          fields: pipeline.fields.map do |f|
            { f.name => { selector: f.selector, attribute: f.attribute,
                          required: f.required, type: f.type } }
          end.reduce(&:merge)
        }
      }
    end

    # SQLite storage for the pipeline: same DB file as the application,
    # table from save_to.
    def connector_config(pipeline)
      @config[:database].merge(
        table: pipeline.storage[:table],
        unique_field: @config.dig(:database, :unique_field) || :url
      )
    end

    def relative_to_root(path)
      p = Pathname.new(path.to_s)
      (p.absolute? ? p : Pathname.new(Dir.pwd).join(p)).to_s
    end
  end
end

