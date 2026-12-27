if RUBY_ENGINE == "mruby/c"
  CHECK.limits(LIMITS, 65535)
else
  CHECK.large(LARGE)
end
