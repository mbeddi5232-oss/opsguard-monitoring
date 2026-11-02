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
- The remaining scan consists of one unfixed Debian zlib finding plus six Python package findings for `msgpack`, `setuptools`, and `urllib3`. Those three packages are not present in `python -m pip list` inside the running application container, so the discrepancy is retained as a scanner/SBOM limitation rather than silently ignored.

Risks found during implementation:

- In-memory failure state and metrics are process-local. The initial two-worker design was corrected to one worker with four threads so injection and scraping are deterministic. Multiple workers remain a documented future design change.
- cAdvisor behavior depends on Docker Desktop's VM filesystem and device mappings.
- Provisioning syntax must be validated against the pinned Grafana release.

Evidence policy:

- `artifacts/incidents/` is ignored by default.
- A successful script run creates raw Prometheus and Alertmanager responses, query results, service logs, injection/recovery payloads, and a measured summary.
- No screenshot or incident result is recorded until it exists locally.
