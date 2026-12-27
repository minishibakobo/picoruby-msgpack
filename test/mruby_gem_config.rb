MRuby::Build.new("gem") do |conf|
  conf.toolchain
  conf.gem core: "mruby-bin-mrbc"
  conf.gem core: "mruby-bin-mruby"
  conf.gem File.expand_path("..", __dir__)
end
