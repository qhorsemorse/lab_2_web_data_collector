# frozen_string_literal: true

# ------------------------------------------------------------------
# DSL pipeline: "Books catalog"
# ------------------------------------------------------------------
# Declarative description of the whole data pipeline. This file is
# LOADABLE DESCRIPTION, not code — it is validated by PipelineRunner
# before anything is executed, and it uses the part I components
# (parser, SQLite connector, exporters) without duplicating them.
#
# Run it with:
#   ruby main.rb --dsl dsl/books_pipeline.rb
#   DSL_FILE=dsl/books_pipeline.rb rake dsl
# ------------------------------------------------------------------

pipeline "Books catalog" do
  # 1. Where the data comes from (validated before execution).
  source "https://books.toscrape.com/"

  # 2. Which fields to extract from each catalog record
  #    (selectors are relative to the item container element,
  #    which is configured in settings.yml as parser.item_selector).
  extract do
    field :name, selector: "h3 a", attribute: "title"   # full title attribute
    field :price, selector: "p.price_color", type: :float  # "£51.77" -> 51.77
    field :availability, selector: "p.instock.availability"
    field :url, selector: "a", attribute: "href"        # resolved to absolute URL
  end

  # 3. Filtering rules. The block receives the field VALUE of the
  #    current item; multiple filters are combined with logical AND.
  filter :availability do |value|
    value.to_s.include?("In stock")
  end

  filter :price do |value|
    value.to_f > 0
  end

  # 4. Persist the result in the application SQLite database,
  #    in its own table (same DB file as config/settings.yml).
  save_to :sqlite, table: "books_dsl"

  # 5. Export the result as a file.
  export :json, path: "output/books_dsl.json"
end
