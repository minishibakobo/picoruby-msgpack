# linux/amd64 with gcc -m32, for the machines that cannot build and run 32-bit x86 programs themselves
class Container
  IMAGE = "picoruby-msgpack-linux"

  # root: the directory that the container sees as /work
  def initialize(root, dockerfile, ruby)
    @root = root
    @dockerfile = dockerfile
    @ruby = ruby
  end

  # What the image is made from
  def to_s = "#{@ruby}\n#{File.read(@dockerfile)}"

  def prepare(log)
    system("docker", "build", "--platform", "linux/amd64", "--build-arg", "RUBY=#{@ruby}", "-t", IMAGE, "-f", @dockerfile,
           File.dirname(@dockerfile), out: log, err: [:child, :out]) || raise("#{File.read(log)}\ndocker build failed")
  end

  def command(*words, env: {}, chdir: @root)
    [{}, ["docker", "run", "--rm", "--platform", "linux/amd64", "-v", "#{@root}:/work", "-w", inside(chdir),
          *env.flat_map { |name, value| ["-e", "#{name}=#{inside(value)}"] }, IMAGE, *words.map { |word| inside(word) }]]
  end

  private

  def inside(path) = path.start_with?(@root) ? path.sub(@root, "/work") : path
end
