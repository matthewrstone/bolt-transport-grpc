# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Puppet Bolt gRPC transport plugin. Enables Bolt to communicate with remote targets (e.g., network devices exposing gNMI/OpenConfig) via gRPC instead of the default SSH/WinRM transports.

## Architecture

- **`grpc.rb`** — Single transport class `Bolt::Transport::GRPC` inheriting from `Bolt::Transport`. Implements the Bolt transport interface: `initialize`, `run_task`, `run_command`, `upload_file`, `download_file`. Currently stub implementations.
- **`bolt-project.yaml`** — Bolt project metadata (project name: `grpc`).
- **`inventory.yaml`** — Bolt inventory template for defining target hosts and transport config.

## Dependencies

- Ruby with the `bolt` gem (provides `Bolt::Transport` base class)
- gRPC Ruby gems (`grpc`, `google-protobuf`) will be needed for implementation
- No `Gemfile` exists yet; dependencies are implicit

## Build & Run

No build step. This is a Ruby Bolt project:

```bash
# Run a Bolt command using this transport
bolt command run 'show version' --targets <host> --transport grpc

# Run a Bolt task
bolt task run <task_name> --targets <host> --transport grpc
```

## Testing

No test framework is configured yet. When adding tests, use RSpec (standard for Bolt plugins):

```bash
bundle exec rspec
```
