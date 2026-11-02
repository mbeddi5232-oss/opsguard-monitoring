# Architecture

## Problem statement

OpsGuard answers a bounded operations question: can an engineer recognize and recover from a sustained error-rate incident in a containerized order service using only local, reproducible tooling?

The design favors a single coherent signal path over broad tool coverage:

```text
load-generator -> order API -> Prometheus metrics -> alert rule -> Alertmanager
                         |                |
                         +-> JSON logs    +-> provisioned Grafana dashboard

Docker engine -> cAdvisor -> Prometheus -> Grafana container panels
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

Compose caps the stack at roughly 2 GB of container memory and 2.75 CPUs. A verified idle/low-traffic snapshot used about 500 MB in total; Grafana was the largest consumer at roughly 320 MB. Prometheus has the largest allowance because it stores time-series data. These are guardrails for a 16 GB development laptop, not production capacity settings.

## Deferred scope

Loki and a log collector are deferred. Docker JSON logs already support the investigation requirement, and adding a second storage path before the metric/alert lifecycle is proven would increase memory, configuration, and failure modes. Loki becomes justified only after the core workflow is repeatable and a concrete log query improves diagnosis.

Ansible is also excluded. Compose is already the correct reproducible interface for a single local Docker Desktop host; configuration management would add ceremony without another managed host.
