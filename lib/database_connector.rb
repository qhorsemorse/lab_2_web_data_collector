# frozen_string_literal: true

require "sqlite3"
require "fileutils"
require "time"
require_relative "errors"
require_relative "item"
require_relative "item_collection"

module WebDataCollector
  # DatabaseConnector stores Items in SQLite.
  #
  # * creates the database file, table and indexes automatically;
  #   adds new columns when previously unknown item attributes appear;
  # * stores items using parameterized SQL (values are never interpolated);
  # * prevents uncontrolled duplication: the configured unique field
  #   (default :url) has a UNIQUE index and inserts use INSERT OR IGNORE,
  #   so re-running the app keeps the same records exactly once;
  # * reads records back as Item objects;
  # * wraps all SQLite3 errors into DatabaseError.
  #
  # Connection lifecycle: each public operation opens the connection,
  # does its work and closes it again — the object is stateful only
  # about *where* the database is, never about an open handle.
  class DatabaseConnector
    IDENTIFIER_PATTERN = /\A[A-Za-z_][A-Za-z0-9_]*\z/

    attr_reader :db_path, :table, :unique_field, :logger

    # @param config [Hash] { :path, :table, :unique_field }
    # @param logger [Logger, nil]
    def initialize(config, logger = nil)
      cfg = config.to_h
      @db_path = cfg[:path].to_s
      @table = cfg[:table].to_s
      @unique_field = (cfg[:unique_field] || :url).to_sym
      @logger = logger || Logger.new($stdout)
      @conn = nil
    end

    # --- Lifecycle ----------------------------------------------------

    def open!
      return @conn if @conn

      dir = File.dirname(@db_path)
      FileUtils.mkdir_p(dir) unless File.directory?(dir)
      begin
        @conn = SQLite3::Database.new(@db_path)
      rescue SQLite3::Exception => e
        raise DatabaseError, "cannot open database #{@db_path}: #{e.message}"
      end
      @conn
    end

    def close!
      @conn&.close
      @conn = nil
    end

    # Runs +block+ on a freshly opened connection and closes it
    # afterwards. Must not be nested — public entry points open once.
    def with_connection
      open!
      yield @conn
    ensure
      close!
    end

    # --- Schema -------------------------------------------------------

    # Creates the table and unique index if needed and adds any new
    # columns discovered from the items' attributes.
    def ensure_schema(items)
      keys = column_keys(items)
      with_connection { |conn| schema_for(conn, keys) }
    end

    # --- Writes -------------------------------------------------------

    # Saves an ItemCollection (or Array of Items) into the table.
    # Returns the number of *newly inserted* rows.
    def save(items)
      items = items.is_a?(ItemCollection) ? items.to_a : Array(items)
      return 0 if items.empty?

      keys = column_keys(items)
      sql_table = quote_ident(@table)
      cols = ([:created_at] + keys).map { |c| quote_ident(c.to_s) }
      placeholders = cols.map { "?" }.join(", ")
      sql = "INSERT OR IGNORE INTO #{sql_table} (#{cols.join(", ")}) " \
            "VALUES (#{placeholders})"

      seen_in_batch = {}
      inserted = 0

      with_connection do |conn|
        schema_for(conn, keys)
        begin
          conn.transaction do
            items.each do |item|
              unless item.is_a?(Item)
                raise DatabaseError,
                      "cannot save #{item.class}: expected WebDataCollector::Item"
              end

              # De-duplicate within the batch as well.
              key_value = item[@unique_field]
              if key_value && seen_in_batch.key?(key_value)
                next
              end
              seen_in_batch[key_value] = true if key_value

              row = [timestamp] + keys.map { |k| item[k] }
              stmt = conn.prepare(sql)
              stmt.execute(*row)
              inserted += conn.execute("SELECT changes()").first.first
              stmt.close
            end
          end
        rescue SQLite3::Exception => e
          raise DatabaseError, "failed to save items into #{@table}: #{e.message}"
        end
      end

      @logger.info "Database: #{inserted} new record(s) saved into #{@db_path} " \
                   "(table #{@table}); total #{count}"
      inserted
    end

    # --- Reads --------------------------------------------------------

    # Loads all records as an ItemCollection (empty when the table
    # does not exist yet).
    def all(limit: nil)
      with_connection do |conn|
        return ItemCollection.new unless table_exists?(conn)

        sql_table = quote_ident(@table)
        cols = existing_columns(conn)
        sql = "SELECT * FROM #{sql_table} ORDER BY id"
        sql += " LIMIT #{limit.to_i}" if limit
        rows = conn.execute(sql)

        rows.inject(ItemCollection.new) do |col, row|
          col.add(Item.new(cols.zip(row).to_h))
        end
      end
    rescue SQLite3::Exception => e
      raise DatabaseError, "failed to read items: #{e.message}"
    end

    def count
      with_connection do |conn|
        return 0 unless table_exists?(conn)
        conn.execute("SELECT COUNT(*) FROM #{quote_ident(@table)}").first.first
      end
    rescue SQLite3::Exception
      0
    end

    # True when a record with this value of the unique field exists.
    def exists?(key_value)
      with_connection do |conn|
        return false unless table_exists?(conn)
        conn.execute(
          "SELECT 1 FROM #{quote_ident(@table)} " \
          "WHERE #{quote_ident(@unique_field.to_s)} = ? LIMIT 1",
          key_value
        ).any?
      end
    rescue SQLite3::Exception
      false
    end

    def clear!
      with_connection do |conn|
        return false unless table_exists?(conn)
        conn.execute("DELETE FROM #{quote_ident(@table)};")
        @logger.warn "Database: table #{@table} cleared"
        true
      end
    end

    private

    # Schema maintenance on an already-open connection.
    def schema_for(conn, keys)
      sql_table = quote_ident(@table)

      conn.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS #{sql_table} (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          created_at TEXT NOT NULL
        );
      SQL

      existing = existing_columns(conn)

      # The uniqueness column must exist BEFORE the unique index is
      # created — an index over a missing column degenerates into a
      # constraint that rejects every second row.
      unique_raw = @unique_field.to_s
      unless existing.include?(unique_raw)
        col = quote_ident(unique_raw)
        conn.execute("ALTER TABLE #{sql_table} ADD COLUMN #{col} TEXT;")
        @logger.info "Database: added uniqueness column #{col} to #{sql_table}"
        existing << unique_raw
      end

      keys.each do |k|
        next if existing.include?(k.to_s)
        col = quote_ident(k.to_s)
        conn.execute("ALTER TABLE #{sql_table} ADD COLUMN #{col} TEXT;")
        @logger.info "Database: added new column #{col} to #{sql_table}"
        existing << k.to_s
      end

      # Index name must NOT contain quoted identifiers — use the raw
      # (already validated) names; only the column reference is quoted.
      unique_col = quote_ident(unique_raw)
      conn.execute(
        "CREATE UNIQUE INDEX IF NOT EXISTS idx_#{@table}_#{@unique_field} " \
        "ON #{sql_table} (#{unique_col});"
      )
    end

    def table_exists?(conn)
      conn.execute(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", @table
      ).any?
    end

    def timestamp
      Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
    end

    # Union of attribute keys over all items, deterministic
    # first-seen order.
    def column_keys(items)
      keys = []
      items.each do |item|
        item.attributes.keys.each { |k| keys << k unless keys.include?(k.to_sym) }
      end
      keys
    end

    def existing_columns(conn)
      conn.execute("PRAGMA table_info(#{quote_ident(@table)})").map { |row| row[1] }
    end

    # Strict SQL identifier sanitizer: only [A-Za-z_][A-Za-z0-9_]*.
    # Values are NEVER interpolated — only identifiers pass here.
    def quote_ident(name)
      unless name.to_s.match?(IDENTIFIER_PATTERN)
        raise DatabaseError, "unsafe SQL identifier: #{name.inspect}"
      end
      "\"#{name}\""
    end
  end
end
