# frozen_string_literal: true

require 'spec_helper'

$LOAD_PATH.unshift(File.join(__dir__, '..', '..', 'lib', 'bolt', 'transport', 'generated'))
require 'gnmi/gnmi_services_pb'

require 'bolt/transport/grpc'

RSpec.describe Bolt::Transport::GRPC do
  let(:transport_config) do
    instance_double(
      Bolt::Config::Transport::GRPC,
      to_h: {
        'port' => 9339,
        'username' => 'admin',
        'password' => 'secret',
        'tls' => true,
        'skip_verify' => true,
        'timeout' => 10
      }
    )
  end

  let(:target) do
    instance_double(
      'Bolt::Target',
      host: 'firewall1.example.com',
      transport_config: transport_config,
      safe_name: 'firewall1.example.com',
      name: 'firewall1.example.com'
    )
  end

  let(:mock_connection) { instance_double(Bolt::Transport::GRPC::Connection) }

  subject(:transport) { described_class.new }

  before do
    allow(Bolt::Transport::GRPC::Config).to receive(:new).and_return(
      instance_double(Bolt::Transport::GRPC::Config,
                      to_connection_opts: {
                        host: 'firewall1.example.com',
                        port: 9339,
                        username: 'admin',
                        password: 'secret',
                        tls: true,
                        skip_verify: true
                      })
    )
    allow(Bolt::Transport::GRPC::Connection).to receive(:new).and_return(mock_connection)
    allow(mock_connection).to receive(:close)
  end

  describe '#initialize' do
    it 'creates a transport instance inheriting from Bolt::Transport::Base' do
      expect(transport).to be_a(Bolt::Transport::Base)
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

    it 'returns a Bolt::Result with get response data' do
      expect(mock_connection).to receive(:get).with('/interfaces/interface').and_return(get_response)

      result = transport.run_command(target, '/interfaces/interface')
      expect(result).to be_a(Bolt::Result)
      expect(result.value['status']).to eq('success')
      expect(result.value['notifications']).to be_an(Array)
      expect(result.value['notifications'].length).to eq(1)
    end

    it 'returns parsed notification data' do
      expect(mock_connection).to receive(:get).with('/interfaces/interface').and_return(get_response)

      result = transport.run_command(target, '/interfaces/interface')
      updates = result.value['notifications'][0]['updates']
      expect(updates).to be_an(Array)
      expect(updates[0]['val']).to be_a(Hash)
    end

    it 'returns error result on gRPC failure' do
      expect(mock_connection).to receive(:get).and_raise(
        Bolt::Transport::GRPC::ConnectionError.new('gNMI Get failed: Connection refused')
      )

      result = transport.run_command(target, '/interfaces/interface')
      expect(result).to be_a(Bolt::Result)
      expect(result.error_hash).to be_a(Hash)
      expect(result.error_hash['msg']).to match(/Connection refused/)
    end

    it 'handles wildcard paths' do
      expect(mock_connection).to receive(:get).with('/interfaces/interface[name=*]/state').and_return(get_response)

      result = transport.run_command(target, '/interfaces/interface[name=*]/state')
      expect(result.value['status']).to eq('success')
    end
  end

  describe '#run_task' do
    let(:task) { instance_double('Bolt::Task', name: 'grpc::gnmi_get') }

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

        result = transport.run_task(target, task, 'path' => '/system/config')
        expect(result).to be_a(Bolt::Result)
        expect(result.value['status']).to eq('success')
      end

      it 'strips module prefix from task name' do
        task_with_prefix = instance_double('Bolt::Task', name: 'grpc::gnmi_get')
        expect(mock_connection).to receive(:get).with('/system/config').and_return(get_response)

        result = transport.run_task(target, task_with_prefix, 'path' => '/system/config')
        expect(result.value['status']).to eq('success')
      end

      it 'returns error for missing path' do
        result = transport.run_task(target, task, {})
        expect(result).to be_a(Bolt::Result)
        expect(result.value['_error']).to be_a(Hash)
        expect(result.value['_error']['msg']).to match(/path.*required/i)
      end
    end

    context 'gnmi_capabilities task' do
      let(:task) { instance_double('Bolt::Task', name: 'grpc::gnmi_capabilities') }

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

        result = transport.run_task(target, task, {})
        expect(result).to be_a(Bolt::Result)
        expect(result.value['status']).to eq('success')
        expect(result.value['gNMI_version']).to eq('0.10.0')
        expect(result.value['supported_models']).to be_an(Array)
      end
    end

    context 'gnmi_set task' do
      let(:task) { instance_double('Bolt::Task', name: 'grpc::gnmi_set') }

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

        result = transport.run_task(target, task,
                                    'path' => '/interfaces/interface[name=ethernet1/1]/config',
                                    'operation' => 'update',
                                    'val' => '{"description":"uplink"}')
        expect(result).to be_a(Bolt::Result)
        expect(result.value['status']).to eq('success')
        expect(result.value['results']).to be_an(Array)
        expect(result.value['results'][0]['op']).to eq('UPDATE')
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

        result = transport.run_task(target, task,
                                    'path' => '/system/config',
                                    'operation' => 'replace',
                                    'val' => '{"hostname":"fw2"}')
        expect(result.value['status']).to eq('success')
        expect(result.value['results'][0]['op']).to eq('REPLACE')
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

        result = transport.run_task(target, task,
                                    'path' => '/interfaces/interface[name=ethernet1/3]',
                                    'operation' => 'delete')
        expect(result.value['status']).to eq('success')
        expect(result.value['results'][0]['op']).to eq('DELETE')
      end

      it 'returns error for missing path' do
        result = transport.run_task(target, task, 'operation' => 'update', 'val' => '{}')
        expect(result.value['_error']['msg']).to match(/path.*required/i)
      end

      it 'returns error for missing operation' do
        result = transport.run_task(target, task, 'path' => '/system/config')
        expect(result.value['_error']['msg']).to match(/operation.*required/i)
      end

      it 'returns error for invalid operation' do
        result = transport.run_task(target, task, 'path' => '/system/config', 'operation' => 'invalid')
        expect(result.value['_error']['msg']).to match(/unsupported operation/i)
      end
    end

    context 'unknown task' do
      let(:task) { instance_double('Bolt::Task', name: 'grpc::unknown_task') }

      it 'returns a result with error for unsupported tasks' do
        result = transport.run_task(target, task, {})
        expect(result).to be_a(Bolt::Result)
        expect(result.value['_error']['msg']).to match(/unsupported task/i)
      end
    end
  end

  describe '#run_script' do
    it 'raises NotImplementedError' do
      expect {
        transport.run_script(target, '/path/to/script.sh', [])
      }.to raise_error(NotImplementedError, /does not support running scripts/)
    end
  end

  describe '#upload' do
    it 'raises NotImplementedError' do
      expect {
        transport.upload(target, '/local/path', '/remote/path')
      }.to raise_error(NotImplementedError, /does not support file upload/)
    end
  end

  describe '#download' do
    it 'raises NotImplementedError' do
      expect {
        transport.download(target, '/remote/path', '/local/path')
      }.to raise_error(NotImplementedError, /does not support file download/)
    end
  end

  describe '#connected?' do
    it 'returns true when capabilities succeeds' do
      expect(mock_connection).to receive(:capabilities).and_return(
        Gnmi::CapabilityResponse.new(gNMI_version: '0.10.0')
      )

      expect(transport.connected?(target)).to be true
    end

    it 'returns false when capabilities raises' do
      expect(mock_connection).to receive(:capabilities).and_raise(
        Bolt::Transport::GRPC::ConnectionError.new('Connection refused')
      )

      expect(transport.connected?(target)).to be false
    end
  end
end
