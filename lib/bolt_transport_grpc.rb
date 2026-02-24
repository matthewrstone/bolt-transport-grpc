# frozen_string_literal: true

require 'bolt/transport/grpc'

begin
  require 'bolt'
  require 'bolt/config/options'
  require_relative 'bolt_transport_grpc/register'
  BoltTransportGrpc::Register.call
rescue LoadError
  # Bolt not available — standalone mode (tests without Bolt)
end
