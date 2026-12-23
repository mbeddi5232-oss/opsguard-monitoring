# Milestones

## M0 — Repository baseline

- [x] Define repository constraints and structure.
- [x] Add concise project, architecture, progress, learning, and runbook documentation.
- [x] Pin runtime images and dependencies.
- [x] Bind administrative UIs to loopback.

Exit criterion: the Compose model and project intent are understandable without running the stack.

## M1 — Instrumented service

- [x] Implement validated order create/read endpoints.
- [x] Export normalized request count, latency histogram, order count, and failure-state metrics.
- [x] Emit structured request and control-plane logs.
- [x] Add deterministic fault injection and unit tests.
- [x] Add a stable in-network load generator.

Exit criterion: application tests pass and metrics change under generated traffic.

## M2 — Monitoring foundation

- [x] Configure Prometheus scraping and bounded retention.
- [x] Add cAdvisor container metrics.
- [x] Provision a Prometheus data source and operational Grafana dashboard.
- [x] Add startup and live verification automation.

Exit criterion: application and container metrics are queryable and dashboard panels render meaningful data.

## M3 — Alerting and incident automation

- [x] Define traffic-gated error, latency, and availability alerts.
- [x] Configure local Alertmanager routing and inhibition.
- [x] Automate injection, alert polling, evidence collection, recovery, and resolution polling.
- [x] Execute a complete incident lifecycle and record measured results.

Exit criterion: Prometheus fires, Alertmanager receives, recovery succeeds, and the alert resolves in a single automated run.

## M4 — Validation and hardening

- [x] Add configuration and application test automation.
- [x] Validate all pinned images and configuration with Docker.
- [x] Review container privileges, exposed ports, credentials, and tracked artifacts.
- [x] Run repository hygiene and secret-pattern checks.
- [x] Create focused local commits for verified work.

Exit criterion: tests pass, limitations are accurate, and Git history separates coherent verified changes.

## M5 — Optional logging extension

- [ ] Decide whether a concrete incident question requires cross-container log queries.
- [ ] Add Loki and Grafana Alloy only if it materially improves the proven runbook.
- [ ] Keep total laptop resource use within the documented budget.

Exit criterion: logging adds diagnostic value and does not weaken core reliability. This milestone is intentionally optional.

## M6 — Portfolio polish

- [ ] Capture manually reviewed screenshots only from a successful local run.
- [ ] Add a short incident report based on generated evidence.
- [ ] Re-run the complete workflow from a clean volume state.

Exit criterion: every portfolio claim points to reproducible configuration or genuine evidence.

## M7 — Independent application integration

- [x] Add opt-in HTTP probing without replacing the bundled demo.
- [x] Separate target failure from probe telemetry failure.
- [x] Add an external-target dashboard and rule tests.
- [x] Document Windows/Docker Desktop connectivity and LaunchRadar prerequisites.
- [ ] Verify health and alert behavior against a running LaunchRadar instance.
- [ ] Add LaunchRadar request-rate, error-rate, and latency alerts only after native metrics exist and are inspected.

Exit criterion: a real LaunchRadar health failure fires in Prometheus, reaches Alertmanager, recovers through LaunchRadar's own runbook, and resolves with reviewed evidence.

## Independent DeployFlow monitoring

- [x] Preserve the existing generic target while configuring DeployFlow health and metrics.
- [x] Verify Grafana provisioning and run every panel query through its Prometheus data source.
- [x] Record a controlled API outage, Alertmanager receipt and recovery.
- [x] Test a separate broken metrics path with health still passing.
- [x] Verify rule timing, suppression and recovery with promtool.

See the [operator steps](deployflow.md). LaunchRadar remains a separate, unverified integration.

## Metrics incident automation

- [x] Require alert delivery and recovery with a successful health probe.
- [x] Test restoration on timeout, refusal of an unexpected target and preservation of a concurrent edit.
- [x] Include the isolated tests in the validation workflow.
