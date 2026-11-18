# frozen_string_literal: true

require "logger"
require "fileutils"

module WebDataCollector
  # Small factory around Ruby's standard Logger that writes to the
  # console and to a file inside the logs/ directory.
  module LoggerFactory
    LEVELS = { "debug" => Logger::DEBUG, "info" => Logger::INFO,
               "warn" => Logger::WARN, "error" => Logger::ERROR,
               "fatal" => Logger::FATAL }.freeze

    # A log "device" that writes to several targets (e.g. STDOUT plus a
    # file). Needed because the logger gem's Logger#new accepts a single
    # device, not an array like the old stdlib did.
    class MultiLogDevice
      attr_reader :targets

      def initialize(*targets)
        @targets = targets.map do |t|
          t.is_a?(String) ? File.open(t, "a") : t
        end
      end

      def <<(message)
        @targets.each { |t| t << message }
        self
      end
      alias write <<

      def close
        @targets.each do |t|
          t.close unless t.equal?(STDOUT)
        rescue StandardError
          nil
        end
        @targets.clear
      end
    end

    # @param level  [String, Symbol] log level
    # @param file   [String, nil]    log file path (nil -> console only)
    # @return [Logger]
    def self.build(level: :info, file: nil)
      if file
        dir = File.dirname(file)
        FileUtils.mkdir_p(dir) unless File.directory?(dir)
        device = MultiLogDevice.new(STDOUT, file)
      else
        device = STDOUT
      end
      logger = Logger.new(device)
      logger.level = LEVELS.fetch(level.to_s, Logger::INFO)
      logger.formatter = proc do |severity, time, _progname, msg|
        "#{time.strftime('%Y-%m-%d %H:%M:%S')} #{severity.ljust(5)} #{msg}\n"
      end
      logger
    end
  end
end
