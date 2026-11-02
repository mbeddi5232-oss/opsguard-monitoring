[CmdletBinding()]
param([switch]$RemoveData)

. "$PSScriptRoot/common.ps1"
Assert-DockerEngine

Push-Location $script:RepositoryRoot
try {
  if ($RemoveData) {
    & docker compose down --volumes --remove-orphans
  } else {
    & docker compose down --remove-orphans
  }
  if ($LASTEXITCODE -ne 0) {
    throw 'Docker Compose teardown failed.'
  }
} finally {
  Pop-Location
}
