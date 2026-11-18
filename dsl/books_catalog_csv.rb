# frozen_string_literal: true

# ------------------------------------------------------------------
# DSL pipeline: "Books catalog (CSV export)"
# ------------------------------------------------------------------
# A second, intentionally different pipeline on the same source:
# different table, different filters, CSV export — to demonstrate
# that nothing in the code has to change between pipelines.
#
# Run it with:
#   DSL_FILE=dsl/books_catalog_csv.rb rake dsl
# ------------------------------------------------------------------

pipeline "Books catalog (CSV)" do
  source "https://books.toscrape.com/"

  extract do
    field :name, selector: "h3 a", attribute: "title"
    field :price, selector: "p.price_color", type: :float
    field :availability, selector: "p.instock.availability"
    field :url, selector: "a", attribute: "href"
  end

  # Keep only books that are in stock and cheaper than £100.
  filter :availability do |value|
    value.to_s.include?("In stock")
  end

  filter :price do |value|
    value.to_f.between?(0, 100)
  end

  save_to :sqlite, table: "books_csv"
  export :csv, path: "output/books_csv.csv"
end
