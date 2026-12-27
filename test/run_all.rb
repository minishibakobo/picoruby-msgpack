# Runs the checks named, or all of them: bundle exec ruby test/run_all.rb [CHECK...]
# Checks run side by side, and so do the builds they need. JOBS is how many (the number of processors by default).
require "etc"
require "timeout"
require_relative "support/container"
require_relative "support/vm_build"

ROOT = File.realpath("..", __dir__)
BUILD = File.join(ROOT, "build")
LIB = File.join(ROOT, "mrblib", "msgpack.rb")
JOBS = Integer(ENV["JOBS"] || Etc.nprocessors)
TIMEOUT = 300

MRUBY = ["https://github.com/mruby/mruby.git", "350774d833c2f44dd3af5b128180e070443ee165"].freeze # 4.1.1
MRUBYC = ["https://github.com/mrubyc/mrubyc.git", "434bccd609f2a3e90d6bb95c458621898bc6a508"].freeze # release4.0.0
PICORUBY = ["https://github.com/picoruby/picoruby.git", "09dbb9d040f47916896aae265a44b62241381e14", %w[
  mrbgems/mruby-bin-mrbc mrbgems/mruby-compiler mrbgems/picoruby-machine/lib/estalloc
  mrbgems/picoruby-mruby/lib/mruby mrbgems/picoruby-mrubyc/lib/mrubyc
]].freeze # 4.1.0

# The files of each program: a part of test/, of the vectors in build/, or the library
COMMON = %w[lib check vectors vectors_errors run].freeze
INT64 = %w[vectors_int64 run_int64].freeze
BIGINT = %w[vectors_bigint run_bigint].freeze
PROGRAMS = {
  "mruby" => [*COMMON, *INT64, *BIGINT],
  "mrubyc32" => [*COMMON, "run_int32", "run_range64"],
  "mrubyc64" => [*COMMON, *INT64, "run_range64"],
  "picoruby" => [*COMMON, *INT64, "run_range64"],
  "picoruby32" => [*COMMON, *INT64, *BIGINT],
  "femtoruby" => [*COMMON, *INT64, "run_range64"]
}.freeze
LARGE = %w[lib check vectors_errors run_large].freeze
# The VMs that have the gem, which the smoke test calls
GEMS = %w[gem_mruby picoruby picoruby32 femtoruby].freeze
CHECKS = ["subset", *GEMS.map { |vm| "gem_#{vm.delete_prefix("gem_")}" }, *PROGRAMS.keys, *PROGRAMS.keys.map { |vm| "#{vm}_large" }].freeze

def side_by_side(names)
  queue = Queue.new(names).close
  results = {}
  Array.new([JOBS, names.size].min) do
    Thread.new do
      while (name = queue.pop)
        results[name] = begin
          yield name
        rescue StandardError => e
          e
        end
      end
    end
  end.each(&:join)
  results
end

def test_file(name) = File.join(ROOT, "test", "#{name}.rb")

def part(name)
  return LIB if name == "lib"

  name.start_with?("vectors") ? File.join(BUILD, "#{name}.rb") : test_file(name)
end

# Linux on x86_64 with gcc-multilib runs 32-bit programs itself
def container
  return if RUBY_PLATFORM.start_with?("x86_64-linux") &&
            system("gcc", "-m32", "-x", "c", "-", "-o", File::NULL, in: IO.popen(["echo", "#include <stdio.h>\nint main(void){return 0;}"]),
                                                                    out: File::NULL, err: File::NULL)

  @container ||= Container.new(ROOT, File.join(ROOT, "test", "Dockerfile"), File.read(File.join(ROOT, ".ruby-version")).strip)
                          .tap { |linux| linux.prepare(File.join(BUILD, "linux_image.log")) }
end

def run(name, command, env: {}, timeout: TIMEOUT)
  log = File.join(BUILD, "#{name}.log")
  pid = spawn(env, *command, out: log, err: [:child, :out])
  status = Timeout.timeout(timeout) { Process.wait2(pid).last }
  [File.read(log), status.success? ? nil : status.to_s]
rescue Timeout::Error
  Process.kill(:KILL, pid)
  Process.wait(pid)
  [File.read(log), "timed out"]
end

# mruby/c's scheduler with a fixed Integer width. 32 is its default
def build_mrubyc(source, bits)
  exe = File.join(BUILD, "mrubyc#{bits}")
  src = File.join(source, "src")
  hal = File.join(source, "hal", "posix")
  command = ["cc", "-O1", "-DMRBC_ALLOC_LIBC", *("-DMRBC_INT64" if bits == "64"), "-I", src, "-I", hal,
             *Dir[File.join(src, "*.c")].sort, File.join(hal, "hal.c"), File.join(source, "sample_c", "sample_scheduler.c"), "-o", exe]
  id = [*command, IO.popen(%w[cc --version], &:read), *VMBuild::VARIABLES.map { |name| "#{name}=#{ENV[name]}" }].join("\n")
  stamp = "#{exe}.stamp"
  return false if File.exist?(exe) && File.exist?(stamp) && File.read(stamp) == id

  FileUtils.rm_f(stamp)
  output, failure = run("build_mrubyc#{bits}", command)
  raise "#{output}\nmrubyc#{bits}: the build failed" if failure

  File.write(stamp, id)
  true
end

checks = ARGV.empty? ? CHECKS : ARGV
abort "unknown check: #{(checks - CHECKS).join(" ")}. The checks are #{CHECKS.join(" ")}" unless (checks - CHECKS).empty?

FileUtils.mkdir_p(BUILD)
mrubyc = Checkout.fetch(BUILD, *MRUBYC)
autogen = File.join(mrubyc, "src", "_autogen_builtin_symbol.h")
unless File.exist?(autogen)
  output, failure = run("autogen_mrubyc", ["make", "-C", File.join(mrubyc, "src"), "autogen"])
  abort output if failure
end

build = lambda do |target, source, gems: { "picoruby-msgpack" => ROOT }, container: nil, config: target.delete_prefix("msgpack_")|
  VMBuild.new(source: source, target: target, config: test_file("#{config}_config"), gems: gems, container: container)
end
needed = checks.map { |check| check.start_with?("gem_") && check != "gem_mruby" ? check.delete_prefix("gem_") : check.delete_suffix("_large") }.uniq - ["subset"]
needed |= ["mruby"] if needed.any? { |vm| vm.start_with?("mrubyc") } # it has the mrbc
mruby = Checkout.fetch(BUILD, *MRUBY) if needed.intersect?(%w[mruby gem_mruby])
picoruby = Checkout.fetch(BUILD, *PICORUBY) if needed.intersect?(%w[picoruby picoruby32 femtoruby])
vms = needed.to_h do |name|
  [name, case name
         when "mruby" then build.call("host", mruby, gems: {}, config: "mruby")
         when "gem_mruby" then build.call("gem", mruby, config: "mruby_gem")
         when "picoruby32" then build.call("msgpack_picoruby32", picoruby, container: container)
         when "picoruby", "femtoruby" then build.call("msgpack_#{name}", picoruby)
         end]
end
program = ->(vm) { { "gem_mruby" => "mruby", "picoruby32" => "picoruby" }.fetch(vm, vm) }

built = side_by_side(needed) do |vm|
  vms[vm] ? vms[vm].build(vms[vm].bin(program.call(vm)), *(vms[vm].bin("mrbc") if vm == "mruby")) : build_mrubyc(mrubyc, vm.delete_prefix("mrubyc"))
end
built.each { |vm, result| puts result.is_a?(StandardError) ? result.message : "#{vm}: #{result ? "built" : "the build is up to date"}" }

output, failure = run("gen_vectors", [RbConfig.ruby, test_file("gen_vectors"), BUILD])
abort output if failure

# In the container when the VM is one of its programs
in_place = lambda do |vm, command, env|
  vm == "picoruby32" && container ? container.command(*command, env: env) : [env, command]
end

results = side_by_side(checks) do |check|
  if check == "subset"
    output, failure = run(check, [RbConfig.ruby, test_file("check_subset"), LIB, mrubyc])
    next [output.strip, failure]
  end
  vm = needed.find { |name| check == name || check == "#{name}_large" || check == "gem_#{name}" }
  next ["", "the build failed"] if built[vm].is_a?(StandardError) || built["mruby"].is_a?(StandardError)

  exe = vms[vm] ? vms[vm].bin(program.call(vm)) : File.join(BUILD, vm)
  if check.start_with?("gem_")
    smoke = 'p MessagePack.unpack(MessagePack.pack([1.5, "a", { "k" => -1 }]))'
    env, command = in_place.call(vm, vm == "gem_mruby" ? [exe, "-e", smoke] : [exe, test_file("smoke")], {})
    output, failure = run(check, command, env: env)
    next [output.strip, failure || (output.delete(" ") == %([1.5,"a",{"k"=>-1}]\n) ? nil : "unexpected output")]
  end

  parts = [*(check.end_with?("_large") ? LARGE : PROGRAMS.fetch(vm)), "report"].map { |name| part(name) }
  if vm.start_with?("mruby")
    mrb = File.join(BUILD, "test_#{check}.mrb")
    output, failure = run("compile_#{check}", [vms["mruby"].bin("mrbc"), "-o", mrb, *parts])
    next [output, failure] if failure

    env, command = {}, [exe, *("-b" if vm == "mruby"), mrb]
  else
    script = File.join(BUILD, "test_#{check}.rb")
    File.write(script, parts.map { |path| File.read(path) }.join("\n"))
    # mruby's estalloc needs more than its default for the large ones
    env, command = in_place.call(vm, [exe, script], vm == "femtoruby" ? {} : { "PICORUBY_HEAP_SIZE" => "262144" })
  end
  output, failure = run("test_#{check}", command, env: env)
  summary = output.b.lines.last.to_s.strip
  [output.b.strip, failure || (summary.match?(/\A[1-9]\d* tests, 0 failures\z/) ? nil : "failed")]
end

failed = checks.select do |check|
  output, failure = results[check].is_a?(StandardError) ? ["", results[check].message] : results[check]
  puts "#{check}: #{failure ? "#{failure}\n#{output}" : output}"
  failure
end
abort "failed: #{failed.join(", ")}" unless failed.empty?
