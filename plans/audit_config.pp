# @summary Audit device configuration by querying multiple OpenConfig paths
#
# Connects to targets via gNMI, pulls capabilities, then retrieves configuration
# for each specified path and returns a structured report.
#
# @param targets The targets to audit
# @param paths Array of OpenConfig path strings to query
plan grpc::audit_config (
  TargetSpec    $targets,
  Array[String] $paths,
) {
  # Step 1: Pull capabilities
  $cap_result = run_task('gnmi_capabilities', $targets)

  $capabilities = $cap_result.map |$result| {
    {
      'target'              => $result.target.name,
      'gNMI_version'        => $result['gNMI_version'],
      'supported_models'    => $result['supported_models'].map |$m| { $m['name'] },
      'supported_encodings' => $result['supported_encodings'],
    }
  }

  out::message('=== Device Capabilities ===')
  $capabilities.each |$cap| {
    out::message("Target ${cap['target']}: gNMI ${cap['gNMI_version']}, ${cap['supported_models'].length} models")
  }

  # Step 2: Query each path
  $report = $paths.map |$path| {
    out::message("Querying: ${path}")
    $get_result = run_task('gnmi_get', $targets, 'path' => $path)

    $path_results = $get_result.map |$result| {
      if $result['status'] == 'success' {
        {
          'target' => $result.target.name,
          'path'   => $path,
          'status' => 'success',
          'data'   => $result['notifications'],
        }
      } else {
        {
          'target' => $result.target.name,
          'path'   => $path,
          'status' => 'failure',
          'error'  => $result['error'],
        }
      }
    }

    { 'path' => $path, 'results' => $path_results }
  }

  # Step 3: Return structured report
  out::message('=== Audit Complete ===')
  return {
    'capabilities' => $capabilities,
    'queries'      => $report,
  }
}
