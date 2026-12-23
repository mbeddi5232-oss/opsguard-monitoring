# External application integration

## Scope

OpsGuard can monitor an independently deployed HTTP application without replacing the bundled order API. [DeployFlow](deployflow.md) has its own pair of discovery files. The generic slot below is available for LaunchRadar or another independent target.

The integration has two separate signal paths:

1. Blackbox Exporter makes an HTTP request to a configured health URL and exposes real reachability, status-code, and probe-duration metrics.
2. Prometheus can scrape a native metrics URL only when the application actually exposes Prometheus text format.

The health probe is enabled independently of native metrics. OpsGuard does not derive request error rate or application latency from synthetic health checks.

## Network model on Windows and Docker Desktop

OpsGuard and LaunchRadar remain separate Compose projects. The Blackbox Exporter container reaches a LaunchRadar port published on Windows through Docker Desktop's `host.docker.internal` name:

```text
OpsGuard blackbox-exporter container
  -> http://host.docker.internal:3001/api/health
  -> Windows-published LaunchRadar port 3001
  -> LaunchRadar Next.js container port 3000
  -> PostgreSQL readiness check performed by LaunchRadar
```

OpsGuard already uses host port 3000 for Grafana. LaunchRadar must therefore publish its Next.js container on another unused loopback port, such as `127.0.0.1:3001:3000`. This repository does not modify LaunchRadar's Compose file.

Do not expose PostgreSQL to OpsGuard. The application health endpoint should perform a bounded database readiness check itself.

## LaunchRadar prerequisites

Before claiming a complete integration, LaunchRadar needs:

- a stable unauthenticated health URL, preferably `GET /api/health`;
- HTTP 200 only when Next.js is ready and a short `SELECT 1` against PostgreSQL succeeds;
- HTTP 503 when the database check fails or times out;
- no credentials, environment values, database details, or stack traces in the response;
- a loopback-only host port reachable from Docker Desktop containers.

If LaunchRadar has no health route yet, probing `/` verifies only shallow HTTP availability. It does not prove PostgreSQL is usable.

Native Prometheus metrics are optional. If added in LaunchRadar, expose a dedicated endpoint such as `/metrics` and use normalized, bounded labels. Useful metric families would include:

- a request counter labeled by method, normalized route, and status code;
- a request-duration histogram labeled by method and normalized route;
- a database-operation counter and duration histogram with bounded operation labels.

Do not label metrics with user IDs, radar IDs, URLs containing identifiers, raw SQL, or error messages. A long-running Next.js Node.js container can use a Prometheus client registry, but multiple Node processes or replicas require a deliberate aggregation design. OpsGuard does not assume these metrics currently exist.

## Configure LaunchRadar availability

Start LaunchRadar separately and confirm its health URL from Windows:

```powershell
Invoke-WebRequest http://127.0.0.1:3001/api/health -UseBasicParsing
```

Configure the equivalent URL as seen from an OpsGuard container:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\configure-external-target.ps1 `
  -HealthUrl http://host.docker.internal:3001/api/health `
  -Service launchradar
```

The script validates the URL, rejects embedded credentials, and writes local file-discovery JSON under `monitoring/prometheus/targets/`. Generated target files are Git-ignored. Prometheus discovers changes within 30 seconds; an already running stack does not need a restart.

If LaunchRadar later exposes valid Prometheus metrics, configure both paths explicitly:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\configure-external-target.ps1 `
  -HealthUrl http://host.docker.internal:3001/api/health `
  -MetricsUrl http://host.docker.internal:3001/metrics `
  -Service launchradar
```

Do not pass `-MetricsUrl` until that endpoint returns Prometheus text format. The presence of a metrics endpoint alone is not enough to enable application-specific alerts; metric names, labels, traffic volume, and histogram buckets must first be inspected.

Disable the generic slot without affecting the bundled demo or DeployFlow:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\configure-external-target.ps1 -Disable
```

## Verify the integration

After OpsGuard and LaunchRadar are running, query Prometheus:

```powershell
$query = [uri]::EscapeDataString('probe_success{job="external-http",service="launchradar"}')
Invoke-RestMethod "http://127.0.0.1:9090/api/v1/query?query=$query"
```

Expected evidence for a working availability integration:

- Prometheus **Status > Targets** shows `external-http` with `up == 1`;
- `probe_success == 1` for the LaunchRadar health URL;
- `probe_http_status_code == 200`;
- the **OpsGuard External Targets** dashboard shows the real probe duration;
- no `ExternalTargetDown` or `ExternalTargetTelemetryMissing` alert is active.

These outcomes have not been recorded for LaunchRadar in this repository. They must be verified against a running LaunchRadar instance before being claimed.

## Failure interpretation and recovery

`ExternalTargetDown` means Prometheus successfully collected a probe result but the HTTP probe failed for 30 seconds. Investigate in this order:

1. Query `probe_http_status_code` and `probe_duration_seconds`.
2. Open the health URL from Windows.
3. Run `docker compose ps` and inspect Next.js logs in the LaunchRadar repository.
4. Check LaunchRadar's PostgreSQL container and its database timeout/error logs.
5. Recover LaunchRadar using its own runbook; do not restart OpsGuard unless probe telemetry itself is failing.

`ExternalTargetTelemetryMissing` means Prometheus could not collect the Blackbox Exporter probe response for one minute. Check the `blackbox-exporter` container and Prometheus target error before diagnosing LaunchRadar. Alertmanager inhibits a simultaneous target-down notification with the same service and instance because availability is unknown when telemetry is absent.

No automated LaunchRadar failure injection is provided. OpsGuard's existing incident automation remains scoped to the bundled sample service and must not control an unrelated application.

## Alert boundary

Generic targets use downtime and missing probe telemetry alerts. DeployFlow also has a separate warning for a broken native scrape while its health probe is successful. A failed periodic health probe is not a statistically valid request error rate, and probe duration is not equivalent to application request latency across real routes.

Add latency and error-rate alerts only after LaunchRadar exposes and generates suitable counters and histograms. Their PromQL thresholds must be based on observed traffic and tested with LaunchRadar-side failure scenarios; they cannot be copied from the sample order API.
