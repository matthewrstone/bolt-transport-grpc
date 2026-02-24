# frozen_string_literal: true

require 'spec_helper'

# Load generated proto stubs
$LOAD_PATH.unshift(File.join(__dir__, '..', '..', 'lib', 'bolt', 'transport', 'generated'))
require 'gnmi/gnmi_services_pb'

require 'bolt/transport/grpc/connection'

RSpec.describe Bolt::Transport::GRPC::Connection do
  let(:host) { 'firewall1.example.com' }
  let(:port) { 9339 }
  let(:username) { 'admin' }
  let(:password) { 'secret' }
  let(:options) do
    {
      host: host,
      port: port,
      username: username,
      password: password,
      tls: true,
      skip_verify: true
    }
  end

  subject(:connection) { described_class.new(**options) }

  describe '#initialize' do
    it 'accepts host, port, username, password, and tls options' do
      conn = described_class.new(**options)
      expect(conn.host).to eq(host)
      expect(conn.port).to eq(port)
      expect(conn.username).to eq(username)
    end

    it 'defaults port to 9339' do
      conn = described_class.new(host: host, username: username, password: password)
      expect(conn.port).to eq(9339)
    end

    it 'defaults tls to true' do
      conn = described_class.new(host: host, username: username, password: password)
      expect(conn.tls).to eq(true)
    end

    it 'defaults skip_verify to false' do
      conn = described_class.new(host: host, username: username, password: password)
      expect(conn.skip_verify).to eq(false)
    end
  end

  describe '#channel_credentials' do
    it 'returns GRPC::Core::ChannelCredentials for TLS' do
      expect(connection.channel_credentials).to be_a(GRPC::Core::ChannelCredentials)
    end

    it 'returns :this_channel_is_insecure when tls is false' do
      conn = described_class.new(**options.merge(tls: false))
      expect(conn.channel_credentials).to eq(:this_channel_is_insecure)
    end
  end

  describe '#metadata' do
    it 'returns a hash with username and password' do
      expect(connection.metadata).to eq(
        'username' => username,
        'password' => password
      )
    end
  end

  describe '#stub' do
    it 'returns a Gnmi::GNMI::Stub' do
      expect(connection.stub).to be_a(Gnmi::GNMI::Stub)
    end

    it 'connects to the configured host:port' do
      stub = connection.stub
      # The stub is created — we verify it doesn't raise
      expect(stub).not_to be_nil
    end
  end

  describe '#parse_path' do
    it 'parses a simple path' do
      path = connection.parse_path('/interfaces/interface')
      expect(path.elem.length).to eq(2)
      expect(path.elem[0].name).to eq('interfaces')
      expect(path.elem[1].name).to eq('interface')
    end

    it 'parses a path with keys' do
      path = connection.parse_path('/interfaces/interface[name=ethernet1/1]/state')
      expect(path.elem.length).to eq(3)
      expect(path.elem[1].name).to eq('interface')
      expect(path.elem[1].key).to eq({ 'name' => 'ethernet1/1' })
      expect(path.elem[2].name).to eq('state')
    end

    it 'parses a path with multiple keys' do
      path = connection.parse_path('/network-instances/network-instance[name=default]/protocols/protocol[identifier=BGP][name=bgp]')
      expect(path.elem[1].key).to eq({ 'name' => 'default' })
      expect(path.elem[3].key).to eq({ 'identifier' => 'BGP', 'name' => 'bgp' })
    end

    it 'parses a path with wildcard key' do
      path = connection.parse_path('/interfaces/interface[name=*]/state')
      expect(path.elem[1].key).to eq({ 'name' => '*' })
    end

    it 'handles root path' do
      path = connection.parse_path('/')
      expect(path.elem).to be_empty
    end

    it 'handles path without leading slash' do
      path = connection.parse_path('interfaces/interface')
      expect(path.elem.length).to eq(2)
      expect(path.elem[0].name).to eq('interfaces')
    end
  end

  describe '#get' do
    let(:mock_stub) { instance_double(Gnmi::GNMI::Stub) }
    let(:mock_response) do
      Gnmi::GetResponse.new(
        notification: [
          Gnmi::Notification.new(
            timestamp: 1_000_000,
            update: [
              Gnmi::Update.new(
                path: Gnmi::Path.new(
                  elem: [Gnmi::PathElem.new(name: 'interfaces')]
                ),
                val: Gnmi::TypedValue.new(json_ietf_val: '{"interface":[]}')
              )
            ]
          )
        ]
      )
    end

    before do
      allow(connection).to receive(:stub).and_return(mock_stub)
    end

    it 'sends a GetRequest with the correct path and returns GetResponse' do
      expect(mock_stub).to receive(:get).with(
        an_instance_of(Gnmi::GetRequest),
        metadata: connection.metadata
      ).and_return(mock_response)

      response = connection.get('/interfaces')
      expect(response).to eq(mock_response)
    end

    it 'constructs a GetRequest with JSON_IETF encoding' do
      expect(mock_stub).to receive(:get) do |request, **_kwargs|
        expect(request.encoding).to eq(:JSON_IETF)
        mock_response
      end

      connection.get('/interfaces')
    end

    it 'raises ConnectionError on gRPC failure' do
      expect(mock_stub).to receive(:get).and_raise(
        ::GRPC::Unavailable.new('Connection refused')
      )

      expect { connection.get('/interfaces') }.to raise_error(
        Bolt::Transport::GRPC::ConnectionError, /Connection refused/
      )
    end
  end

  describe '#capabilities' do
    let(:mock_stub) { instance_double(Gnmi::GNMI::Stub) }
    let(:mock_response) do
      Gnmi::CapabilityResponse.new(
        supported_models: [
          Gnmi::ModelData.new(name: 'openconfig-interfaces', organization: 'OpenConfig', version: '2.0.0')
        ],
        supported_encodings: [:JSON_IETF],
        gNMI_version: '0.10.0'
      )
    end

    before do
      allow(connection).to receive(:stub).and_return(mock_stub)
    end

    it 'sends a CapabilityRequest and returns CapabilityResponse' do
      expect(mock_stub).to receive(:capabilities).with(
        an_instance_of(Gnmi::CapabilityRequest),
        metadata: connection.metadata
      ).and_return(mock_response)

      response = connection.capabilities
      expect(response).to eq(mock_response)
      expect(response.gNMI_version).to eq('0.10.0')
    end

    it 'raises ConnectionError on gRPC failure' do
      expect(mock_stub).to receive(:capabilities).and_raise(
        ::GRPC::Unauthenticated.new('Bad credentials')
      )

      expect { connection.capabilities }.to raise_error(
        Bolt::Transport::GRPC::ConnectionError, /Bad credentials/
      )
    end
  end

  describe '#set' do
    let(:mock_stub) { instance_double(Gnmi::GNMI::Stub) }
    let(:mock_response) do
      Gnmi::SetResponse.new(
        timestamp: 1_000_000,
        response: [
          Gnmi::UpdateResult.new(
            path: Gnmi::Path.new(
              elem: [
                Gnmi::PathElem.new(name: 'interfaces'),
                Gnmi::PathElem.new(name: 'interface', key: { 'name' => 'ethernet1/1' }),
                Gnmi::PathElem.new(name: 'config')
              ]
            ),
            op: :UPDATE
          )
        ]
      )
    end

    before do
      allow(connection).to receive(:stub).and_return(mock_stub)
    end

    it 'sends a SetRequest with update operations and returns SetResponse' do
      expect(mock_stub).to receive(:set).with(
        an_instance_of(Gnmi::SetRequest),
        metadata: connection.metadata
      ).and_return(mock_response)

      response = connection.set(
        updates: [{ path: '/interfaces/interface[name=ethernet1/1]/config', val: '{"description":"uplink"}' }]
      )
      expect(response).to eq(mock_response)
      expect(response.response.first.op).to eq(:UPDATE)
    end

    it 'sends a SetRequest with replace operations' do
      replace_response = Gnmi::SetResponse.new(
        timestamp: 1_000_000,
        response: [
          Gnmi::UpdateResult.new(
            path: Gnmi::Path.new(
              elem: [Gnmi::PathElem.new(name: 'system'), Gnmi::PathElem.new(name: 'config')]
            ),
            op: :REPLACE
          )
        ]
      )

      expect(mock_stub).to receive(:set).with(
        an_instance_of(Gnmi::SetRequest),
        metadata: connection.metadata
      ).and_return(replace_response)

      response = connection.set(
        replaces: [{ path: '/system/config', val: '{"hostname":"fw2"}' }]
      )
      expect(response.response.first.op).to eq(:REPLACE)
    end

    it 'sends a SetRequest with delete operations' do
      delete_response = Gnmi::SetResponse.new(
        timestamp: 1_000_000,
        response: [
          Gnmi::UpdateResult.new(
            path: Gnmi::Path.new(
              elem: [
                Gnmi::PathElem.new(name: 'interfaces'),
                Gnmi::PathElem.new(name: 'interface', key: { 'name' => 'ethernet1/3' })
              ]
            ),
            op: :DELETE
          )
        ]
      )

      expect(mock_stub).to receive(:set).with(
        an_instance_of(Gnmi::SetRequest),
        metadata: connection.metadata
      ).and_return(delete_response)

      response = connection.set(
        deletes: ['/interfaces/interface[name=ethernet1/3]']
      )
      expect(response.response.first.op).to eq(:DELETE)
    end

    it 'raises ConnectionError on gRPC failure' do
      expect(mock_stub).to receive(:set).and_raise(
        ::GRPC::PermissionDenied.new('Not authorized')
      )

      expect {
        connection.set(updates: [{ path: '/system/config', val: '{"hostname":"fw2"}' }])
      }.to raise_error(
        Bolt::Transport::GRPC::ConnectionError, /Not authorized/
      )
    end
  end

  describe '#close' do
    it 'clears the cached stub' do
      # Access stub to cache it
      connection.stub
      connection.close
      # After close, a new stub should be created on next access
      expect(connection.instance_variable_get(:@stub)).to be_nil
    end
  end
end
