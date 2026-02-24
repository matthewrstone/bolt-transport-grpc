# frozen_string_literal: true

require 'spec_helper'

$LOAD_PATH.unshift(File.join(__dir__, '..', '..', 'lib', 'bolt', 'transport', 'generated'))
require 'gnmi/gnmi_services_pb'

require 'bolt/transport/grpc'

RSpec.describe Bolt::Transport::GRPC do
  let(:config_options) do
    {
      'host' => 'firewall1.example.com',
      'port' => 9339,
      'username' => 'admin',
      'password' => 'secret',
      'tls' => true,
      'skip_verify' => true
    }
  end

  let(:mock_connection) { instance_double(Bolt::Transport::GRPC::Connection) }

  subject(:transport) { described_class.new(config_options) }

  before do
    allow(Bolt::Transport::GRPC::Connection).to receive(:new).and_return(mock_connection)
  end

  describe '#initialize' do
    it 'creates a Config from the options hash' do
      t = described_class.new(config_options)
      expect(t.config).to be_a(Bolt::Transport::GRPC::Config)
      expect(t.config.host).to eq('firewall1.example.com')
    end

    it 'creates a Connection from the config' do
      expect(Bolt::Transport::GRPC::Connection).to receive(:new).with(
        host: 'firewall1.example.com',
        port: 9339,
        username: 'admin',
        password: 'secret',
        tls: true,
        skip_verify: true
      ).and_return(mock_connection)

      described_class.new(config_options)
    end
  end

  describe '#run_command' do
    let(:get_response) do
      Gnmi::GetResponse.new(
        notification: [
          Gnmi::Notification.new(
            timestamp: 1_000_000,
            update: [
              Gnmi::Update.new(
                path: Gnmi::Path.new(
                  elem: [
                    Gnmi::PathElem.new(name: 'interfaces'),
                    Gnmi::PathElem.new(name: 'interface')
                  ]
                ),
                val: Gnmi::TypedValue.new(
                  json_ietf_val: '{"name":"ethernet1/1","state":{"oper-status":"UP"}}'
                )
              )
            ]
          )
        ]
      )
    end

    it 'calls connection.get with the command as a path' do
      expect(mock_connection).to receive(:get).with('/interfaces/interface').and_return(get_response)

      result = transport.run_command('/interfaces/interface')
      expect(result).to be_a(Hash)
      expect(result['status']).to eq('success')
    end

    it 'returns parsed notification data in the result' do
      expect(mock_connection).to receive(:get).with('/interfaces/interface').and_return(get_response)

      result = transport.run_command('/interfaces/interface')
      expect(result['notifications']).to be_an(Array)
      expect(result['notifications'].length).to eq(1)
      expect(result['notifications'][0]['updates']).to be_an(Array)
    end

    it 'returns error result on gRPC failure' do
      expect(mock_connection).to receive(:get).and_raise(
        Bolt::Transport::GRPC::ConnectionError.new('gNMI Get failed: Connection refused')
      )

      result = transport.run_command('/interfaces/interface')
      expect(result['status']).to eq('failure')
      expect(result['error']).to match(/Connection refused/)
    end

    it 'handles wildcard paths' do
      expect(mock_connection).to receive(:get).with('/interfaces/interface[name=*]/state').and_return(get_response)

      result = transport.run_command('/interfaces/interface[name=*]/state')
      expect(result['status']).to eq('success')
    end
  end

  describe '#run_task' do
    context 'gnmi_get task' do
      let(:get_response) do
        Gnmi::GetResponse.new(
          notification: [
            Gnmi::Notification.new(
              timestamp: 1_000_000,
              update: [
                Gnmi::Update.new(
                  path: Gnmi::Path.new(
                    elem: [Gnmi::PathElem.new(name: 'system')]
                  ),
                  val: Gnmi::TypedValue.new(json_ietf_val: '{"hostname":"fw1"}')
                )
              ]
            )
          ]
        )
      end

      it 'dispatches to connection.get with the path argument' do
        expect(mock_connection).to receive(:get).with('/system/config').and_return(get_response)

        result = transport.run_task('gnmi_get', 'path' => '/system/config')
        expect(result['status']).to eq('success')
      end

      it 'requires a path argument' do
        result = transport.run_task('gnmi_get', {})
        expect(result['status']).to eq('failure')
        expect(result['error']).to match(/path.*required/i)
      end
    end

    context 'gnmi_capabilities task' do
      let(:capabilities_response) do
        Gnmi::CapabilityResponse.new(
          supported_models: [
            Gnmi::ModelData.new(name: 'openconfig-interfaces', organization: 'OpenConfig', version: '2.0.0')
          ],
          supported_encodings: [:JSON_IETF],
          gNMI_version: '0.10.0'
        )
      end

      it 'dispatches to connection.capabilities' do
        expect(mock_connection).to receive(:capabilities).and_return(capabilities_response)

        result = transport.run_task('gnmi_capabilities', {})
        expect(result['status']).to eq('success')
        expect(result['gNMI_version']).to eq('0.10.0')
        expect(result['supported_models']).to be_an(Array)
      end
    end

    context 'gnmi_set task' do
      let(:set_response) do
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

      it 'dispatches update operation to connection.set' do
        expect(mock_connection).to receive(:set).with(
          updates: [{ path: '/interfaces/interface[name=ethernet1/1]/config', val: '{"description":"uplink"}' }]
        ).and_return(set_response)

        result = transport.run_task('gnmi_set',
                                    'path' => '/interfaces/interface[name=ethernet1/1]/config',
                                    'operation' => 'update',
                                    'val' => '{"description":"uplink"}')
        expect(result['status']).to eq('success')
        expect(result['results']).to be_an(Array)
        expect(result['results'][0]['op']).to eq('UPDATE')
      end

      it 'dispatches replace operation to connection.set' do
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

        expect(mock_connection).to receive(:set).with(
          replaces: [{ path: '/system/config', val: '{"hostname":"fw2"}' }]
        ).and_return(replace_response)

        result = transport.run_task('gnmi_set',
                                    'path' => '/system/config',
                                    'operation' => 'replace',
                                    'val' => '{"hostname":"fw2"}')
        expect(result['status']).to eq('success')
        expect(result['results'][0]['op']).to eq('REPLACE')
      end

      it 'dispatches delete operation to connection.set' do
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

        expect(mock_connection).to receive(:set).with(
          deletes: ['/interfaces/interface[name=ethernet1/3]']
        ).and_return(delete_response)

        result = transport.run_task('gnmi_set',
                                    'path' => '/interfaces/interface[name=ethernet1/3]',
                                    'operation' => 'delete')
        expect(result['status']).to eq('success')
        expect(result['results'][0]['op']).to eq('DELETE')
      end

      it 'returns error for missing path' do
        result = transport.run_task('gnmi_set', 'operation' => 'update', 'val' => '{}')
        expect(result['status']).to eq('failure')
        expect(result['error']).to match(/path.*required/i)
      end

      it 'returns error for missing operation' do
        result = transport.run_task('gnmi_set', 'path' => '/system/config')
        expect(result['status']).to eq('failure')
        expect(result['error']).to match(/operation.*required/i)
      end

      it 'returns error for invalid operation' do
        result = transport.run_task('gnmi_set', 'path' => '/system/config', 'operation' => 'invalid')
        expect(result['status']).to eq('failure')
        expect(result['error']).to match(/unsupported operation/i)
      end
    end

    context 'unknown task' do
      it 'returns an error for unsupported tasks' do
        result = transport.run_task('unknown_task', {})
        expect(result['status']).to eq('failure')
        expect(result['error']).to match(/unsupported task/i)
      end
    end
  end

  describe '#upload_file' do
    it 'returns an error (not supported)' do
      result = transport.upload_file('/local/path', '/remote/path')
      expect(result['status']).to eq('failure')
      expect(result['error']).to match(/not supported/i)
    end
  end

  describe '#download_file' do
    it 'returns an error (not supported)' do
      result = transport.download_file('/remote/path', '/local/path')
      expect(result['status']).to eq('failure')
      expect(result['error']).to match(/not supported/i)
    end
  end
end
