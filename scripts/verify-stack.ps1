[CmdletBinding()]
param([int]$StartupTimeoutSeconds = 120)

. "$PSScriptRoot/common.ps1"
Assert-DockerEngine

$endpoints = [ordered]@{
  'sample service' = 'http://127.0.0.1:8080/health'
  'Prometheus' = 'http://127.0.0.1:9090/-/ready'
  'Alertmanager' = 'http://127.0.0.1:9093/-/ready'
  'Grafana' = 'http://127.0.0.1:3000/api/health'
}

foreach ($entry in $endpoints.GetEnumerator()) {
  Wait-ForCondition -Description "$($entry.Key) readiness" -TimeoutSeconds $StartupTimeoutSeconds -Condition {
    $response = Invoke-WebRequest -Uri $entry.Value -TimeoutSec 5 -UseBasicParsing
    $response.StatusCode -eq 200
  }
  Write-Output "Ready: $($entry.Key)"
}

Wait-ForCondition -Description 'provisioned DeployFlow dashboard' -TimeoutSeconds $StartupTimeoutSeconds -Condition {
  $dashboard = Invoke-JsonRequest -Uri 'http://127.0.0.1:3000/api/dashboards/uid/opsguard-deployflow'
  $dashboard.dashboard.uid -eq 'opsguard-deployflow' -and $dashboard.dashboard.panels.Count -gt 0
}
Write-Output 'Grafana: DeployFlow dashboard provisioned (target optional)'

Wait-ForCondition -Description 'all Prometheus scrape targets' -TimeoutSeconds $StartupTimeoutSeconds -Condition {
  $targets = Invoke-JsonRequest -Uri 'http://127.0.0.1:9090/api/v1/targets'
  $requiredJobs = @('prometheus', 'sample-service', 'cadvisor', 'blackbox-exporter')
  foreach ($job in $requiredJobs) {
    $matching = @($targets.data.activeTargets | Where-Object { $_.labels.job -eq $job -and $_.health -eq 'up' })
    if ($matching.Count -eq 0) { return $false }
  }
  return $true
}
Write-Output 'Prometheus targets up: prometheus, sample-service, cadvisor, blackbox-exporter'

Wait-ForCondition -Description 'sample service traffic metrics' -TimeoutSeconds 30 -Condition {
  @(Get-PrometheusQuery -Query 'sum(rate(opsguard_http_requests_total{route="/api/orders"}[1m]))').Count -gt 0
}
Write-Output 'Application request metrics: present'

Wait-ForCondition -Description 'cAdvisor container metrics' -TimeoutSeconds 30 -Condition {
  @(Get-PrometheusQuery -Query 'count(container_memory_working_set_bytes)').Count -gt 0
}
Write-Output 'Container metrics: present'
Write-Output 'Stack verification passed.'
