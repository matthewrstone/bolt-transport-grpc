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

unless params['operation']
  puts({ status: 'failure', _error: { msg: 'operation is required', kind: 'bolt-transport-grpc/missing-parameter' } }.to_json)
  exit 1
end

require_relative '../lib/bolt/transport/grpc/config'
require_relative '../lib/bolt/transport/grpc/connection'

begin
  config = Bolt::Transport::GRPC::Config.new(config_opts)
  conn = Bolt::Transport::GRPC::Connection.new(**config.to_connection_opts)

  case params['operation']
  when 'update'
    response = conn.set(updates: [{ path: params['path'], val: params['val'] }])
  when 'replace'
    response = conn.set(replaces: [{ path: params['path'], val: params['val'] }])
  when 'delete'
    response = conn.set(deletes: [params['path']])
  else
    puts({ status: 'failure', _error: { msg: "Unsupported operation: #{params['operation']}", kind: 'bolt-transport-grpc/invalid-operation' } }.to_json)
    exit 1
  end

  results = response.response.map do |r|
    {
      'path' => '/' + r.path.elem.map { |e|
        e.key.length == 0 ? e.name : "#{e.name}#{e.key.map { |k, v| "[#{k}=#{v}]" }.join}"
      }.join('/'),
      'op' => r.op.to_s
    }
  end

  result = { 'status' => 'success', 'timestamp' => response.timestamp, 'results' => results }
  puts result.to_json
rescue StandardError => e
  puts({ status: 'failure', _error: { msg: e.message, kind: 'bolt-transport-grpc/task-error' } }.to_json)
  exit 1
ensure
  conn&.close
end
