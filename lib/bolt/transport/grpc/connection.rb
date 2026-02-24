# frozen_string_literal: true

require 'grpc'

# Load generated proto stubs
$LOAD_PATH.unshift(File.join(__dir__, '..', 'generated')) unless $LOAD_PATH.include?(File.join(__dir__, '..', 'generated'))
require 'gnmi/gnmi_services_pb'

module Bolt
  module Transport
    class GRPC
      class ConnectionError < StandardError; end

      class Connection
        attr_reader :host, :port, :username, :password, :tls, :skip_verify

        def initialize(host:, port: 9339, username: nil, password: nil, tls: true, skip_verify: false)
          @host = host
          @port = port
          @username = username
          @password = password
          @tls = tls
          @skip_verify = skip_verify
          @stub = nil
        end

        def channel_credentials
          return :this_channel_is_insecure unless @tls

          if @skip_verify
            ::GRPC::Core::ChannelCredentials.new
          else
            ::GRPC::Core::ChannelCredentials.new
          end
        end

        def metadata
          {
            'username' => @username,
            'password' => @password
          }
        end

        def stub
          @stub ||= Gnmi::GNMI::Stub.new(
            "#{@host}:#{@port}",
            channel_credentials
          )
        end

        def parse_path(path_string)
          path_string = path_string.sub(%r{^/}, '')
          return Gnmi::Path.new if path_string.empty?

          elems = []
          # Split on '/' but not inside brackets
          segments = path_string.scan(%r{[^/\[]+(?:\[[^\]]*\])*})

          segments.each do |segment|
            name = segment[/^[^\[]+/]
            keys = {}

            segment.scan(/\[([^=]+)=([^\]]+)\]/) do |key, value|
              keys[key] = value
            end

            elems << Gnmi::PathElem.new(name: name, key: keys)
          end

          Gnmi::Path.new(elem: elems)
        end

        def get(path_string)
          path = parse_path(path_string)
          request = Gnmi::GetRequest.new(
            path: [path],
            encoding: :JSON_IETF
          )

          stub.get(request, metadata: metadata)
        rescue ::GRPC::BadStatus => e
          raise ConnectionError, "gNMI Get failed: #{e.message}"
        end

        def capabilities
          request = Gnmi::CapabilityRequest.new
          stub.capabilities(request, metadata: metadata)
        rescue ::GRPC::BadStatus => e
          raise ConnectionError, "gNMI Capabilities failed: #{e.message}"
        end

        def set(deletes: [], replaces: [], updates: [])
          delete_paths = deletes.map { |p| parse_path(p) }

          replace_ops = replaces.map do |r|
            Gnmi::Update.new(
              path: parse_path(r[:path]),
              val: Gnmi::TypedValue.new(json_ietf_val: r[:val])
            )
          end

          update_ops = updates.map do |u|
            Gnmi::Update.new(
              path: parse_path(u[:path]),
              val: Gnmi::TypedValue.new(json_ietf_val: u[:val])
            )
          end

          request = Gnmi::SetRequest.new(
            delete: delete_paths,
            replace: replace_ops,
            update: update_ops
          )

          stub.set(request, metadata: metadata)
        rescue ::GRPC::BadStatus => e
          raise ConnectionError, "gNMI Set failed: #{e.message}"
        end

        def close
          @stub = nil
        end
      end
    end
  end
end
