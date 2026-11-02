[CmdletBinding()]
param()

. "$PSScriptRoot/common.ps1"
Assert-DockerEngine

Push-Location $script:RepositoryRoot
try {
  & docker compose config --quiet
  if ($LASTEXITCODE -ne 0) {
    throw 'Compose configuration validation failed.'
  }

  & docker compose up --detach --build --remove-orphans
  if ($LASTEXITCODE -ne 0) {
    throw 'Docker Compose failed to start the stack.'
  }

  & "$PSScriptRoot/verify-stack.ps1" -StartupTimeoutSeconds 180
} finally {
  Pop-Location
}
