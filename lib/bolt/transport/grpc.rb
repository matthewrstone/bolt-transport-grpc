# frozen_string_literal: true

require 'json'
require_relative 'grpc/config'
require_relative 'grpc/connection'

module Bolt
  module Transport
    class GRPC
      attr_reader :config

      def initialize(options = {})
        @config = Config.new(options)
        @connection = Connection.new(**@config.to_connection_opts)
      end

      def run_command(command)
        response = @connection.get(command)
        format_get_response(response)
      rescue ConnectionError => e
        { 'status' => 'failure', 'error' => e.message }
      end

      def run_task(task_name, arguments = {})
        case task_name
        when 'gnmi_get'
          run_gnmi_get(arguments)
        when 'gnmi_capabilities'
          run_gnmi_capabilities
        when 'gnmi_set'
          run_gnmi_set(arguments)
        else
          { 'status' => 'failure', 'error' => "Unsupported task: #{task_name}" }
        end
      end

      def upload_file(_local_path, _remote_path)
        { 'status' => 'failure', 'error' => 'File upload is not supported by the gRPC transport' }
      end

      def download_file(_remote_path, _local_path)
        { 'status' => 'failure', 'error' => 'File download is not supported by the gRPC transport' }
      end

      private

      def run_gnmi_get(arguments)
        path = arguments['path']
        unless path
          return { 'status' => 'failure', 'error' => 'path is required for gnmi_get task' }
        end

        response = @connection.get(path)
        format_get_response(response)
      rescue ConnectionError => e
        { 'status' => 'failure', 'error' => e.message }
      end

      def run_gnmi_capabilities
        response = @connection.capabilities
        {
          'status' => 'success',
          'gNMI_version' => response.gNMI_version,
          'supported_models' => response.supported_models.map do |m|
            { 'name' => m.name, 'organization' => m.organization, 'version' => m.version }
          end,
          'supported_encodings' => response.supported_encodings.map(&:to_s)
        }
      rescue ConnectionError => e
        { 'status' => 'failure', 'error' => e.message }
      end

      def run_gnmi_set(arguments)
        path = arguments['path']
        operation = arguments['operation']
        val = arguments['val']

        unless path
          return { 'status' => 'failure', 'error' => 'path is required for gnmi_set task' }
        end

        unless operation
          return { 'status' => 'failure', 'error' => 'operation is required for gnmi_set task' }
        end

        case operation
        when 'update'
          response = @connection.set(updates: [{ path: path, val: val }])
        when 'replace'
          response = @connection.set(replaces: [{ path: path, val: val }])
        when 'delete'
          response = @connection.set(deletes: [path])
        else
          return { 'status' => 'failure', 'error' => "Unsupported operation: #{operation}" }
        end

        format_set_response(response)
      rescue ConnectionError => e
        { 'status' => 'failure', 'error' => e.message }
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
