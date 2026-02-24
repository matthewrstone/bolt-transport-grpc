# frozen_string_literal: true

require 'bolt/transport/grpc'
require 'bolt/config/transport/grpc'

module BoltTransportGrpc
  module Register
    def self.call
      register_transport
      register_transport_config
      register_inventory_options
    end

    # Add :grpc => Bolt::Transport::GRPC to Bolt::TRANSPORTS
    def self.register_transport
      return if Bolt::TRANSPORTS.key?(:grpc)

      transports = Bolt::TRANSPORTS.dup
      transports[:grpc] = Bolt::Transport::GRPC
      transports.freeze

      Bolt.send(:remove_const, :TRANSPORTS)
      Bolt.const_set(:TRANSPORTS, transports)
    end

    # Add 'grpc' => Bolt::Config::Transport::GRPC to TRANSPORT_CONFIG
    def self.register_transport_config
      options_mod = Bolt::Config::Options
      return if options_mod::TRANSPORT_CONFIG.key?('grpc')

      config = options_mod::TRANSPORT_CONFIG.dup
      config['grpc'] = Bolt::Config::Transport::GRPC
      config.freeze

      options_mod.send(:remove_const, :TRANSPORT_CONFIG)
      options_mod.const_set(:TRANSPORT_CONFIG, config)
    end

    # Add 'grpc' to the transport enum and add a 'grpc' config section
    # definition in INVENTORY_OPTIONS
    def self.register_inventory_options
      options_mod = Bolt::Config::Options
      return if options_mod::INVENTORY_OPTIONS.key?('grpc')

      inv = options_mod::INVENTORY_OPTIONS.dup

      # Update the transport enum to include 'grpc'
      transport_entry = inv['transport'].dup
      transport_entry[:enum] = transport_entry[:enum] + ['grpc']
      inv['transport'] = transport_entry

      # Add the 'grpc' config section
      inv['grpc'] = {
        description: 'A map of configuration options for the grpc transport.',
        type: Hash,
        additionalProperties: true,
        _plugin: true,
        _example: { 'port' => 9339, 'username' => 'admin', 'tls' => true }
      }

      inv.freeze

      options_mod.send(:remove_const, :INVENTORY_OPTIONS)
      options_mod.const_set(:INVENTORY_OPTIONS, inv)
    end

    private_class_method :register_transport, :register_transport_config, :register_inventory_options
  end
end
