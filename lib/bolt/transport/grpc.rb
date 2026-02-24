# frozen_string_literal: true

require 'json'
require 'bolt/transport/base'
require 'bolt/result'

module Bolt
  module Transport
    # Forward-declare with correct superclass before loading nested classes
    # that re-open GRPC without specifying a superclass.
    class GRPC < Base; end
  end
end

require_relative 'grpc/config'
require_relative 'grpc/connection'

module Bolt
  module Transport
    class GRPC
      def initialize
        super
      end

      def run_command(target, command, _options = {}, position = [])
        conn = connection_for(target)
        response = conn.get(command)
        value = format_get_response(response)
        Bolt::Result.new(target, value: value, action: 'command', object: command)
      rescue GRPC::ConnectionError => e
        Bolt::Result.from_exception(target, e, action: 'command', position: position)
      ensure
        conn&.close
      end

      def run_task(target, task, arguments, _options = {}, position = [])
        conn = connection_for(target)
        # Strip module prefix: 'grpc::gnmi_get' -> 'gnmi_get'
        task_name = task.name.split('::').last
        value = case task_name
                when 'gnmi_get'
                  run_gnmi_get(conn, arguments)
                when 'gnmi_capabilities'
                  run_gnmi_capabilities(conn)
                when 'gnmi_set'
                  run_gnmi_set(conn, arguments)
                else
                  { 'status' => 'failure',
                    '_error' => { 'kind' => 'bolt-transport-grpc/unsupported-task',
                                  'msg' => "Unsupported task: #{task_name}" } }
                end
        Bolt::Result.new(target, value: value, action: 'task', object: task.name)
      rescue GRPC::ConnectionError => e
        Bolt::Result.from_exception(target, e, action: 'task', position: position)
      ensure
        conn&.close
      end

      def run_script(_target, _script, _arguments, _options = {}, _position = [])
        raise NotImplementedError, 'The gRPC transport does not support running scripts'
      end

      def upload(_target, _source, _destination, _options = {})
        raise NotImplementedError, 'The gRPC transport does not support file upload'
      end

      def download(_target, _source, _destination, _options = {})
        raise NotImplementedError, 'The gRPC transport does not support file download'
      end

      def connected?(target)
        conn = connection_for(target)
        conn.capabilities
        true
      rescue StandardError
        false
      ensure
        conn&.close
      end

      private

      def connection_for(target)
        config_hash = target.transport_config.to_h
        opts = config_hash.merge('host' => target.host)
        config = Config.new(opts)
        Connection.new(**config.to_connection_opts)
      end

      def run_gnmi_get(conn, arguments)
        path = arguments['path']
        unless path
          return { 'status' => 'failure',
                   '_error' => { 'kind' => 'bolt-transport-grpc/missing-parameter',
                                 'msg' => 'path is required for gnmi_get task' } }
        end

        response = conn.get(path)
        format_get_response(response)
      rescue ConnectionError => e
        { 'status' => 'failure',
          '_error' => { 'kind' => 'bolt-transport-grpc/connection-error', 'msg' => e.message } }
      end

      def run_gnmi_capabilities(conn)
        response = conn.capabilities
        {
          'status' => 'success',
          'gNMI_version' => response.gNMI_version,
          'supported_models' => response.supported_models.map do |m|
            { 'name' => m.name, 'organization' => m.organization, 'version' => m.version }
          end,
          'supported_encodings' => response.supported_encodings.map(&:to_s)
        }
      rescue ConnectionError => e
        { 'status' => 'failure',
          '_error' => { 'kind' => 'bolt-transport-grpc/connection-error', 'msg' => e.message } }
      end

      def run_gnmi_set(conn, arguments)
        path = arguments['path']
        operation = arguments['operation']
        val = arguments['val']

        unless path
          return { 'status' => 'failure',
                   '_error' => { 'kind' => 'bolt-transport-grpc/missing-parameter',
                                 'msg' => 'path is required for gnmi_set task' } }
        end

        unless operation
          return { 'status' => 'failure',
                   '_error' => { 'kind' => 'bolt-transport-grpc/missing-parameter',
                                 'msg' => 'operation is required for gnmi_set task' } }
        end

        case operation
        when 'update'
          response = conn.set(updates: [{ path: path, val: val }])
        when 'replace'
          response = conn.set(replaces: [{ path: path, val: val }])
        when 'delete'
          response = conn.set(deletes: [path])
        else
          return { 'status' => 'failure',
                   '_error' => { 'kind' => 'bolt-transport-grpc/invalid-operation',
                                 'msg' => "Unsupported operation: #{operation}" } }
        end

        format_set_response(response)
      rescue ConnectionError => e
        { 'status' => 'failure',
          '_error' => { 'kind' => 'bolt-transport-grpc/connection-error', 'msg' => e.message } }
      end

      def format_set_response(response)
        results = response.response.map do |r|
          {
            'path' => format_path(r.path),
            'op' => r.op.to_s
          }
        end

        { 'status' => 'success', 'timestamp' => response.timestamp, 'results' => results }
      end

      def format_get_response(response)
        notifications = response.notification.map do |notification|
          {
            'timestamp' => notification.timestamp,
            'updates' => notification.update.map do |update|
              {
                'path' => format_path(update.path),
                'val' => extract_typed_value(update.val)
              }
            end
          }
        end

        { 'status' => 'success', 'notifications' => notifications }
      end

      def format_path(path)
        return '/' if path.nil? || path.elem.empty?

        '/' + path.elem.map do |elem|
          if elem.key.length == 0
            elem.name
          else
            keys = elem.key.map { |k, v| "[#{k}=#{v}]" }.join
            "#{elem.name}#{keys}"
          end
        end.join('/')
      end

      def extract_typed_value(val)
        return nil if val.nil?

        case val.value
        when :json_ietf_val
          JSON.parse(val.json_ietf_val)
        when :json_val
          JSON.parse(val.json_val)
        when :string_val
          val.string_val
        when :int_val
          val.int_val
        when :uint_val
          val.uint_val
        when :bool_val
          val.bool_val
        when :ascii_val
          val.ascii_val
        else
          val.to_s
        end
      rescue JSON::ParserError
        val.to_s
      end
    end
  end
end
