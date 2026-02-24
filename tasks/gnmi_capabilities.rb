#!/usr/bin/env ruby
# frozen_string_literal: true

require 'json'

params = JSON.parse($stdin.read)
target = params['_target'] || {}
transport_config = target['grpc'] || {}

config_opts = {
  'host' => target['host'] || target['uri'],
  'port' => transport_config['port'] || 9339,
  'username' => transport_config['username'],
  'password' => transport_config['password'],
  'tls' => transport_config.fetch('tls', true),
  'skip_verify' => transport_config.fetch('skip_verify', false)
}

require_relative '../lib/bolt/transport/grpc/config'
require_relative '../lib/bolt/transport/grpc/connection'

begin
  config = Bolt::Transport::GRPC::Config.new(config_opts)
  conn = Bolt::Transport::GRPC::Connection.new(**config.to_connection_opts)

  response = conn.capabilities

  result = {
    'status' => 'success',
    'gNMI_version' => response.gNMI_version,
    'supported_models' => response.supported_models.map do |m|
      { 'name' => m.name, 'organization' => m.organization, 'version' => m.version }
    end,
    'supported_encodings' => response.supported_encodings.map(&:to_s)
  }
  puts result.to_json
rescue StandardError => e
  puts({ status: 'failure', _error: { msg: e.message, kind: 'bolt-transport-grpc/task-error' } }.to_json)
  exit 1
ensure
  conn&.close
end
