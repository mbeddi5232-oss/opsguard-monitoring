# Monitor DeployFlow from OpsGuard

The two Docker Compose projects have separate networks, source trees and lifecycles. OpsGuard connects through Docker Desktop's host gateway. Only DeployFlow's operator starts, stops or replaces the API. A restarted API loses its in-memory tasks, so run the outage exercise with an empty, disposable instance only.

## Start the integration

In a **DeployFlow** PowerShell terminal use a checkout containing `app/metrics.py`. The historical GHCR release examples do not expose these counters.

```powershell
$env:DEPLOYFLOW_IMAGE = 'deployflow-api:ops-local'
$env:DEPLOYFLOW_PORT = '18080'
docker compose -p deployflow-opsguard up -d --build --wait
Invoke-RestMethod http://127.0.0.1:18080/health
(Invoke-WebRequest -UseBasicParsing http://127.0.0.1:18080/metrics).Content
```

In an **OpsGuard** terminal, start the stack with the existing [quick start](../README.md) if it is stopped. Configure only the dedicated DeployFlow discovery files. An existing generic target, including LaunchRadar, keeps its own files.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\configure-external-target.ps1 `
  -Service deployflow -HealthUrl http://host.docker.internal:18080/health `
  -MetricsUrl http://host.docker.internal:18080/metrics
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\observe-deployflow.ps1
```

For a stack already running an older config, first run the repository tests, reload Prometheus with `Invoke-WebRequest -UseBasicParsing -Method Post http://127.0.0.1:9090/-/reload` and restart Grafana once with `docker compose restart grafana` to load the updated file provider. Subsequent target edits use discovery within 30 seconds. If changing the API port, pass the same value via `-Port` to the observer.

Open [OpsGuard · DeployFlow](http://127.0.0.1:3000/d/opsguard-deployflow). Generate real read-only traffic from the DeployFlow terminal if the task charts are empty:

```powershell
1..20 | ForEach-Object {
  Invoke-RestMethod http://127.0.0.1:18080/tasks | Out-Null
  Start-Sleep -Seconds 1
}
```

The task panels exclude probes, scrapes and unmatched paths. The two-minute traffic rate, estimated p95 to response headers and 5xx share need samples. With no traffic, latency and error ratio are undefined. Counters reset on process restart. A healthy probe alone does not validate task operations.

## Observe an incident

1. In OpsGuard run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\observe-deployflow.ps1 -WatchIncident`. Wait for the ready message.
2. In the DeployFlow terminal confirm this is the disposable instance and `GET /tasks` returns an empty list. Run `docker compose -p deployflow-opsguard stop api`.
3. Wait for the observer to report receipt by Alertmanager. Look at [Prometheus](http://127.0.0.1:9090/alerts) and [Alertmanager](http://127.0.0.1:9093). The local receiver sends no email.
4. Run `docker compose -p deployflow-opsguard start api` from DeployFlow. **Always restart it even if the observer fails.** The observer is read-only toward the application.
5. Require recovery of HTTP 200, the native counter and histogram, and clearance of the down alert in both systems. Inspect `summary.json` and `alertmanager.json` under the printed, Git-ignored incident directory.

## Diagnose the failed path

| Observation | Interpretation | First check |
| --- | --- | --- |
| `probe_success=0`, `up{job="external-http"}=1` for the target | The exporter reported a failed HTTP probe. After 30 seconds Prometheus fires `ExternalTargetDown`. | Check the host URL, API logs and port mapping. |
| `up{job="external-http"}=0` | Prometheus could not collect the probe result. After one minute it fires `ExternalTargetTelemetryMissing`. | Inspect Blackbox Exporter and the Prometheus target error. |
| Health succeeds and `up{job="external-app-metrics"}=0` for one minute | `DeployFlowMetricsMissing` warns of a broken scrape. | Check the metrics URL, content type and installed version. |

A disabled or removed target has no series. This is distinct from a configured target returning a failed scrape. The metrics warning does not detect missing individual metric families in a valid scrape. The observer checks those families separately.

## Break only the scrape

After the observer confirms a healthy baseline on port 18080, run this from OpsGuard.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\drill-metrics.ps1
```

The script changes only the dedicated metrics discovery file to request `/metrics-drill-missing`. It requires a failed scrape, a healthy HTTP probe, a firing warning in Prometheus and an active warning in Alertmanager. It checks the host directly and restores the file in a finally block even on timeout. It preserves a concurrent edit detected before restoration. Do not run two drills together.

A successful run requires a recovered scrape and cleared warning in both systems. Inspect `summary.json` and `alertmanager.json` in the printed directory under `artifacts/incidents/`. The HTTP checks are samples. They do not prove uninterrupted availability.

If the shell was killed or a concurrent change prevented restoration, inspect the target first. To restore the default lab settings, repeat the configure and observer commands above. Confirm the warning clears before retrying.

## Disconnect

Disable discovery before stopping the lab to avoid a deliberate outage alert. In OpsGuard run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\configure-external-target.ps1 -Disable -Service deployflow
```

In the dedicated DeployFlow terminal run `docker compose -p deployflow-opsguard down` when its temporary state is no longer needed. Neither command stops the bundled order API.
