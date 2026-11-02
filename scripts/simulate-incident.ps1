[CmdletBinding()]
param(
  [int]$AlertTimeoutSeconds = 180,
  [int]$ResolveTimeoutSeconds = 180
)

. "$PSScriptRoot/common.ps1"
Assert-DockerEngine

$timestamp = [DateTimeOffset]::Now.ToString('yyyyMMdd-HHmmss')
$evidenceDirectory = Join-Path $script:RepositoryRoot "artifacts/incidents/$timestamp"
New-Item -ItemType Directory -Path $evidenceDirectory -Force | Out-Null
$incidentStarted = [DateTimeOffset]::UtcNow
$alertFiredAt = $null
$alertResolvedAt = $null
$recoveryAppliedAt = $null
$succeeded = $false

function Set-FailureMode {
  param([bool]$Enabled, [double]$ErrorRate = 0.0, [int]$DelayMs = 0)
  Invoke-JsonRequest -Uri 'http://127.0.0.1:8080/admin/failure-mode' -Method PUT -Body @{
    enabled = $Enabled
    error_rate = $ErrorRate
    delay_ms = $DelayMs
  }
}

try {
  & "$PSScriptRoot/verify-stack.ps1" | Tee-Object -FilePath (Join-Path $evidenceDirectory 'preflight.txt')
  Set-FailureMode -Enabled $false | Out-Null
  Write-Output 'Injecting 100% order failures with 200 ms dependency latency.'
  $incidentStarted = [DateTimeOffset]::UtcNow
  Set-FailureMode -Enabled $true -ErrorRate 1.0 -DelayMs 200 | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $evidenceDirectory 'injection.json')

  Wait-ForCondition -Description 'OrderServiceHighErrorRate to fire in Prometheus' -TimeoutSeconds $AlertTimeoutSeconds -IntervalSeconds 5 -Condition {
    $alerts = Invoke-JsonRequest -Uri 'http://127.0.0.1:9090/api/v1/alerts'
    @($alerts.data.alerts | Where-Object { $_.labels.alertname -eq 'OrderServiceHighErrorRate' -and $_.state -eq 'firing' }).Count -gt 0
  }
  $alertFiredAt = [DateTimeOffset]::UtcNow
  Write-Output "Prometheus alert fired after $([math]::Round(($alertFiredAt - $incidentStarted).TotalSeconds, 1)) seconds."

  $prometheusAlerts = Invoke-JsonRequest -Uri 'http://127.0.0.1:9090/api/v1/alerts'
  $prometheusAlerts | ConvertTo-Json -Depth 12 | Set-Content -Encoding utf8 (Join-Path $evidenceDirectory 'prometheus-alerts.json')

  Wait-ForCondition -Description 'Alertmanager receipt' -TimeoutSeconds 30 -Condition {
    $managedAlerts = Invoke-JsonRequest -Uri 'http://127.0.0.1:9093/api/v2/alerts'
    @($managedAlerts | Where-Object { $_.labels.alertname -eq 'OrderServiceHighErrorRate' }).Count -gt 0
  }
  $managedAlerts = Invoke-JsonRequest -Uri 'http://127.0.0.1:9093/api/v2/alerts'
  $managedAlerts | ConvertTo-Json -Depth 12 | Set-Content -Encoding utf8 (Join-Path $evidenceDirectory 'alertmanager-alerts.json')
  Write-Output 'Alertmanager received OrderServiceHighErrorRate.'

  $queries = [ordered]@{
    request_rate = 'sum(rate(opsguard_http_requests_total{route="/api/orders"}[1m]))'
    error_rate = 'sum(rate(opsguard_http_requests_total{route="/api/orders",status=~"5.."}[1m])) / clamp_min(sum(rate(opsguard_http_requests_total{route="/api/orders"}[1m])), 0.001)'
    p95_latency_seconds = 'histogram_quantile(0.95, sum by (le) (rate(opsguard_http_request_duration_seconds_bucket{route="/api/orders"}[2m])))'
    service_up = 'up{job="sample-service"}'
    failure_mode = 'opsguard_failure_mode'
  }
  $investigation = [ordered]@{}
  foreach ($query in $queries.GetEnumerator()) {
    $investigation[$query.Key] = @(Get-PrometheusQuery -Query $query.Value)
  }
  $investigation | ConvertTo-Json -Depth 12 | Set-Content -Encoding utf8 (Join-Path $evidenceDirectory 'investigation-metrics.json')

  Push-Location $script:RepositoryRoot
  try {
    & docker compose logs --no-color --since 10m sample-service | Set-Content -Encoding utf8 (Join-Path $evidenceDirectory 'sample-service.log')
  } finally {
    Pop-Location
  }

  Write-Output 'Recovering service by disabling failure mode.'
  $recoveryAppliedAt = [DateTimeOffset]::UtcNow
  Set-FailureMode -Enabled $false | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $evidenceDirectory 'recovery.json')

  Wait-ForCondition -Description 'OrderServiceHighErrorRate to resolve' -TimeoutSeconds $ResolveTimeoutSeconds -IntervalSeconds 5 -Condition {
    $alerts = Invoke-JsonRequest -Uri 'http://127.0.0.1:9090/api/v1/alerts'
    @($alerts.data.alerts | Where-Object { $_.labels.alertname -eq 'OrderServiceHighErrorRate' -and $_.state -in @('pending', 'firing') }).Count -eq 0
  }
  $alertResolvedAt = [DateTimeOffset]::UtcNow
  Write-Output "Alert resolved after $([math]::Round(($alertResolvedAt - $recoveryAppliedAt).TotalSeconds, 1)) seconds."
  $succeeded = $true
} finally {
  try { Set-FailureMode -Enabled $false | Out-Null } catch { Write-Warning "Recovery safeguard failed: $($_.Exception.Message)" }

  $summary = [ordered]@{
    verified = $succeeded
    incident_started_utc = $incidentStarted.ToString('o')
    prometheus_alert_fired_utc = if ($alertFiredAt) { $alertFiredAt.ToString('o') } else { $null }
    recovery_applied_utc = if ($recoveryAppliedAt) { $recoveryAppliedAt.ToString('o') } else { $null }
    alert_resolved_utc = if ($alertResolvedAt) { $alertResolvedAt.ToString('o') } else { $null }
    detection_seconds = if ($alertFiredAt) { [math]::Round(($alertFiredAt - $incidentStarted).TotalSeconds, 1) } else { $null }
    resolution_seconds = if ($alertResolvedAt -and $recoveryAppliedAt) { [math]::Round(($alertResolvedAt - $recoveryAppliedAt).TotalSeconds, 1) } else { $null }
    evidence_directory = $evidenceDirectory
  }
  $summary | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $evidenceDirectory 'summary.json')
}

if (-not $succeeded) { throw "Incident verification failed. Evidence retained at $evidenceDirectory" }
Write-Output "Incident lifecycle verified. Evidence: $evidenceDirectory"
