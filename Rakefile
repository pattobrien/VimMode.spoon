task :spec do
  system("bundle exec rspec -t advanced spec")
  system("bundle exec rspec -t fallback spec")
end

namespace :conformance do
  task :generate do
    system("nvim -l spec/conformance/generate.lua")
  end

  task :run do
    system("spec/conformance/run.sh")
  end
end
