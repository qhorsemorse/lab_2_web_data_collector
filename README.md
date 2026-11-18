# Web Data Collector (Ruby + DSL)

A Ruby application for the lab course *Network Information Technologies*.
It automatically collects records from a web catalog, converts them into
structured objects, filters, stores them in **SQLite** and exports the
results to a file.
The second part of the lab is a small **domain-specific language (DSL)**:
a declarative `.rb` file that describes a whole data pipeline and is
validated and executed by the already-built components — no code changes
needed between pipelines.

Default source: <https://books.toscrape.com> — a sandbox book catalog
that exists exactly for scraping practice (no personal data, public,
stable structure).

---

## Project structure

```
web_data_collector/
├── Gemfile / Gemfile.lock    # dependencies
├── Rakefile                  # rake run / rake dsl / rake test / rake clean
├── main.rb                   # entry point (standard flow and DSL)
├── config/
│   └── settings.yml          # all tunable parameters (YAML)
├── lib/
│   ├── errors.rb             # application error hierarchy
│   ├── item.rb               # one collected record
│   ├── item_collection.rb    # validated collection (Enumerable)
│   ├── configurator.rb       # YAML loading + validation (Configurator)
│   ├── logger_factory.rb     # console + file logging
│   ├── simple_website_parser.rb  # fetch (Mechanize) + extract (Nokogiri, CSS)
│   ├── database_connector.rb # SQLite: schema, parameterized SQL, dedup
│   ├── engine.rb             # coordinates the standard flow
│   ├── pipeline.rb           # pipeline configuration object (DSL result)
│   ├── pipeline_dsl.rb       # the DSL itself (builder)
│   ├── pipeline_runner.rb    # validates + executes a pipeline
│   └── exporters/            # json / csv / yaml exporters + factory
├── dsl/
│   ├── books_pipeline.rb     # demo pipeline: SQLite table + JSON export
│   └── books_catalog_csv.rb  # demo pipeline: different filters + CSV
├── test/                     # automated tests (minitest, no network)
├── data/                     # SQLite database (created at runtime)
├── output/                   # exported files
└── logs/                     # application log
```

## Requirements

* Ruby **3.1+** (developed on 3.3)
* Bundler
* `build-essential`, `libsqlite3-dev`, `libyaml-dev` (for native gems)

## Installation

```bash
cd web_data_collector
bundle install
```

## Running

Standard flow (parses the page in `config/settings.yml`, saves to SQLite,
exports the configured format):

```bash
bundle exec rake run            # or: bundle exec ruby main.rb
```

Run a DSL pipeline:

```bash
bundle exec rake dsl                        # dsl/books_pipeline.rb
DSL_FILE=dsl/books_catalog_csv.rb bundle exec rake dsl
bundle exec ruby main.rb --dsl dsl/books_pipeline.rb
```

Useful rake tasks: `rake run`, `rake dsl`, `rake test`, `rake clean`.

## Tests

```bash
bundle exec rake test
```

All parsing tests run on a local HTML fixture (no network access needed).
The suite covers: models, collection operations, configuration validation,
parser (including broken-record skipping and selector errors), SQLite
persistence (including duplicate prevention), exporters, the engine
(error paths) and the DSL (building, validation errors, filtering,
save and export through the part I components).

## Configuration (`config/settings.yml`)

| Key | Meaning |
| --- | --- |
| `application.name` | application name (logs) |
| `application.log_level` | `debug` / `info` / `warn` / `error` / `fatal` |
| `source.url` | the page to collect from |
| `source.timeout` | HTTP timeout in seconds |
| `source.user_agent` | User-Agent header |
| `source.max_items` | politeness limit (max records per run) |
| `parser.item_selector` | CSS selector of **one record** (container) |
| `parser.fields.<name>.selector` | CSS selector of the field **inside the record** |
| `parser.fields.<name>.attribute` | HTML attribute to read instead of the text (e.g. `title`, `href`) |
| `parser.fields.<name>.type` | `float` / `integer` normalization, default `string` |
| `parser.fields.<name>.required` | `false` allows the field to be missing |
| `database.adapter` / `database.path` / `database.table` | SQLite target |
| `database.unique_field` | duplicate-prevention key (default `url`) |
| `output.directory` / `output.format` / `output.file_name` | export |

All parameters are validated at start; a missing or invalid parameter
aborts the run with a clear message instead of a stack trace.

### How the default book-catalog selectors work

One record on the listing page is an element `article.product_pod`
(`parser.item_selector`). Inside a record:

| Field | Selector | Notes |
| --- | --- | --- |
| `name` | `h3 a` (attribute `title`) | full book name |
| `price` | `p.price_color` | `type: float` — "£51.77" → `51.77` |
| `availability` | `p.instock.availability` | text |
| `url` | `a` (attribute `href`) | relative links are resolved against the page URL |

Records missing a required field are skipped with a warning in the log;
a page without the container elements at all aborts the run with a
controlled `ParseError` (the site structure may have changed).

## Logging and error handling

Every run is logged to the console and to `logs/app.log`:
start/finish, source URL, number of parsed records, number of newly saved
records, export path and summary.

Typical failures are mapped to explicit error classes
(`SourceError`, `ParseError`, `DatabaseError`, `ExportError`,
`ConfigError`, `PipelineError`) and are reported as a short, readable
message on the console, while technical details stay in the log.
The process exits with code `1` on failure and `0` on success.

Example of a controlled failure (unavailable page):

```
2026-11-18 22:54:18 ERROR cannot fetch source page (Mechanize::ResponseCodeError): 404 => ...
2026-11-18 22:54:18 ERROR Run finished with an error: cannot fetch source page ...
Result : FAILED — cannot fetch source page ...
```

## SQLite and duplicate prevention

* The table, columns and the unique index are created automatically
  (new columns are added if the set of fields grows).
* All SQL is **parameterized**; identifiers are sanitized against a
  strict `[A-Za-z_][A-Za-z0-9_]*` pattern.
* The `unique_field` (default `url`) gets a `UNIQUE` index and inserts
  use `INSERT OR IGNORE`, so re-running the application does **not**
  duplicate records (verified by the test suite and by re-running the
  app).

## The DSL (part II)

A pipeline file is plain Ruby executed in a restricted builder context —
only the DSL keywords are callable, there is no `eval` of arbitrary
strings.

```ruby
pipeline "Books catalog" do
  source "https://books.toscrape.com/"      # validated before execution

  extract do
    field :name, selector: "h3 a", attribute: "title"
    field :price, selector: "p.price_color", type: :float
    field :availability, selector: "p.instock.availability"
    field :url, selector: "a", attribute: "href"
  end

  filter :availability { |value| value.to_s.include?("In stock") }
  filter :price        { |value| value.to_f > 0 }

  save_to :sqlite, table: "books_dsl"       # reuses DatabaseConnector
  export :json, path: "output/books_dsl.json"
end
```

**Keywords**

| Keyword | Meaning |
| --- | --- |
| `pipeline "Name" do ... end` | wraps the description; one per file |
| `source "url"` | the page to fetch (must be `http(s)://`) |
| `extract do ... end` | group of field definitions |
| `field :name, selector:, attribute:, required:, type:` | one extracted field (attribute: HTML attribute to read; type: `float`/`integer` normalization) |
| `filter :field { \|value\| ... }` | an item must return truthy for every filter; multiple filters are ANDed, applied in declaration order |
| `save_to :sqlite, table:` | persist through the part I `DatabaseConnector` (same DB file) |
| `export :format, path:` | `json` / `csv` / `yaml` |

**How it is executed** (`PipelineRunner`)

1. the DSL file is loaded and turned into a `Pipeline` configuration
   object (nothing is executed yet);
2. `Pipeline#validate!` checks all parameters (source URL, at least one
   field with a selector, supported storage/export, valid path, filters
   reference declared fields) — invalid description → `PipelineValidationError`;
3. the `SimpleWebsiteParser` from part I fetches and extracts data
   (field rules come from the DSL, the container selector and politeness
   settings come from `settings.yml`);
4. every filter is applied and logged (`field: before -> after` counts);
5. the filtered items are saved through the part I
   `DatabaseConnector` (table from `save_to`, unique field from the
   application config);
6. the result is exported with the chosen format;
7. the whole pipeline summary is logged.

A failure of any single stage is caught, logged, and reported in the run
summary instead of crashing the application.

## Extending

* **Another catalog**: change the URL, `item_selector` and field
  selectors in `settings.yml` (or create a new DSL file) — no code
  changes needed.
* **Another export format**: add an exporter class under
  `lib/exporters/` and register it in `ExporterFactory`.
* **More fields**: just add them to the configuration / DSL.

## Notes

* The app touches only one public page per run and limits the number of
  records (`max_items`) as a politeness measure.
* No secrets are stored in the repository; all runtime artifacts
  (`data/`, `output/`, `logs/` contents) are git-ignored.
