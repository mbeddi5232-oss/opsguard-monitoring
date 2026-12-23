# Order API incident runbook

For the independent API outage and metrics collection exercise, use the [DeployFlow runbook](deployflow.md).

## Scope

This runbook covers these alerts:

- `OrderServiceHighErrorRate`
- `OrderServiceHighLatency`
- `OrderServiceTargetDown`

The environment is a local Docker Compose lab. Do not apply the failure-control commands to an unrelated service.

## 1. Confirm alert state

Open Prometheus alerts at http://127.0.0.1:9090/alerts and Alertmanager at http://127.0.0.1:9093.

CLI check:

```powershell
Invoke-RestMethod http://127.0.0.1:9090/api/v1/alerts |
  ConvertTo-Json -Depth 10
```

Record alert name, state, start time, severity, and service label. A pending alert has not yet met its `for` duration.

## 2. Check reachability

```powershell
Invoke-RestMethod http://127.0.0.1:8080/health
docker compose ps
```

PromQL:

```promql
up{job="sample-service"}
```

- `up == 0`: follow the target-down path.
- `up == 1`: continue with request behavior.

## 3. Quantify traffic, errors, and latency

Run these expressions in Prometheus or use the OpsGuard dashboard:

```promql
sum(rate(opsguard_http_requests_total{route="/api/orders"}[1m]))
```

```promql
sum(rate(opsguard_http_requests_total{route="/api/orders",status=~"5.."}[1m]))
/
clamp_min(sum(rate(opsguard_http_requests_total{route="/api/orders"}[1m])), 0.001)
```

```promql
histogram_quantile(
  0.95,
  sum by (le) (rate(opsguard_http_request_duration_seconds_bucket{route="/api/orders"}[2m]))
)
```

Check `opsguard_failure_mode`. A value of one means the local fault injector is active.

## 4. Check resource pressure

Use the container CPU and working-set panels. Confirm whether the application is CPU-throttled, approaching its 192 MB memory limit, or restarting:

```powershell
docker compose ps
docker stats --no-stream
```

High 5xx with normal resource use and elevated injected latency points to the simulated dependency path, not container saturation.

## 5. Inspect logs

```powershell
docker compose logs --since 10m sample-service
```

Look for:

- `failure_mode_changed` with `enabled:true`;
- `request_completed` events for `/api/orders` returning 503;
- duration near the configured synthetic delay;
- worker crashes or restarts, which indicate a different failure.

## 6. Recover

Disable the lab failure mode:

```powershell
$body = @{ enabled = $false; error_rate = 0; delay_ms = 0 } | ConvertTo-Json
Invoke-RestMethod -Method Put -Uri http://127.0.0.1:8080/admin/failure-mode `
  -ContentType application/json -Body $body
```

If the target is down, inspect `docker compose ps` and service logs before restarting it. Use:

```powershell
docker compose up -d sample-service
```

Do not remove volumes or restart the complete monitoring stack during investigation because that destroys useful state.

## 7. Verify recovery

Confirm new order requests return 201 in logs and that `opsguard_failure_mode` is zero. Wait for the one-minute error window to clear. The alert should transition to resolved in Prometheus and disappear from active Alertmanager alerts.

Run the full automated proof when appropriate:

```powershell
./scripts/simulate-incident.ps1
```

Review the generated `summary.json`, raw alert responses, investigation metrics, and logs before using them as portfolio evidence.

## Escalation and limitations

This lab has no external on-call integration. If failure mode is already disabled and errors continue, preserve logs and metrics, check worker state, and rebuild the application image. An error that cannot be reproduced or explained must be documented as unresolved rather than attributed to a dependency without evidence.
