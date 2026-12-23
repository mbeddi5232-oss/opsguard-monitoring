# Architecture

## Problem statement

OpsGuard answers a bounded operations question: can an engineer recognize and recover from a sustained error-rate incident in a containerized order service using only local, reproducible tooling?

The design favors a single coherent signal path over broad tool coverage:

```text
load-generator -> order API -> Prometheus metrics -> alert rule -> Alertmanager
                         |                |
                         +-> JSON logs    +-> provisioned Grafana dashboard

Docker engine -> cAdvisor -> Prometheus -> Grafana container panels

independent app health URL -> Blackbox Exporter -> Prometheus -> external-target dashboard and alerts
independent app /metrics (optional) -------------> Prometheus
```

## Components

### Order API

The Flask application exposes:

- `POST /api/orders` for realistic validated traffic.
- `GET /api/orders/<id>` for a basic read path.
- `GET /health` for container health.
- `GET /metrics` for Prometheus exposition.
- `GET|PUT /admin/failure-mode` for bounded local fault injection.

Request count is labeled by method, normalized route, and status. Latency is a histogram labeled only by method and normalized route. Order IDs and request IDs never become metric labels, which prevents unbounded cardinality. Logs include request ID, route, status, and duration as JSON.

Gunicorn runs one process with four threads. Both the failure controller and default Prometheus registry are process-local, so multiple workers would create inconsistent injection and scrape results. This is a deliberate lab constraint, not a production scaling pattern.

### Monitoring path

Prometheus scrapes the application, itself, and cAdvisor every five seconds. The short interval makes the demo responsive without creating high resource use. Data retention is capped by both time and size.

Grafana loads one immutable dashboard from disk. Its panels directly support triage:

- target availability;
- one-minute error ratio;
- request rate split by status;
- p50 and p95 latency;
- injected failure state;
- container CPU and working-set memory.

Alertmanager has no external receiver. It still exercises Prometheus-to-Alertmanager delivery, grouping, inhibition, API inspection, and resolution. External paging would introduce credentials and a third-party dependency without improving the local learning objective.

### Container metrics

cAdvisor reads Docker and Linux VM data through privileged access and read-only mounts. This is a conscious local-only trade-off. It is isolated from host ports and the stack does not claim that cAdvisor observes native Windows processes.

Node Exporter is excluded because the Linux container would report Docker Desktop VM metrics. A Windows Exporter deployment would require a separate privileged host installation and broader scope.

### External application path

Blackbox Exporter implements the Prometheus multi-target exporter pattern for opt-in HTTP targets. Target definitions use Prometheus file discovery and are generated locally, so LaunchRadar remains an independent Compose project and no application URL is hardcoded into the versioned Prometheus configuration.

On Docker Desktop for Windows, the exporter reaches a loopback-published application through `host.docker.internal`. The exporter has no published host port and receives a read-only probe configuration. Prometheus separately scrapes the exporter itself so exporter health and target health are distinguishable.

Native application metrics use a second, empty-by-default file-discovery job. This separation prevents a successful HTTP health probe from being misrepresented as request instrumentation. The bundled order API dashboard and incident path do not depend on either external discovery file.

## Failure and recovery model

The load generator sends approximately four valid orders per second. Failure mode adds 200 ms latency and returns 503 for a configurable fraction of order requests. The standard incident uses a 100% error rate so the threshold crossing is deterministic.

The alert protects against noisy low-volume ratios with two conditions:

```promql
error_ratio > 0.25
and request_rate > 1
```

The one-minute rate and 30-second hold mean detection is intentionally not immediate. Recovery also takes time because old failures must age out of the range vector. The automation records both measured durations rather than asserting theoretical values.

## Security boundary

- Every published port binds to `127.0.0.1`.
- The application runs as UID/GID 10001 with `no-new-privileges`.
- Prometheus, Alertmanager, and Grafana use `no-new-privileges`.
- Grafana is anonymous Viewer-only, has sign-up disabled, and does not create an admin account.
- No credentials or notification secrets are required.
- Configuration mounts are read-only.
- cAdvisor is the exception: it needs privileged container and engine access. It has no host port and must not be reused unchanged on an untrusted or shared machine.

## Resource model

Compose caps the stack at roughly 2.1 GB of container memory and 3 CPUs. The previously verified six-container stack used about 500 MB at idle/low traffic; no updated measurement including Blackbox Exporter has been recorded. Prometheus has the largest allowance because it stores time-series data. These are guardrails for a 16 GB development laptop, not production capacity settings.

## Deferred scope

Loki and a log collector are deferred. Docker JSON logs already support the investigation requirement, and adding a second storage path before the metric/alert lifecycle is proven would increase memory, configuration, and failure modes. Loki becomes justified only after the core workflow is repeatable and a concrete log query improves diagnosis.

Ansible is also excluded. Compose is already the correct reproducible interface for a single local Docker Desktop host; configuration management would add ceremony without another managed host.

## DeployFlow integration

```text
Blackbox Exporter -> host.docker.internal:18080/health  -> DeployFlow API
Prometheus        -> host.docker.internal:18080/metrics -> DeployFlow process registry
Prometheus        -> Blackbox Exporter /probe           -> probe result
Grafana           -> Prometheus                         -> task and availability panels
Prometheus        -> Alertmanager                       -> local receipt and clearance
```

DeployFlow and OpsGuard share no Docker network, volume or service startup dependency. The opt-in discovery files `deployflow-http.json` and `deployflow-metrics.json` coexist with the existing generic pair. Only configuration is written locally. The [observer](../scripts/observe-deployflow.ps1) reads monitoring APIs and stores evidence locally. It never controls DeployFlow.

Grafana polls the mounted dashboard directory every 15 seconds because Windows bind mounts may miss file change notifications. Data is refreshed independently by the dashboard. Request rate and latency use only task route counters and histogram buckets, not synthetic requests to the health endpoint.
