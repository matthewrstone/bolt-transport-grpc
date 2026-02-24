# @summary Discover gNMI schema, diff interface config, and optionally apply changes
#
# Connects to a PAN-OS device via gNMI, discovers supported OpenConfig models,
# pulls current interface configuration, compares against a desired state, and
# optionally applies changes via gNMI Set.
#
# @param targets The targets to configure
# @param desired_interfaces Hash of interface name to desired config
# @param noop Dry-run mode — report diff without applying changes (default: true)
plan grpc::configure_interfaces (
  TargetSpec $targets,
  Hash       $desired_interfaces,
  Boolean    $noop = true,
) {
  # Step 1: Discover capabilities and validate OpenConfig interface model support
  $cap_result = run_task('gnmi_capabilities', $targets)

  $cap_result.each |$result| {
    $models = $result['supported_models'].map |$m| { $m['name'] }
    unless 'openconfig-interfaces' in $models {
      fail_plan("Target ${result.target} does not support openconfig-interfaces model. Supported: ${models}")
    }
    out::message("Target ${result.target}: gNMI ${result['gNMI_version']}, openconfig-interfaces supported")
  }

  # Step 2: Pull current interface configuration
  $get_result = run_task('gnmi_get', $targets, 'path' => '/interfaces/interface')

  # Step 3: Build diff between current and desired state
  $changes = $get_result.map |$result| {
    $notifications = $result['notifications']
    $current_val = $notifications[0]['updates'][0]['val']

    # Extract current interfaces into a lookup by name
    $current_interfaces = $current_val.dig('openconfig-interfaces:interfaces', 'interface')

    $current_by_name = if $current_interfaces =~ Array {
      $current_interfaces.reduce({}) |$memo, $iface| {
        $memo + { $iface['name'] => $iface }
      }
    } else {
      {}
    }

    # Compare each desired interface against current state
    $diffs = $desired_interfaces.map |$iface_name, $desired_config| {
      $current = $current_by_name.dig($iface_name, 'config')

      if $current == undef {
        { 'interface' => $iface_name, 'action' => 'create', 'desired' => $desired_config }
      } else {
        $changed_keys = $desired_config.filter |$key, $val| {
          $current[$key] != $val
        }
        if $changed_keys.length > 0 {
          { 'interface' => $iface_name, 'action' => 'update', 'current' => $current, 'desired' => $desired_config, 'changed' => $changed_keys }
        } else {
          { 'interface' => $iface_name, 'action' => 'unchanged' }
        }
      }
    }

    { 'target' => $result.target.name, 'diffs' => $diffs }
  }

  # Step 4: Report the diff
  $changes.each |$change| {
    out::message("--- Diff for ${change['target']} ---")
    $change['diffs'].each |$d| {
      case $d['action'] {
        'unchanged': {
          out::message("  ${d['interface']}: no changes needed")
        }
        'create': {
          out::message("  ${d['interface']}: CREATE with config ${d['desired']}")
        }
        'update': {
          out::message("  ${d['interface']}: UPDATE changed keys: ${d['changed']}")
        }
      }
    }
  }

  # Step 5: Apply changes if not in noop mode
  if $noop {
    out::message('Noop mode: no changes applied. Set noop=false to apply.')
    return $changes
  }

  $apply_results = $changes.map |$change| {
    $target = $change['target']
    $results = $change['diffs'].filter |$d| {
      $d['action'] != 'unchanged'
    }.map |$d| {
      $path = "/interfaces/interface[name=${d['interface']}]/config"
      $val = $d['desired'].stdlib::to_json

      $set_result = run_task('gnmi_set', $target,
        'path'      => $path,
        'operation' => 'update',
        'val'       => $val,
      )
      { 'interface' => $d['interface'], 'result' => $set_result.first.value }
    }
    { 'target' => $target, 'applied' => $results }
  }

  out::message('Changes applied successfully.')
  return $apply_results
}
