[CmdletBinding()]
param()

. "$PSScriptRoot/common.ps1"
& "$PSScriptRoot/tests/test-drill.ps1"
Assert-DockerEngine

Push-Location $script:RepositoryRoot
try {
  & docker compose config --quiet
  if ($LASTEXITCODE -ne 0) { throw 'Compose configuration validation failed.' }

  foreach ($dashboard in Get-ChildItem 'monitoring/grafana/dashboards' -Filter '*.json' -File) {
    Get-Content -LiteralPath $dashboard.FullName -Raw -Encoding UTF8 | ConvertFrom-Json | Out-Null
  }
  Write-Output 'Grafana dashboard JSON: valid'

  & docker run --rm --entrypoint promtool `
    -v "${script:RepositoryRoot}/monitoring/prometheus:/etc/prometheus:ro" `
    prom/prometheus:v3.15.1 check config /etc/prometheus/prometheus.yml
  if ($LASTEXITCODE -ne 0) { throw 'Prometheus configuration validation failed.' }

  & docker run --rm --entrypoint promtool `
    -v "${script:RepositoryRoot}/monitoring/prometheus:/etc/prometheus:ro" `
    prom/prometheus:v3.15.1 test rules /etc/prometheus/tests/alerts.test.yml
  if ($LASTEXITCODE -ne 0) { throw 'Prometheus alert rule tests failed.' }

  & docker run --rm --entrypoint amtool `
    -v "${script:RepositoryRoot}/monitoring/alertmanager:/etc/alertmanager:ro" `
    prom/alertmanager:v0.34.2 check-config /etc/alertmanager/alertmanager.yml
  if ($LASTEXITCODE -ne 0) { throw 'Alertmanager configuration validation failed.' }

  & docker build --target test -f app/Dockerfile -t opsguard/sample-service:test .
  if ($LASTEXITCODE -ne 0) { throw 'Application tests failed.' }
} finally {
  Pop-Location
}
