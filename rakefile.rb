task :default do
    sh 'rake -T'
end

desc "Build Stride and install it if $gubg/bin exists"
task :install do
  prefix = ENV["gubg"]
  if prefix && !prefix.empty? && File.directory?(File.join(prefix, "bin"))
    sh "zig", "build", "--prefix", File.expand_path(prefix)
  else
    sh "zig", "build"
  end
end

desc "Run Stride tests"
task :test do
  sh "zig", "build", "test", "--summary", "all"
end
