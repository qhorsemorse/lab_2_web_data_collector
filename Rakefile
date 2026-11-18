# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "test" << "lib"
  t.test_files = FileList["test/test_*.rb"]
  t.verbose = true
end

desc "Run the standard flow (ruby main.rb)"
task :run do
  ruby "main.rb"
end

desc "Run a DSL pipeline (DSL_FILE=dsl/books_pipeline.rb rake dsl)"
task :dsl do
  file = ENV["DSL_FILE"] || "dsl/books_pipeline.rb"
  ruby "main.rb", "--dsl", file
end

desc "Remove generated artifacts (db, exports, logs)"
task :clean do
  FileUtils.rm_rf(Dir["data/*.sqlite3"])
  FileUtils.rm_rf(Dir["output/*"]) rescue nil
  FileUtils.rm_rf(Dir["logs/*.log"])
  puts "Cleaned data/, output/, logs/."
end

task default: :run
