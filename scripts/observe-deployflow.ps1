[CmdletBinding()]
param(
  [ValidateRange(1,65535)][int]$Port = 18080,
  [ValidateRange(30,900)][int]$TimeoutSeconds = 180,
  [switch]$WatchIncident
)

. "$PSScriptRoot/common.ps1"

# Observe the selected instance only. DeployFlow remains under its operator's control.
$address = "host.docker.internal:$Port"
$health = "http://$address/health"
$probe = 'job="external-http",service="deployflow",instance="' + $health + '"'
$native = 'job="external-app-metrics",service="deployflow",instance="' + $address + '"'
$alert = 'alertname="ExternalTargetDown",service="deployflow",instance="' + $health + '"'

function Get-OneSample([string]$Expression) {
  $rows = @(Get-PrometheusQuery -Query $Expression)
  if ($rows.Count -ne 1) { throw "Expected one series for $Expression, got $($rows.Count)." }
  return [string]$rows[0].value[1]
}

function Get-DeployFlowSignals {
  [ordered]@{
    observed_utc = [DateTimeOffset]::UtcNow.ToString('o')
    exporter_up = Get-OneSample "up{$probe}"
    probe_success = Get-OneSample "probe_success{$probe}"
    http_status = Get-OneSample "probe_http_status_code{$probe}"
    metrics_up = Get-OneSample "up{$native}"
  }
}

function Test-DeployFlowReady {
  $state = Get-DeployFlowSignals
  if ($state.exporter_up -ne '1' -or $state.probe_success -ne '1' -or
      $state.http_status -ne '200' -or $state.metrics_up -ne '1') { return $false }
  $counter = 'deployflow_http_requests_total{' + $native + ',route="/health",method="GET",status="200"}'
  $histogram = 'deployflow_http_request_duration_seconds_count{' + $native + ',route="/health",method="GET"}'
  return ([double](Get-OneSample $counter) -gt 0 -and [double](Get-OneSample $histogram) -gt 0)
}

function Get-DownNotification {
  $alerts = Invoke-JsonRequest -Uri 'http://127.0.0.1:9093/api/v2/alerts'
  $alerts | Where-Object {
    $_ -and $_.labels.alertname -eq 'ExternalTargetDown' -and
    $_.labels.service -eq 'deployflow' -and $_.labels.instance -eq $health
  }
}

function Test-Recovered {
  if (-not (Test-DeployFlowReady)) { return $false }
  return (@(Get-PrometheusQuery "ALERTS{$alert}").Count -eq 0 -and
          @(Get-DownNotification).Count -eq 0)
}

Wait-ForCondition -Description 'healthy DeployFlow probe and native metrics' -TimeoutSeconds $TimeoutSeconds -Condition { Test-Recovered }
Write-Output "Healthy: $health, HTTP 200, counters and histogram collected."
if (-not $WatchIncident) { return }

$stamp = [DateTimeOffset]::UtcNow.ToString('yyyyMMdd-HHmmss-fff')
$directory = Join-Path $script:RepositoryRoot "artifacts/incidents/deployflow-$stamp"
New-Item -ItemType Directory -Path $directory -ErrorAction Stop | Out-Null
$summary = [ordered]@{ verified = $false; target = $health; baseline = Get-DeployFlowSignals }
Write-Output "Evidence: $directory"
try {
  Write-Output 'Ready for a controlled outage of the disposable DeployFlow instance.'
  Wait-ForCondition -Description 'failed health probe with exporter still reachable' -TimeoutSeconds $TimeoutSeconds -Condition {
    (Get-OneSample "up{$probe}") -eq '1' -and (Get-OneSample "probe_success{$probe}") -eq '0'
  }
  $summary.first_failed_probe = Get-DeployFlowSignals
  Wait-ForCondition -Description 'ExternalTargetDown firing' -TimeoutSeconds $TimeoutSeconds -Condition {
    @(Get-PrometheusQuery ('ALERTS{' + $alert + ',alertstate="firing"}')).Count -eq 1
  }
  $summary.firing = Get-DeployFlowSignals
  Wait-ForCondition -Description 'Alertmanager receipt' -TimeoutSeconds 60 -Condition {
    @(Get-DownNotification | Where-Object { $_.status.state -eq 'active' }).Count -eq 1
  }
  $notification = Get-DownNotification | Where-Object { $_.status.state -eq 'active' }
  if (-not $notification) { throw 'Alert disappeared before evidence capture.' }
  $notification | ConvertTo-Json -Depth 10 | Set-Content -Encoding utf8 (Join-Path $directory 'alertmanager.json')
  $summary.received_utc = [DateTimeOffset]::UtcNow.ToString('o')
  Write-Output 'Alertmanager received ExternalTargetDown. Restore DeployFlow now.'
  Wait-ForCondition -Description 'recovery and alert clearance in both systems' -TimeoutSeconds $TimeoutSeconds -Condition { Test-Recovered }
  $summary.recovered = Get-DeployFlowSignals
  $summary.verified = $true
  Write-Output 'Verified recovery: HTTP 200, native metrics, no active target-down alert.'
} finally {
  $summary | ConvertTo-Json -Depth 8 | Set-Content -Encoding utf8 (Join-Path $directory 'summary.json')
}
