# Run the actual drill in a temporary project with a simulated monitoring API.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('opsguard-test-' + [guid]::NewGuid().ToString('N')))).FullName
try {
  $scripts = Join-Path $root 'scripts'
  $targets = Join-Path $root 'monitoring/prometheus/targets'
  New-Item -ItemType Directory -Path $scripts, $targets | Out-Null
  $drill = Join-Path $scripts 'drill-metrics.ps1'
  Copy-Item -LiteralPath "$PSScriptRoot/../drill-metrics.ps1" -Destination $drill
  Copy-Item -LiteralPath "$PSScriptRoot/fixture-common.ps1" -Destination (Join-Path $scripts 'common.ps1')
  $path = Join-Path $targets 'deployflow-metrics.json'
  $normal = '[{"targets":["host.docker.internal:18080"],"labels":{"service":"deployflow","metrics_scheme":"http","metrics_path":"/metrics"}}]'
  foreach ($scenario in 'wrong', 'timeout', 'concurrent') {
    $inputJson = if ($scenario -eq 'wrong') { $normal.Replace('18080','18088') } else { $normal }
    [IO.File]::WriteAllText($path, $inputJson)
    $expected = switch ($scenario) {
      'wrong' { 'Expected the default dedicated*' }
      'timeout' { 'Simulated timeout' }
      'concurrent' { 'Target edited concurrently*' }
    }
    try {
      & $drill | Out-Null
      throw 'Expected drill failure'
    } catch {
      if ($_.Exception.Message -notlike $expected) { throw }
    }
    $actual = [IO.File]::ReadAllText($path)
    if ($scenario -eq 'concurrent') {
      if (-not $actual.Contains('/other')) { throw 'External change overwritten.' }
    } elseif ($actual -cne $inputJson) { throw "Target changed after $scenario." }
  }
  $summaries = @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'summary.json')
  if ($summaries.Count -ne 2) { throw 'Unexpected number of drill records.' }
  foreach ($report in $summaries) {
    if ((Get-Content -LiteralPath $report.FullName -Raw | ConvertFrom-Json).verified -ne $false) {
      throw 'Failed drill reported success.'
    }
  }
  Write-Output 'Drill safety tests passed (wrong target, timeout, concurrent edit).'
} finally {
  $resolved = (Resolve-Path -LiteralPath $root).Path
  if ($resolved -ne $root -or (Split-Path $resolved -Leaf) -notmatch '^opsguard-test-[0-9a-f]{32}$') {
    throw 'Unexpected fixture path.'
  }
  Remove-Item -LiteralPath $resolved -Recurse -Force
}
