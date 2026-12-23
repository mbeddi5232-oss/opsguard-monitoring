# Progress log

## 2026-11-02 — Repository baseline and implementation

Completed:

- Created the initial repository structure in an empty workspace.
- Implemented the instrumented order API and controlled failure mode.
- Added continuous realistic traffic, Prometheus, Alertmanager, Grafana, and cAdvisor.
- Provisioned a triage-focused dashboard and three actionable alert rules.
- Added PowerShell automation for startup, validation, incident evidence, recovery, and teardown.
- Documented architecture, decisions, security boundary, learning objectives, and the runbook.

Verification state:

- Docker Desktop Linux engine was started and all six containers reached running state.
- Prometheus, Alertmanager, and Grafana configuration loaded successfully.
- Prometheus scraped itself, the sample service, and cAdvisor as healthy targets.
- All 9 application tests passed in the pinned Python image.
- Two controlled incident runs completed. The final Debian Trixie run fired after 60.2 seconds, reached Alertmanager, and resolved 50.2 seconds after recovery.
- Final investigation recorded 100% errors, 2.21 requests/s, 232 ms p95, target `up=1`, and active failure mode.
- Post-recovery traffic reached 3.93 successful requests/s with a zero 503 rate over the one-minute query window.
- A runtime resource snapshot used approximately 500 MB across the stack. Grafana used about 320 MB, so its original 384 MB cap was raised to 512 MB to avoid an unnecessarily narrow margin.

Evidence:

- Reviewed report: `docs/incident-report-2026-11-02.md`
- Local raw final run: `artifacts/incidents/20261102-222300/`

Security and hygiene checks:

- Published ports resolve to `127.0.0.1`; the application runs as UID/GID 10001 with `no-new-privileges`.
- cAdvisor is the only privileged container and has no published port.
- Placeholder, diff-whitespace, and assignment-like secret-pattern scans passed.
- Docker Scout found no critical vulnerabilities. Switching the application base from Debian Bookworm to Trixie reduced reported high findings from 15 to 7.
- The remaining scan consists of one zlib record, five records for msgpack and urllib3 vendored inside pip, and one setuptools SBOM false positive. Runtime reachability and per-finding remediation are documented in `docs/security-review.md`; none is reachable through the current application request path.

Risks found during implementation:

- In-memory failure state and metrics are process-local. The initial two-worker design was corrected to one worker with four threads so injection and scraping are deterministic. Multiple workers remain a documented future design change.
- cAdvisor behavior depends on Docker Desktop's VM filesystem and device mappings.
- Provisioning syntax must be validated against the pinned Grafana release.

Evidence policy:

- `artifacts/incidents/` is ignored by default.
- A successful script run creates raw Prometheus and Alertmanager responses, query results, service logs, injection/recovery payloads, and a measured summary.
- No screenshot or incident result is recorded until it exists locally.

## 2026-11-07 — External target foundation

Implemented:

- Added an unexposed Blackbox Exporter for opt-in HTTP health probes.
- Added Git-ignored Prometheus file discovery for external health URLs and optional native metrics endpoints.
- Added separate alerts for a failed target probe and missing probe telemetry.
- Added a provisioned external-target dashboard without changing the original order API dashboard.
- Added a defensive PowerShell configuration script and a LaunchRadar-specific local integration guide.

Verification state:

- Repository and monitoring configuration were audited before implementation.
- `docker compose config`, both Grafana dashboard JSON checks, Prometheus configuration and five-rule validation, Prometheus rule unit tests, Alertmanager configuration, and all 9 application tests passed.
- The seven-container stack started successfully. Prometheus scraped the existing demo targets and the new Blackbox Exporter, while the original application and container metric checks still passed.
- A Docker Desktop host-gateway self-test returned HTTP 200 with `probe_success=1`. Switching the generated target to an unused port produced `probe_success=0` with probe telemetry still `up=1`; `ExternalTargetDown` fired after 60.9 seconds, reached Alertmanager, and resolved 30.9 seconds after the healthy target was restored.
- The missing-telemetry alert passed its rule unit test. A separate live exporter-stop test was blocked before execution by command safety policy, so no live claim is made for that alert.
- LaunchRadar's repository and runtime were not inspected or modified. No successful LaunchRadar probe, native metric, alert, or recovery is claimed.

Remaining work:

- Confirm LaunchRadar exposes a dependency-aware health route and uses a non-conflicting loopback host port.
- Start both projects, validate the probe target, and exercise a safe LaunchRadar-side outage and recovery.
- Inspect native application metrics before defining any LaunchRadar request error-rate or latency rule.

## 2026-12-23 — Independent DeployFlow integration

Local Windows Docker Desktop exercise with the instrumented DeployFlow checkout at `127.0.0.1:18080`. Prometheus used the host gateway and its own discovery files. The generic target files remained empty. Alertmanager used the local null receiver.

### Verification

- `scripts/test.ps1` validated Compose, all dashboard JSON files, Prometheus configuration, six rules, promtool rule tests, Alertmanager configuration and nine sample-service tests. The initial check warned that optional target files had not yet been generated. The configured rerun passed.
- Both active Prometheus targets reported up. The Blackbox health probe returned HTTP 200 and the observer confirmed the native request counter and histogram.
- Grafana initially mounted the new JSON without loading the dashboard. Changed the provider to 15-second polling and restarted only Grafana. The dashboard API then returned all eight panels. All ten queries executed through the Grafana Prometheus proxy after the CRUD smoke test and a short series of GET /tasks requests. All returned series. These were laboratory requests, not production traffic.
- `scripts/verify-stack.ps1` passed, including dashboard provisioning, bundled sample traffic and container metrics. The second project stays optional.

### Controlled outage

Raw evidence, intentionally Git-ignored: `artifacts/incidents/deployflow-20261223-171941-972/`. The observer used `-WatchIncident`. The operator stopped and restarted only the empty `deployflow-opsguard-api-1` demo container.

| Event | UTC | Observation |
| --- | --- | --- |
| Baseline | 17:19:41.980 | HTTP 200, probe and scrape successful |
| Stop requested | 17:19:43.217 | Dedicated container only |
| First observed failed probe | 17:19:48.043 | Exporter up, probe failed, native scrape down |
| ExternalTargetDown observed firing | 17:20:24.222 | About 41.0 s after stop command |
| Alertmanager receipt observed | 17:20:24.353 | Matching service and instance |
| Start requested | 17:20:26.029 | Same container |
| Recovery verified | 17:20:39.496 | HTTP 200, native metrics and both alert checks clear, about 13.5 s after start command |

Observation intervals include Docker startup or shutdown, scraping, evaluation and polling. They are not guaranteed detection or recovery times.

### Metrics-only incident

Raw evidence: `artifacts/incidents/deployflow-metrics-20261223-172127/`. At 17:21:27 UTC the local metrics target was changed to `/metrics-drill-missing`. At 17:22:59 the observer confirmed `DeployFlowMetricsMissing` firing and received by Alertmanager. The health endpoint returned 200, probe success was 1, native scrape was 0 and there were no availability alerts for DeployFlow. The correct `/metrics` target was restored and collection and alert clearance were verified at 17:23:30 UTC.

The [runbook](deployflow.md) reproduces both checks. No changes to LaunchRadar and no external delivery claims.

## Automated metrics failure, 23 December 2026

On Docker Desktop, `scripts/drill-metrics.ps1` first stopped before injection because Windows PowerShell converted a null backup path to an empty string. Passing a typed null fixed the atomic replacement. In the successful run, injection started at 19:17:48 UTC. At 19:19:28 the script observed a failed scrape, a successful health probe, a firing DeployFlowMetricsMissing alert and an active warning in local Alertmanager. Direct health returned 200. The script restored the target at 19:19:28 and confirmed recovery and clearance at 19:19:59. These are observation times for one local drill.

`scripts/test.ps1` passed Compose validation, dashboard parsing, promtool configuration and rule tests, amtool verification, the application test build and three isolated script tests. Those tests use a fixture to exercise timeout, unexpected target and concurrent edits. Only the live drill above demonstrates real alert delivery. `scripts/verify-stack.ps1` and `scripts/observe-deployflow.ps1` then passed.
