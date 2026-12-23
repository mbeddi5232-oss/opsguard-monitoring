[CmdletBinding()]
param([ValidateRange(90,600)][int]$TimeoutSeconds = 180)

. "$PSScriptRoot/common.ps1"

# Only the local DeployFlow scrape path may change. Leave the HTTP probe alone.
$target = Join-Path $script:RepositoryRoot 'monitoring/prometheus/targets/deployflow-metrics.json'
$api = 'host.docker.internal:18080'
$probe = 'job="external-http",service="deployflow",instance="http://host.docker.internal:18080/health"'
$native = 'job="external-app-metrics",service="deployflow",instance="host.docker.internal:18080"'
$warning = 'alertname="DeployFlowMetricsMissing",service="deployflow",instance="host.docker.internal:18080"'
$down = 'alertname="ExternalTargetDown",service="deployflow",instance="http://host.docker.internal:18080/health"'
$badPath = '/metrics-drill-missing'

function Test-Sample([string]$Query, [string]$Expected) {
  $data = @(Get-PrometheusQuery $Query)
  return ($data.Count -eq 1 -and $data[0].value[1] -eq $Expected)
}

function Test-Health {
  return ((Test-Sample "probe_success{$probe}" '1') -and
          (Test-Sample "probe_http_status_code{$probe}" '200') -and
          (Test-Sample "up{$probe}" '1') -and
          (@(Get-PrometheusQuery "ALERTS{$down}").Count -eq 0))
}

function Get-Notification {
  $alerts = Invoke-JsonRequest -Uri 'http://127.0.0.1:9093/api/v2/alerts'
  $alerts | Where-Object {
    $_ -and $_.labels.alertname -eq 'DeployFlowMetricsMissing' -and
    $_.labels.instance -eq $api -and $_.labels.service -eq 'deployflow'
  }
}

function Test-Baseline {
  return ((Test-Health) -and
          (Test-Sample ('up{' + $native + ',metrics_path="/metrics"}') '1') -and
          (@(Get-PrometheusQuery "ALERTS{$warning}").Count -eq 0) -and
          (@(Get-Notification).Count -eq 0))
}

function Write-Target([byte[]]$Bytes) {
  $temp = $target + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
  try {
    [IO.File]::WriteAllBytes($temp, $Bytes)
    [IO.File]::Replace($temp, $target, [System.Management.Automation.Language.NullString]::Value)
  } finally {
    if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
  }
}

$original = [IO.File]::ReadAllBytes($target)
$config = @(Get-Content -LiteralPath $target -Raw -Encoding utf8 | ConvertFrom-Json | ForEach-Object { $_ })
$entry = $config[0]
if ($config.Count -ne 1 -or $entry.targets.Count -ne 1 -or $entry.targets[0] -cne $api -or
    $entry.labels.service -cne 'deployflow' -or $entry.labels.metrics_scheme -cne 'http' -or
    $entry.labels.metrics_path -cne '/metrics') { throw 'Expected the default dedicated DeployFlow metrics target.' }
if (-not (Test-Baseline)) { throw 'Unhealthy baseline. No configuration changed.' }

$entry.labels.metrics_path = $badPath
$fault = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject @($entry) -Depth 6))
$folder = Join-Path $script:RepositoryRoot ('artifacts/incidents/deployflow-metrics-' + [DateTimeOffset]::UtcNow.ToString('yyyyMMdd-HHmmss-fff'))
New-Item -ItemType Directory -Path $folder -ErrorAction Stop | Out-Null
$record = [ordered]@{ verified = $false; started_utc = [DateTimeOffset]::UtcNow.ToString('o') }
Write-Output "Evidence: $folder"
try {
  if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($target)) -cne [Convert]::ToBase64String($original)) {
    throw 'Configuration changed during preflight.'
  }
  Write-Target $fault
  try {
    Write-Output 'Waiting for the metrics warning with a healthy HTTP probe.'
    Wait-ForCondition -Description 'DeployFlowMetricsMissing in Prometheus and Alertmanager' -TimeoutSeconds $TimeoutSeconds -Condition {
      (Test-Health) -and
      (Test-Sample ('up{' + $native + ',metrics_path="' + $badPath + '"}') '0') -and
      (Test-Sample ('ALERTS{' + $warning + ',alertstate="firing"}') '1') -and
      (@(Get-Notification | Where-Object { $_.status.state -eq 'active' }).Count -eq 1)
    }
    $notification = @(Get-Notification | Where-Object { $_.status.state -eq 'active' })
    if ($notification.Count -ne 1) { throw 'Warning cleared before evidence capture.' }
    $notification[0] | ConvertTo-Json -Depth 10 | Set-Content -Encoding utf8 (Join-Path $folder 'alertmanager.json')
    $record.warning_seen_utc = [DateTimeOffset]::UtcNow.ToString('o')
    $record.health = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 5 -Uri 'http://127.0.0.1:18080/health').StatusCode
    if ($record.health -ne 200) { throw 'Unexpected health status.' }
  } finally {
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($target)) -cne [Convert]::ToBase64String($fault)) {
      throw 'Target edited concurrently. Preserved the external change. Check the metrics path.'
    }
    Write-Target $original
    $record.restored_utc = [DateTimeOffset]::UtcNow.ToString('o')
    Write-Output 'Original target restored.'
  }
  Wait-ForCondition -Description 'metrics recovery and alert clearance' -TimeoutSeconds $TimeoutSeconds -Condition { Test-Baseline }
  $record.recovered_utc = [DateTimeOffset]::UtcNow.ToString('o')
  $record.verified = $true
  Write-Output 'Verified metrics-only incident and recovery.'
} finally {
  $record | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $folder 'summary.json')
}
