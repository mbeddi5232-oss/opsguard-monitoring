# OpsGuard

[![CI](https://github.com/mbeddi5232-oss/opsguard-monitoring/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/mbeddi5232-oss/opsguard-monitoring/actions/workflows/ci.yml)

**Is the API down, or did monitoring lose sight of it?** OpsGuard checks HTTP availability and Prometheus metrics separately. In a local [DeployFlow](https://github.com/mbeddi5232-oss/deployflow-cicd) drill, the API returned HTTP 200 while the metrics scrape failed. Alertmanager received the warning, and the drill restored the scrape configuration and confirmed recovery.

| Reproduce a failure | What to look for |
| --- | --- |
| [Stop the demo API](docs/deployflow.md#observe-an-incident) | The HTTP probe fails and `ExternalTargetDown` fires. |
| [Break only the scrape](docs/deployflow.md#break-only-the-scrape) | The HTTP probe succeeds while `DeployFlowMetricsMissing` fires. [See the recorded recovery](docs/progress.md#automated-metrics-failure-23-december-2026). |
| [Fail a dependency in the bundled order API](#run-the-lab) | Requests reach the service but return 5xx errors. Compare the alert with Grafana and container logs. |

The bundled lab runs on Docker Desktop. Monitoring a separate DeployFlow instance is optional. Alertmanager receives alerts locally without sending external messages.

## Operational scenario

The sample service accepts order requests. A background load generator maintains roughly four requests per second. Its failure controller can reproduce a payment-dependency incident with a bounded error rate and latency. Prometheus evaluates the same error-rate and latency signals shown in Grafana; Alertmanager records and groups the alert locally.

The core incident is `OrderServiceHighErrorRate`:

- More than 25% of order requests return 5xx over one minute.
- Traffic must exceed one request per second to avoid low-volume noise.
- The condition must remain true for 30 seconds.
- Recovery disables the injected failure and waits for the rate window to clear.

## Architecture

| Component | Purpose | Host access |
| --- | --- | --- |
| Order API | Instrumented Flask service and controlled failure target | http://127.0.0.1:8080 |
| Load generator | Stable order traffic from inside the Compose network | None |
| Prometheus | Scraping, PromQL, rule evaluation, 3-day/1 GB retention | http://127.0.0.1:9090 |
| Alertmanager | Local grouping and alert lifecycle inspection | http://127.0.0.1:9093 |
| Grafana | Provisioned service and container dashboard | http://127.0.0.1:3000 |
| cAdvisor | Container CPU and memory metrics | None |
| Blackbox Exporter | HTTP availability probes for opt-in external targets | None |

All exposed ports bind to loopback. Grafana is anonymous read-only and does not create an initial admin account. The service's incident control endpoint is acceptable only because the environment is local and loopback-bound.

See [docs/architecture.md](docs/architecture.md) for component decisions and trade-offs.

## Requirements

- Windows 11 with Docker Desktop using Linux containers
- Docker Compose plugin supplied by a current Docker Desktop release
- PowerShell 7 or Windows PowerShell 5.1
- Approximately 2 GB free RAM for the configured limits

Node Exporter is omitted because Docker Desktop runs Linux containers inside a managed VM; its host metrics would describe that VM, not Windows. Loki is deferred until the core incident workflow is reliable.

## Run the lab

```powershell
./scripts/start.ps1
```

If Windows PowerShell blocks local scripts, use a process-scoped bypass without changing the machine policy:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\start.ps1
```

The script validates the Compose model, builds the application, waits for all UIs, verifies every Prometheus target, and confirms that application and container metrics exist.

Open Grafana at http://127.0.0.1:3000 and select **OpsGuard / OpsGuard Service Overview**. No login is required.

Run the verified incident workflow:

```powershell
./scripts/simulate-incident.ps1
```

The run takes several minutes because the alert deliberately uses real rate windows and a `for` duration. Generated evidence is written under `artifacts/incidents/<timestamp>/` and is ignored by Git until manually reviewed.

Stop the stack while preserving metrics:

```powershell
./scripts/stop.ps1
```

Remove the stack and all local monitoring data:

```powershell
./scripts/stop.ps1 -RemoveData
```

## Validate changes

```powershell
./scripts/test.ps1
./scripts/verify-stack.ps1
```

Validation covers the Compose model, Grafana JSON, Prometheus rules and configuration, Alertmanager configuration, application behavior, live endpoints, scrape health, and expected metric families.

## Investigation path

During an incident:

1. Confirm the alert state in Prometheus or Alertmanager.
2. Check request volume so the ratio has enough traffic.
3. Compare 5xx rate, p95 latency, target health, and `opsguard_failure_mode` in Grafana.
4. Inspect `docker compose logs sample-service` for 503 responses and the failure-mode change event.
5. Disable failure mode and verify new 201 responses.
6. Wait for the rolling error window to clear and confirm the alert resolves.

Detailed commands and decision points are in [docs/runbook.md](docs/runbook.md).

## Monitor DeployFlow

[Run the two-project exercise](docs/deployflow.md) to monitor a separate FastAPI container from OpsGuard. Blackbox Exporter checks availability and Prometheus scrapes native counters and latency histograms. The [Grafana dashboard](http://127.0.0.1:3000/d/opsguard-deployflow) shows both paths. The observer records an outage and its recovery without controlling the API.

## Monitor an independent application

External application monitoring is disabled until a target is configured. For LaunchRadar running in a separate Docker Compose project, OpsGuard can probe a real health endpoint through Docker Desktop and can optionally scrape native Prometheus metrics when LaunchRadar actually exposes them.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\configure-external-target.ps1 `
  -HealthUrl http://host.docker.internal:3001/api/health `
  -Service launchradar
```

This adds real availability, HTTP status, and probe-duration signals to the **OpsGuard External Targets** dashboard. It does not claim application request rate, error rate, or request latency. See [docs/external-targets.md](docs/external-targets.md) for the Windows/Docker Desktop network model, LaunchRadar prerequisites, optional metrics configuration, alerts, and verification steps.

## Repository layout

```text
app/                         Sample service, load generator, and tests
monitoring/                  Prometheus, Alertmanager, and Grafana configuration
scripts/                     Startup, validation, incident, and teardown automation
docs/                        Architecture, plan, progress, learning notes, and runbook
artifacts/incidents/         Generated local evidence, ignored by default
compose.yaml                 Complete local environment
```

## Version and security decisions

Images are pinned to explicit releases: Prometheus 3.15.1, Alertmanager 0.34.2, Grafana 13.3.0, cAdvisor 0.60.6, Blackbox Exporter 0.29.1, and Python 3.13.18 on Debian Trixie slim. Application packages are also pinned. Pinning makes the demo repeatable, but updates remain a manual maintenance task.

cAdvisor requires privileged access and read-only host/engine mounts to collect container metrics. It is not published to the host and is appropriate only for this local lab. See [docs/architecture.md](docs/architecture.md) for the threat boundary.

A Docker Scout scan of the final application image reported no critical findings and seven high records. Five belong to msgpack and urllib3 copies vendored inside pip but unused by OpsGuard; the msgpack advisories require a compiled extension that is absent. One setuptools record is an SBOM false positive, and one zlib record remains conservatively unresolved but has no OpsGuard request-path reachability. The complete evidence and remediation plan are in [docs/security-review.md](docs/security-review.md). The base was moved from Bookworm to Trixie because that reduced reported high findings from 15 to 7.

## Current limitations

- Alertmanager uses a local null receiver. Alert receipt is verified through its API, but no email or chat integration is configured because that would require secrets or an external account.
- Application state and failure mode are in memory. Restarting the service clears them.
- The service intentionally uses one Gunicorn worker with four threads because failure state and the Prometheus registry are process-local. Multiple workers would require shared control state and Prometheus multiprocess configuration.
- Docker Desktop cAdvisor support can vary with its Linux VM and engine version.
- Logs are structured and investigated through Docker. Loki is deliberately out of scope until the core path is proven.
- The DeployFlow exercise does not verify LaunchRadar availability. Native metrics, request error-rate alerts, and request-latency alerts remain conditional on LaunchRadar-side instrumentation.

## Documentation

- [Architecture](docs/architecture.md)
- [Milestones and tasks](docs/tasks.md)
- [Progress and evidence](docs/progress.md)
- [Learning guide](docs/learning-guide.md)
- [Incident runbook](docs/runbook.md)
- [Verified incident report](docs/incident-report-2026-11-02.md)
- [Pre-push security review](docs/security-review.md)
- [External application integration](docs/external-targets.md)
