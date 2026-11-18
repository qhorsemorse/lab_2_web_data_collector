# frozen_string_literal: true

require "time"
require_relative "errors"
require_relative "configurator"
require_relative "logger_factory"
require_relative "simple_website_parser"
require_relative "database_connector"
require_relative "exporters/exporter_factory"

module WebDataCollector
  # Result of one engine run — a small value object so the caller
  # (main.rb, DSL runner, tests) works with a stable API.
  class RunResult
    attr_reader :success, :fetched, :saved, :exported, :duration, :error

    def initialize(success:, fetched: 0, saved: 0, exported: nil,
                   duration: 0.0, error: nil)
      @success = success
      @fetched = fetched
      @saved = saved
      @exported = exported
      @duration = duration
      @error = error
    end
  end

  # Engine coordinates the whole flow (part I, §3.7):
  #   1. load configuration (Configurator does it before Engine is built);
  #   2. run the parser;
  #   3. get the ItemCollection;
  #   4. validate / process the results;
  #   5. save into SQLite (no uncontrolled duplicates);
  #   6. export results + produce a run summary.
  #
  # Components are injectable, which keeps the logic modular and
  # unit-testable without network access.
  class Engine
    attr_reader :config, :logger, :parser, :connector, :exporter

    # @param configurator [Configurator]
    # @param logger       [Logger]
    def initialize(configurator, logger,
                   parser: nil, connector: nil, exporter: nil)
      @config = configurator.to_h
      @configurator = configurator
      @logger = logger
      @parser = parser || SimpleWebsiteParser.new(@config, logger)
      @connector = connector ||
                   DatabaseConnector.new(@config[:database], logger)
      @exporter = exporter ||
                 ExporterFactory.for(@config[:output][:format], logger)
    end

    # @return [RunResult]
    def run
      started = Time.now
      logger.info "=== Run started: #{@config.dig(:application, :name)} ==="
      logger.info "Source: #{@config.dig(:source, :url)}"

      collected = parser.parse
      return abort("nothing was collected") if collected.empty?

      # --- validation / processing ------------------------------------
      unique_field = (@config[:database] || {})[:unique_field] || :url
      missing = collected.items_missing(unique_field)
      unless missing.empty?
        logger.warn "#{missing.size} item(s) lack the uniqueness attribute " \
                    "#{unique_field.inspect}; they will still be saved"
      end

      # --- save ---------------------------------------------------------
      saved = connector.save(collected)

      # --- export -------------------------------------------------------
      exported = nil
      begin
        exported = exporter.export(collected, @configurator.export_path)
      rescue ExportError => e
        logger.error("Export failed: #{e.message}")
        exported = nil
      end

      duration = Time.now - started
      logger.info "Run summary: fetched=#{collected.size} " \
                  "saved=#{saved} exported=#{exported || 'skipped'} " \
                  "duration=#{format('%.2fs', duration)}"
      RunResult.new(success: true, fetched: collected.size,
                    saved: saved, exported: exported, duration: duration)
    rescue SourceError, ParseError, DatabaseError => e
      logger.error(e.message)
      abort(e.message)
    end

    private

    def abort(message)
      logger.error("Run finished with an error: #{message}")
      RunResult.new(success: false, error: message)
    end
  end
end
