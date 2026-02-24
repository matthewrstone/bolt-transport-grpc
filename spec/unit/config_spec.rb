# frozen_string_literal: true

require 'spec_helper'
require 'bolt/transport/grpc/config'

RSpec.describe Bolt::Transport::GRPC::Config do
  describe '#initialize' do
    it 'requires host' do
      expect { described_class.new({}) }.to raise_error(
        Bolt::Transport::GRPC::ConfigError, /host is required/
      )
    end

    it 'accepts all options' do
      config = described_class.new(
        'host' => 'fw1.example.com',
        'port' => 443,
        'username' => 'admin',
        'password' => 'secret',
        'tls' => false,
        'skip_verify' => true,
        'timeout' => 30
      )

      expect(config.host).to eq('fw1.example.com')
      expect(config.port).to eq(443)
      expect(config.username).to eq('admin')
      expect(config.password).to eq('secret')
      expect(config.tls).to eq(false)
      expect(config.skip_verify).to eq(true)
      expect(config.timeout).to eq(30)
    end
  end

  describe 'defaults' do
    let(:config) { described_class.new('host' => 'fw1.example.com') }

    it 'defaults port to 9339' do
      expect(config.port).to eq(9339)
    end

    it 'defaults tls to true' do
      expect(config.tls).to eq(true)
    end

    it 'defaults skip_verify to false' do
      expect(config.skip_verify).to eq(false)
    end

    it 'defaults timeout to 10' do
      expect(config.timeout).to eq(10)
    end

    it 'defaults username to nil' do
      expect(config.username).to be_nil
    end

    it 'defaults password to nil' do
      expect(config.password).to be_nil
    end
  end

  describe '#to_connection_opts' do
    it 'returns a hash suitable for Connection.new' do
      config = described_class.new(
        'host' => 'fw1.example.com',
        'port' => 9339,
        'username' => 'admin',
        'password' => 'secret',
        'tls' => true,
        'skip_verify' => true
      )

      opts = config.to_connection_opts
      expect(opts).to eq(
        host: 'fw1.example.com',
        port: 9339,
        username: 'admin',
        password: 'secret',
        tls: true,
        skip_verify: true
      )
    end
  end

  describe 'symbol key access' do
    it 'also accepts symbol keys' do
      config = described_class.new(host: 'fw1.example.com', port: 443)
      expect(config.host).to eq('fw1.example.com')
      expect(config.port).to eq(443)
    end
  end
end
