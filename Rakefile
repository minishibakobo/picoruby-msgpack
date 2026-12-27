require "rake/clean"

CLOBBER.include("build")

task default: %w[lint test]

desc "Run every check on every VM"
task :test do
  sh "bundle", "exec", "ruby", "test/run_all.rb"
end

desc "Check the code that CRuby runs with RuboCop's Lint"
task :lint do
  sh "bundle", "exec", "rubocop"
end
