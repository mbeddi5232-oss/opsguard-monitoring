[CmdletBinding(DefaultParameterSetName = 'Configure')]
param(
  [Parameter(Mandatory, ParameterSetName = 'Configure')]
  [uri]$HealthUrl,

  [Parameter(ParameterSetName = 'Configure')]
  [uri]$MetricsUrl,

  [Parameter(ParameterSetName = 'Configure')]
  [Parameter(ParameterSetName = 'Disable')]
  [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,62}$')]
  [string]$Service = 'launchradar',

  [Parameter(Mandatory, ParameterSetName = 'Disable')]
  [switch]$Disable
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$targetsDirectory = Join-Path $repositoryRoot 'monitoring/prometheus/targets'
# Keep the dedicated DeployFlow pair independent of the existing generic target.
$slot = if ($Service -eq 'deployflow') { 'deployflow' } else { 'external' }
if ($slot -eq 'deployflow') { $Service = 'deployflow' }
$healthTargetPath = Join-Path $targetsDirectory "$slot-http.json"
$metricsTargetPath = Join-Path $targetsDirectory "$slot-metrics.json"
$utf8WithoutBom = New-Object System.Text.UTF8Encoding($false)

function Assert-SafeHttpUrl {
  param(
    [Parameter(Mandatory)][uri]$Url,
    [Parameter(Mandatory)][string]$Name,
    [switch]$RejectQuery
  )

  if (-not $Url.IsAbsoluteUri -or $Url.Scheme -notin @('http', 'https')) {
    throw "$Name must be an absolute HTTP or HTTPS URL."
  }
  if (-not [string]::IsNullOrEmpty($Url.UserInfo)) {
    throw "$Name must not contain credentials."
  }
  if (-not [string]::IsNullOrEmpty($Url.Fragment)) {
    throw "$Name must not contain a fragment."
  }
  if ($RejectQuery -and -not [string]::IsNullOrEmpty($Url.Query)) {
    throw "$Name must not contain a query string."
  }
}

function Write-JsonFile {
  param(
    [Parameter(Mandatory)][string]$Path,
    [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Value
  )

  $json = if ($Value.Count -eq 0) {
    '[]'
  } else {
    ConvertTo-Json -InputObject $Value -Depth 5
  }
  [System.IO.File]::WriteAllText($Path, "$json`n", $utf8WithoutBom)
}

New-Item -ItemType Directory -Path $targetsDirectory -Force | Out-Null

if ($Disable) {
  Write-JsonFile -Path $healthTargetPath -Value @()
  Write-JsonFile -Path $metricsTargetPath -Value @()
  Write-Output "Disabled $slot target discovery. Prometheus will refresh within 30 seconds."
  exit 0
}

Assert-SafeHttpUrl -Url $HealthUrl -Name 'HealthUrl'
if ($PSBoundParameters.ContainsKey('MetricsUrl')) {
  Assert-SafeHttpUrl -Url $MetricsUrl -Name 'MetricsUrl' -RejectQuery
}

$healthConfig = @(
  [ordered]@{
    targets = @($HealthUrl.AbsoluteUri)
    labels = [ordered]@{
      service = $Service
      integration = 'external-http'
    }
  }
)
Write-JsonFile -Path $healthTargetPath -Value $healthConfig

if ($PSBoundParameters.ContainsKey('MetricsUrl')) {
  $metricsAddress = $MetricsUrl.Authority
  $metricsPath = if ([string]::IsNullOrEmpty($MetricsUrl.AbsolutePath)) { '/' } else { $MetricsUrl.AbsolutePath }
  $metricsConfig = @(
    [ordered]@{
      targets = @($metricsAddress)
      labels = [ordered]@{
        service = $Service
        integration = 'external-metrics'
        metrics_scheme = $MetricsUrl.Scheme
        metrics_path = $metricsPath
      }
    }
  )
  Write-JsonFile -Path $metricsTargetPath -Value $metricsConfig
  Write-Output "Configured native metrics scrape: $($MetricsUrl.AbsoluteUri)"
} else {
  Write-JsonFile -Path $metricsTargetPath -Value @()
  Write-Output 'Native application metrics scrape remains disabled.'
}

Write-Output "Configured external health probe: $($HealthUrl.AbsoluteUri)"
Write-Output 'Prometheus file discovery will refresh within 30 seconds. No restart is required when the stack is running.'
