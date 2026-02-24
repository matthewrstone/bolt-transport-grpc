# frozen_string_literal: true

require 'spec_helper'

$LOAD_PATH.unshift(File.join(__dir__, '..', '..', 'lib', 'bolt', 'transport', 'generated'))
require 'gnmi/gnmi_services_pb'

require 'bolt/transport/grpc'

# Mock gNMI server implementation for integration testing
class MockGNMIServer < Gnmi::GNMI::Service
  def capabilities(_request, _call)
    Gnmi::CapabilityResponse.new(
      supported_models: [
        Gnmi::ModelData.new(
          name: 'openconfig-interfaces',
          organization: 'OpenConfig',
          version: '2.0.0'
        ),
        Gnmi::ModelData.new(
          name: 'openconfig-system',
          organization: 'OpenConfig',
          version: '0.9.0'
        )
      ],
      supported_encodings: [:JSON_IETF, :JSON],
      gNMI_version: '0.10.0'
    )
  end

  def get(request, _call)
    path_str = request.path.first&.elem&.map(&:name)&.join('/') || ''

    updates = case path_str
              when /interfaces/
                [
                  Gnmi::Update.new(
                    path: request.path.first,
                    val: Gnmi::TypedValue.new(
                      json_ietf_val: JSON.generate(
                        'openconfig-interfaces:interfaces' => {
                          'interface' => [
                            { 'name' => 'ethernet1/1', 'state' => { 'oper-status' => 'UP', 'admin-status' => 'UP' } },
                            { 'name' => 'ethernet1/2', 'state' => { 'oper-status' => 'DOWN', 'admin-status' => 'DOWN' } }
                          ]
                        }
                      )
                    )
                  )
                ]
              when /system/
                [
                  Gnmi::Update.new(
                    path: request.path.first,
                    val: Gnmi::TypedValue.new(
                      json_ietf_val: JSON.generate(
                        'openconfig-system:system' => {
                          'config' => { 'hostname' => 'pa-fw1', 'domain-name' => 'example.com' }
                        }
                      )
                    )
                  )
                ]
              else
                raise ::GRPC::NotFound.new("Path not found: /#{path_str}")
              end

    Gnmi::GetResponse.new(
      notification: [
        Gnmi::Notification.new(
          timestamp: (Time.now.to_f * 1_000_000_000).to_i,
          update: updates
        )
      ]
    )
  end

  def set(request, _call)
    results = []

    request.delete.each do |path|
      results << Gnmi::UpdateResult.new(path: path, op: :DELETE)
    end

    request.replace.each do |update|
      results << Gnmi::UpdateResult.new(path: update.path, op: :REPLACE)
    end

    request.update.each do |update|
      results << Gnmi::UpdateResult.new(path: update.path, op: :UPDATE)
    end

    Gnmi::SetResponse.new(
      timestamp: (Time.now.to_f * 1_000_000_000).to_i,
      response: results
    )
  end
end

RSpec.describe 'gNMI Integration', :integration do
  let(:port) { 50_051 + rand(1000) }
  let(:server) { GRPC::RpcServer.new }
  let(:server_thread) { nil }

  before do
    server.add_http2_port("0.0.0.0:#{port}", :this_port_is_insecure)
    server.handle(MockGNMIServer.new)
    @server_thread = Thread.new { server.run }
    server.wait_till_running
  end

  after do
    server.stop
    @server_thread&.join(5)
  end

  let(:transport) do
    Bolt::Transport::GRPC.new(
      'host' => '127.0.0.1',
      'port' => port,
      'username' => 'admin',
      'password' => 'admin',
      'tls' => false
    )
  end

  describe 'run_command (gNMI Get)' do
    it 'retrieves interface data from the mock server' do
      result = transport.run_command('/interfaces/interface')

      expect(result['status']).to eq('success')
      expect(result['notifications']).to be_an(Array)
      expect(result['notifications'].length).to eq(1)

      updates = result['notifications'][0]['updates']
      expect(updates.length).to eq(1)

      val = updates[0]['val']
      interfaces = val['openconfig-interfaces:interfaces']['interface']
      expect(interfaces.length).to eq(2)
      expect(interfaces[0]['name']).to eq('ethernet1/1')
      expect(interfaces[0]['state']['oper-status']).to eq('UP')
    end

    it 'retrieves system data from the mock server' do
      result = transport.run_command('/system/config')

      expect(result['status']).to eq('success')
      updates = result['notifications'][0]['updates']
      val = updates[0]['val']
      expect(val['openconfig-system:system']['config']['hostname']).to eq('pa-fw1')
    end

    it 'returns an error for unknown paths' do
      result = transport.run_command('/unknown/path')

      expect(result['status']).to eq('failure')
      expect(result['error']).to match(/not found/i)
    end
  end

  describe 'run_task gnmi_capabilities' do
    it 'retrieves capabilities from the mock server' do
      result = transport.run_task('gnmi_capabilities', {})

      expect(result['status']).to eq('success')
      expect(result['gNMI_version']).to eq('0.10.0')
      expect(result['supported_models'].length).to eq(2)
      expect(result['supported_models'][0]['name']).to eq('openconfig-interfaces')
    end
  end

  describe 'run_task gnmi_get' do
    it 'retrieves data via the get task' do
      result = transport.run_task('gnmi_get', 'path' => '/interfaces/interface')

      expect(result['status']).to eq('success')
      expect(result['notifications']).to be_an(Array)
    end
  end

  describe 'run_task gnmi_set' do
    it 'applies an update operation via the mock server' do
      result = transport.run_task('gnmi_set',
                                  'path' => '/interfaces/interface[name=ethernet1/1]/config',
                                  'operation' => 'update',
                                  'val' => '{"description":"uplink"}')

      expect(result['status']).to eq('success')
      expect(result['timestamp']).to be_a(Integer)
      expect(result['results']).to be_an(Array)
      expect(result['results'].length).to eq(1)
      expect(result['results'][0]['op']).to eq('UPDATE')
      expect(result['results'][0]['path']).to include('ethernet1/1')
    end

    it 'applies a delete operation via the mock server' do
      result = transport.run_task('gnmi_set',
                                  'path' => '/interfaces/interface[name=ethernet1/3]',
                                  'operation' => 'delete')

      expect(result['status']).to eq('success')
      expect(result['results'][0]['op']).to eq('DELETE')
    end

    it 'applies a replace operation via the mock server' do
      result = transport.run_task('gnmi_set',
                                  'path' => '/system/config',
                                  'operation' => 'replace',
                                  'val' => '{"hostname":"fw2","domain-name":"lab.example.com"}')

      expect(result['status']).to eq('success')
      expect(result['results'][0]['op']).to eq('REPLACE')
      expect(result['results'][0]['path']).to include('system')
    end
  end
end
