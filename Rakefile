# frozen_string_literal: true

require 'rake'
require 'rspec/core/rake_task'

RSpec::Core::RakeTask.new(:spec) do |t|
  t.pattern = 'spec/**/*_spec.rb'
end

namespace :proto do
  desc 'Compile gNMI proto files to Ruby stubs'
  task :compile do
    proto_dir = File.join(__dir__, 'proto')
    out_dir = File.join(__dir__, 'lib', 'bolt', 'transport', 'generated')

    mkdir_p out_dir

    # Find grpc_tools_ruby_protoc
    protoc = `bundle exec which grpc_tools_ruby_protoc`.strip
    if protoc.empty?
      abort 'grpc_tools_ruby_protoc not found. Run bundle install first.'
    end

    proto_files = FileList["#{proto_dir}/**/*.proto"]
    proto_files.each do |proto_file|
      sh protoc,
         "--ruby_out=#{out_dir}",
         "--grpc_out=#{out_dir}",
         "-I#{proto_dir}",
         proto_file
    end

    puts "Proto stubs generated in #{out_dir}"
  end
end

task default: :spec
