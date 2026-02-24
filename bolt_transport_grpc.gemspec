# frozen_string_literal: true

Gem::Specification.new do |s|
  s.name        = 'bolt_transport_grpc'
  s.version     = '0.1.0'
  s.summary     = 'Bolt gRPC/gNMI transport plugin'
  s.description = 'A Puppet Bolt transport for communicating with network devices via gNMI over gRPC.'
  s.authors     = ['Matthew']
  s.license     = 'Apache-2.0'

  s.files       = Dir['lib/**/*.rb']
  s.require_paths = ['lib']

  s.required_ruby_version = '>= 3.0'

  s.add_dependency 'grpc', '~> 1.67'
  s.add_dependency 'google-protobuf', '~> 4.29'
end
