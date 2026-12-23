# Isolated test fixture. No network access or shared target files.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:RepositoryRoot = Split-Path -Parent $PSScriptRoot

function Get-PrometheusQuery([string]$Query) {
  if ($Query.StartsWith('ALERTS')) { return }
  $value = if ($Query.StartsWith('probe_http_status_code')) { '200' } else { '1' }
  [pscustomobject]@{ value = @(0, $value) }
}

function Invoke-JsonRequest([string]$Uri) { return }

function Wait-ForCondition([string]$Description, [int]$TimeoutSeconds, [scriptblock]$Condition) {
  $contents = [IO.File]::ReadAllText($target)
  if (-not $contents.Contains('/metrics-drill-missing')) { throw 'Fault was not injected.' }
  if ($scenario -eq 'concurrent') {
    [IO.File]::WriteAllText($target, $contents.Replace('/metrics-drill-missing', '/other'))
  }
  throw 'Simulated timeout'
}
