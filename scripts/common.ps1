Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:RepositoryRoot = Split-Path -Parent $PSScriptRoot

function Assert-Command {
  param([Parameter(Mandatory)][string]$Name)
  if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
    throw "Required command '$Name' was not found in PATH."
  }
}

function Assert-DockerEngine {
  Assert-Command -Name docker
  & docker info *> $null
  if ($LASTEXITCODE -ne 0) {
    throw 'Docker Engine is unavailable. Start Docker Desktop and wait for the Linux engine.'
  }
}

function Invoke-JsonRequest {
  param(
    [Parameter(Mandatory)][string]$Uri,
    [ValidateSet('GET', 'POST', 'PUT')][string]$Method = 'GET',
    [object]$Body
  )

  $parameters = @{ Uri = $Uri; Method = $Method; TimeoutSec = 10 }
  if ($PSBoundParameters.ContainsKey('Body')) {
    $parameters.ContentType = 'application/json'
    $parameters.Body = $Body | ConvertTo-Json -Compress
  }
  Invoke-RestMethod @parameters
}

function Wait-ForCondition {
  param(
    [Parameter(Mandatory)][scriptblock]$Condition,
    [Parameter(Mandatory)][string]$Description,
    [int]$TimeoutSeconds = 120,
    [int]$IntervalSeconds = 3
  )

  $deadline = [DateTimeOffset]::UtcNow.AddSeconds($TimeoutSeconds)
  $lastError = $null
  while ([DateTimeOffset]::UtcNow -lt $deadline) {
    try {
      if (& $Condition) {
        return
      }
    } catch {
      $lastError = $_.Exception.Message
    }
    Start-Sleep -Seconds $IntervalSeconds
  }

  $suffix = if ($lastError) { " Last error: $lastError" } else { '' }
  throw "Timed out waiting for $Description after $TimeoutSeconds seconds.$suffix"
}

function Get-PrometheusQuery {
  param([Parameter(Mandatory)][string]$Query)
  $encoded = [uri]::EscapeDataString($Query)
  $response = Invoke-JsonRequest -Uri "http://127.0.0.1:9090/api/v1/query?query=$encoded"
  if ($response.status -ne 'success') {
    throw "Prometheus query failed: $Query"
  }
  $response.data.result
}
