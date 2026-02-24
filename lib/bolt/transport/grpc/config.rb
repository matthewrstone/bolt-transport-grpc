# frozen_string_literal: true

module Bolt
  module Transport
    class GRPC
      class ConfigError < StandardError; end

      class Config
        attr_reader :host, :port, :username, :password, :tls, :skip_verify, :timeout

        DEFAULTS = {
          'port' => 9339,
          'tls' => true,
          'skip_verify' => false,
          'timeout' => 10
        }.freeze

        def initialize(options)
          opts = DEFAULTS.merge(options.transform_keys(&:to_s))

          @host = opts['host']
          raise ConfigError, 'host is required' if @host.nil? || @host.empty?

          @port = opts['port']
          @username = opts['username']
          @password = opts['password']
          @tls = opts['tls']
          @skip_verify = opts['skip_verify']
          @timeout = opts['timeout']
        end

        def to_connection_opts
          {
            host: @host,
            port: @port,
            username: @username,
            password: @password,
            tls: @tls,
            skip_verify: @skip_verify
          }
        end
      end
    end
  end
end
