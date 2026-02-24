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

unless params['path']
  puts({ status: 'failure', _error: { msg: 'path is required', kind: 'bolt-transport-grpc/missing-parameter' } }.to_json)
  exit 1
end

require_relative '../lib/bolt/transport/grpc/config'
require_relative '../lib/bolt/transport/grpc/connection'

begin
  config = Bolt::Transport::GRPC::Config.new(config_opts)
  conn = Bolt::Transport::GRPC::Connection.new(**config.to_connection_opts)

  response = conn.get(params['path'])

  notifications = response.notification.map do |notification|
    {
      'timestamp' => notification.timestamp,
      'updates' => notification.update.map do |update|
        {
          'path' => '/' + update.path.elem.map { |e|
            e.key.length == 0 ? e.name : "#{e.name}#{e.key.map { |k, v| "[#{k}=#{v}]" }.join}"
          }.join('/'),
          'val' => begin
            JSON.parse(update.val.json_ietf_val)
          rescue StandardError
            update.val.to_s
          end
        }
      end
    }
  end

  result = { 'status' => 'success', 'notifications' => notifications }
  puts result.to_json
rescue StandardError => e
  puts({ status: 'failure', _error: { msg: e.message, kind: 'bolt-transport-grpc/task-error' } }.to_json)
  exit 1
ensure
  conn&.close
end
