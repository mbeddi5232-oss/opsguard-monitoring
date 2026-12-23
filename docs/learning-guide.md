# Learning guide

## What this project is intended to teach

### Instrumentation before dashboards

Start with the questions an operator must answer:

- Is the service reachable?
- Is traffic present?
- Are requests succeeding?
- How slow are successful and failed requests?
- Is the problem in the application or its container resources?

The application exposes counters and histograms that answer those questions. Grafana only visualizes them; it does not create observability by itself.

Inspect raw metrics:

```powershell
Invoke-WebRequest http://127.0.0.1:8080/metrics | Select-Object -Expand Content
```

### Counter rates and error ratios

Counters only increase. `rate(counter[1m])` estimates per-second change over the last minute. An error ratio divides the 5xx request rate by the total request rate:

```promql
sum(rate(opsguard_http_requests_total{route="/api/orders",status=~"5.."}[1m]))
/
clamp_min(sum(rate(opsguard_http_requests_total{route="/api/orders"}[1m])), 0.001)
```

`clamp_min` prevents division by zero. A separate request-rate condition prevents a single failure at very low traffic from paging.

### Histograms and percentiles

The service records latency in fixed buckets. Prometheus aggregates bucket rates and estimates p95 with `histogram_quantile`. The dashboard groups only by `le`, producing a service-wide percentile. In a multi-instance production service, retain dimensions such as cluster or region only when they support a decision.

### Alert lifecycle

An alert moves through inactive, pending, and firing states. The expression must remain true for the configured `for` duration before firing. Prometheus sends firing and resolved state to Alertmanager, which groups and routes notifications.

This project verifies delivery through both APIs. A dashboard color change alone is not evidence that alert routing works.

### Investigation order

Use a fixed triage sequence:

1. Validate the alert and its labels.
2. Check the target's `up` metric.
3. Confirm traffic volume and error ratio.
4. Check latency for correlated dependency behavior.
5. Check container CPU and memory for saturation.
6. Inspect request logs around the alert start time.
7. Apply the documented recovery and observe fresh traffic.
8. Confirm the rolling window clears and the alert resolves.

This avoids jumping from an alert directly to a restart without understanding the signal.

### Docker Desktop boundaries

Linux containers run inside Docker Desktop's managed Linux VM. cAdvisor sees container and VM-facing cgroup data. It does not provide full Windows host observability. Installing another exporter inside Compose would not change that boundary.

### Synthetic probes versus application instrumentation

A Blackbox Exporter probe answers whether a URL is reachable, which status it returned, and how long that single probe took. It does not observe the application's real request population. Therefore `probe_success` supports an availability alert, but it cannot produce a trustworthy user-request error ratio.

Prometheus can scrape an independent application's native `/metrics` endpoint through a separate job. Request-rate, error-rate, and latency alerts become valid only after those counters and histograms exist, their labels are bounded, and real traffic exercises them.

## Exercises

1. Change failure mode to 10% and explain why the critical alert should stay inactive.
2. Set `delay_ms` to 1000 with `error_rate` zero and observe the latency alert.
3. Stop only `sample-service` and trace `OrderServiceTargetDown` through inhibition and recovery.
4. Reduce traffic below one request per second and confirm the high-error alert is gated.
5. Compare theoretical detection time with the value recorded in `summary.json`.
6. Explain why request IDs must not be Prometheus labels but are useful in logs.
7. Configure a local external target, then explain the difference between `probe_success == 0` and `up{job="external-http"} == 0`.

## Interview defense

Be prepared to explain:

- why rate windows and `for` durations delay detection;
- why alerts require a minimum traffic gate;
- why p95 uses histogram buckets rather than averages;
- why the admin failure endpoint is acceptable only inside the local boundary;
- why cAdvisor is privileged and what risk that creates;
- why Loki and Node Exporter were excluded;
- what evidence proves the alert path worked end to end;
- what would change for multiple application replicas or a production environment.

## Explain the DeployFlow exercise

Compare the three signals in the [DeployFlow dashboard](http://127.0.0.1:3000/d/opsguard-deployflow).

- `up{job="external-http",service="deployflow"}` describes the collection of a Blackbox probe result.
- `probe_success{service="deployflow"}` describes the target HTTP check itself.
- `up{job="external-app-metrics",service="deployflow"}` describes Prometheus reading the native application metrics.

In the outage, the exporter kept answering even when the application stopped. In the metrics-only drill, the application kept serving requests while its configured scrape URL returned 404. Only the first incident should page for availability. Review [both scenarios](deployflow.md) and explain why a zero 5xx rate alone cannot prove that a stopped service is healthy.

## When health stays green

Try [the scrape drill](deployflow.md#break-only-the-scrape). Before running it, predict the values of probe_success for the health check and up for the application scrape. Compare them at the time of the warning. Look at the scrape URL in Prometheus Targets before restarting any service. A broken monitoring path can hide request counts and latency even while the application responds normally.
