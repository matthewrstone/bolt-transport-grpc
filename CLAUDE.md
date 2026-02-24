# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Puppet Bolt gRPC transport plugin enabling Bolt to communicate with network devices (e.g., Palo Alto PAN-OS firewalls) via gNMI (gRPC Network Management Interface) instead of SSH/WinRM.

## Build & Test Commands

```bash
bundle install                               # install dependencies
bundle exec rake proto:compile               # compile .proto files to Ruby stubs (required before running)
bundle exec rspec                            # run all tests (61 total)
bundle exec rspec spec/unit/                 # unit tests only
bundle exec rspec spec/integration/          # integration tests (spins up mock gNMI server)
bundle exec rspec spec/unit/connection_spec.rb  # single test file
bundle exec rspec spec/unit/connection_spec.rb:42  # single test by line number
```

## Architecture

Three-layer design under `lib/bolt/transport/`:

- **`grpc.rb`** — `Bolt::Transport::GRPC`: Top-level transport class. Routes Bolt operations (`run_command`, `run_task`) to the connection layer. Maps task names (`gnmi_get`, `gnmi_set`, `gnmi_capabilities`) to gNMI RPCs. Formats protobuf responses into JSON result hashes with `'status' => 'success'|'failure'`.

- **`grpc/connection.rb`** — `Connection`: Manages the gNMI gRPC stub, credentials, and metadata-based auth. Implements `get`, `set`, `capabilities` methods that build protobuf request objects and call the stub. Parses OpenConfig path strings (e.g., `/interfaces/interface[name=ethernet1/1]/state`) into `Gnmi::Path` protobuf objects. Wraps `GRPC::BadStatus` into `ConnectionError`.

- **`grpc/config.rb`** — `Config`: Validates and normalizes transport options from Bolt inventory. Defaults: port=9339, tls=true, skip_verify=false, timeout=10.

### Proto / Generated Code

- Vendored proto files: `proto/gnmi/gnmi.proto`, `proto/gnmi_ext/gnmi_ext.proto`
- Generated stubs: `lib/bolt/transport/generated/` (gitignored — must compile locally with `rake proto:compile`)
- gnmi.proto imports `gnmi_ext/gnmi_ext.proto` relative to the `proto/` directory
- Generated stubs require `$LOAD_PATH` to include the `generated/` directory (handled in `connection.rb`)

### Bolt Integration

- `tasks/` — Task metadata JSON files (`gnmi_get.json`, `gnmi_set.json`, `gnmi_capabilities.json`)
- `plans/` — Puppet plans (`configure_interfaces.pp`, `audit_config.pp`)
- `inventory.yaml` — Target host definitions with transport config
- Auth: username/password sent as gRPC metadata (not call credentials)

## Key Gotchas

- `Google::Protobuf::Map` does NOT have `empty?` — use `.length == 0` instead
- All responses are plain Ruby hashes with string keys (`'status'`, `'error'`, etc.)
- Integration tests start a real gRPC server on a random port (50051 + rand(1000)) — no external services needed
