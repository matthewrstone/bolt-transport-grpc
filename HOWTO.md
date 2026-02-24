# HOWTO: Connect to a Palo Alto PAN-OS Device via gNMI

This transport plugin lets Puppet Bolt query Palo Alto firewalls over gNMI (gRPC Network Management Interface) to read OpenConfig telemetry and configuration data.

## Prerequisites

- Ruby 3.1+
- Bundler
- A PAN-OS device with gNMI enabled (PAN-OS 10.0+)

### PAN-OS device setup

gNMI must be enabled on the firewall. In the PAN-OS web UI:

1. Go to **Device > Setup > Management > Management Interface Settings**
2. Enable **gNMI** on the management interface
3. The default gNMI port is **9339**
4. Ensure the management interface is reachable from your Bolt host

## Installation

```bash
git clone <this-repo>
cd bolt-transport-grpc
bundle install
bundle exec rake proto:compile
```

The `proto:compile` step generates the Ruby gRPC stubs from the vendored `.proto` files into `lib/bolt/transport/generated/`. These are gitignored and must be compiled locally.

The project is packaged as a path gem (`bolt_transport_grpc`) that automatically registers the `grpc` transport with Bolt when loaded via Bundler. The `Gemfile` references `gem 'bolt_transport_grpc', path: '.'`, which triggers the registration at require time.

## Configuration

### inventory.yaml

Define your PAN-OS targets in `inventory.yaml`:

```yaml
groups:
  - name: panos
    targets:
      - uri: firewall1.example.com
      - uri: firewall2.example.com
    config:
      transport: grpc
      grpc:
        port: 9339
        username: admin
        password: your-password-here
        tls: true
        skip_verify: true
```

### Config options

| Option | Default | Description |
|---|---|---|
| `port` | `9339` | gNMI port on the target device |
| `username` | — | PAN-OS admin username |
| `password` | — | PAN-OS admin password |
| `tls` | `true` | Use TLS for the gRPC connection |
| `skip_verify` | `false` | Skip TLS certificate verification (use for self-signed certs) |
| `timeout` | `10` | Connection timeout in seconds |

Most PAN-OS devices use self-signed certificates, so `skip_verify: true` is typical for lab and development environments.

## Usage

### Query OpenConfig paths with `run_command`

The `run_command` interface interprets the command string as an OpenConfig path and performs a gNMI Get request.

**Get all interfaces:**

```bash
bolt command run '/interfaces/interface' --targets panos --transport grpc
```

**Get a specific interface:**

```bash
bolt command run '/interfaces/interface[name=ethernet1/1]/state' --targets panos --transport grpc
```

**Get system info:**

```bash
bolt command run '/system/config' --targets panos --transport grpc
```

**Wildcard query (all interface states):**

```bash
bolt command run '/interfaces/interface[name=*]/state' --targets panos --transport grpc
```

### Run tasks

Task names use the `grpc::` module prefix when invoked through Bolt.

#### grpc::gnmi_get

Perform a gNMI Get with an explicit path parameter:

```bash
bolt task run grpc::gnmi_get path='/interfaces/interface' --targets panos
```

#### grpc::gnmi_set

Perform a gNMI Set (update, replace, or delete):

```bash
# Update a config value
bolt task run grpc::gnmi_set \
  path='/interfaces/interface[name=ethernet1/1]/config' \
  operation=update \
  val='{"description":"uplink"}' \
  --targets panos

# Replace an entire config subtree
bolt task run grpc::gnmi_set \
  path='/system/config' \
  operation=replace \
  val='{"hostname":"fw2","domain-name":"lab.example.com"}' \
  --targets panos

# Delete a config path
bolt task run grpc::gnmi_set \
  path='/interfaces/interface[name=ethernet1/3]' \
  operation=delete \
  --targets panos
```

#### grpc::gnmi_capabilities

Query the device for its supported OpenConfig models and gNMI version:

```bash
bolt task run grpc::gnmi_capabilities --targets panos
```

Example output:

```json
{
  "status": "success",
  "gNMI_version": "0.10.0",
  "supported_models": [
    {
      "name": "openconfig-interfaces",
      "organization": "OpenConfig",
      "version": "2.0.0"
    }
  ],
  "supported_encodings": ["JSON_IETF"]
}
```

This is useful for discovering which OpenConfig models the firewall supports before querying specific paths.

### Run plans

#### grpc::audit_config

Audit configuration across targets:

```bash
bolt plan run grpc::audit_config --targets panos paths='["/system/config"]'
```

#### grpc::configure_interfaces

Configure interfaces on targets:

```bash
bolt plan run grpc::configure_interfaces --targets panos
```

## OpenConfig path reference

PAN-OS exposes a subset of the OpenConfig models. Common paths:

| Path | Description |
|---|---|
| `/interfaces/interface` | All interfaces |
| `/interfaces/interface[name=ethernet1/1]/state` | Single interface state (oper-status, counters) |
| `/network-instances/network-instance[name=default]/protocols/protocol` | Routing protocols |
| `/system/config` | System hostname, domain |
| `/system/state` | System uptime, version |

Consult your PAN-OS version's OpenConfig support documentation for the full list of available paths.

## Response format

All responses are returned as JSON with a `status` field:

**Success:**

```json
{
  "status": "success",
  "notifications": [
    {
      "timestamp": 1700000000000000000,
      "updates": [
        {
          "path": "/interfaces/interface",
          "val": {
            "openconfig-interfaces:interfaces": {
              "interface": [
                {
                  "name": "ethernet1/1",
                  "state": { "oper-status": "UP" }
                }
              ]
            }
          }
        }
      ]
    }
  ]
}
```

**Failure:**

When run through Bolt, errors are wrapped in `Bolt::Result` with the `_error` key:

```json
{
  "_error": {
    "kind": "puppetlabs.tasks/exception-error",
    "msg": "gNMI Get failed: 14:Connection refused",
    "details": {}
  }
}
```

## Troubleshooting

**"Connection refused"** — gNMI is not enabled on the device, the port is wrong, or a firewall is blocking access. Verify the management interface has gNMI enabled and port 9339 is reachable.

**"Bad credentials" / "Unauthenticated"** — The username/password in inventory.yaml is incorrect. gNMI uses the same admin credentials as the PAN-OS web UI.

**"TLS handshake failed"** — If using `tls: true` without `skip_verify: true`, the device's certificate must be trusted by your system's CA store. For self-signed certs, set `skip_verify: true`.

**"Path not found"** — The OpenConfig path is not supported by this PAN-OS version. Run `gnmi_capabilities` to see which models are available.

## Running tests

```bash
bundle exec rspec                        # all tests
bundle exec rspec spec/unit/             # unit tests only
bundle exec rspec spec/integration/      # integration tests (mock server)
```
