# frozen_string_literal: true

#!/usr/bin/env ruby
# Entry point for the web data collector.
#
# Usage:
#   ruby main.rb                          # standard run (config/settings.yml)
#   ruby main.rb --config my.yml          # another configuration file
#   ruby main.rb --dsl dsl/books.rb       # run a DSL pipeline
#   ruby main.rb --dsl dsl/books.rb --config my.yml
#
# Exit code: 0 on success, 1 on failure.

require_relative "lib/errors"
require_relative "lib/configurator"
require_relative "lib/logger_factory"
require_relative "lib/engine"
require_relative "lib/pipeline_dsl"
require_relative "lib/pipeline_runner"

module WebDataCollector
  # CLI argument parsing (kept dependency-free on purpose).
  class CLI
    attr_reader :config_file, :dsl_file, :help

    def initialize(argv)
      @config_file = "config/settings.yml"
      @dsl_file = nil
      @help = false
      argv = argv.dup
      while (arg = argv.shift)
        case arg
        when "--config", "-c"
          @config_file = argv.shift or fail "--config requires a value"
        when "--dsl", "-d"
          @dsl_file = argv.shift or fail "--dsl requires a value"
        when "--help", "-h"
          @help = true
        else
          fail "unknown argument: #{arg} (use --help)"
        end
      end
    end

    def self.banner
      <<~MSG
        Web data collector (Ruby + SQLite + DSL)

        Usage:
          ruby main.rb [--config FILE] [--dsl PIPELINE_FILE]

        Options:
          -c, --config FILE   configuration file (default: config/settings.yml)
          -d, --dsl FILE      run the given DSL pipeline instead of the
                              standard flow
          -h, --help          show this help
      MSG
    end
  end
end

cli = WebDataCollector::CLI.new(ARGV)
if cli.help
  puts WebDataCollector::CLI.banner
  exit 0
end

begin
  configurator = WebDataCollector::Configurator.new(cli.config_file, root: __dir__)
  config = configurator.load!
  logger = WebDataCollector::LoggerFactory.build(
    level: config[:application][:log_level],
    file: configurator.log_dir.join("app.log").to_s
  )

  if cli.dsl_file
    pipeline = WebDataCollector::PipelineDSL.build_from_file(cli.dsl_file)
    runner = WebDataCollector::PipelineRunner.new(config, logger)
    result = runner.run_pipeline(pipeline)
  else
    engine = WebDataCollector::Engine.new(configurator, logger)
    result = engine.run
  end
rescue WebDataCollector::Error => e
  warn "Error: #{e.message}"
  exit 1
rescue StandardError => e
  warn "Unexpected error: #{e.class}: #{e.message}"
  warn e.backtrace.first(5).join("\n")
  exit 1
end

puts
puts "Fetched items : #{result.fetched}"
puts "Saved (new)   : #{result.saved}"
puts "Exported to   : #{result.exported || '-'}"
if result.success
  puts "Result        : OK"
  exit 0
else
  puts "Result        : FAILED — #{result.error}"
  exit 1
end
