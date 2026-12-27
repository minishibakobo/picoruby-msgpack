MRuby::Build.new("host") do |conf|
  conf.toolchain
  conf.gembox "default"
end
