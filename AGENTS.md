# Repository instructions

## Scope

- Work only inside this repository.
- Keep OpsGuard focused on local observability, incident detection, investigation, and recovery.
- Do not add cloud deployment, CI/CD platform code, or unrelated infrastructure.

## Engineering rules

- Prefer the smallest maintainable implementation that supports a verified operational demo.
- Bind host-facing services to `127.0.0.1` by default.
- Pin container images and application dependencies.
- Never commit credentials, generated runtime data, or fabricated evidence.
- Treat `artifacts/incidents/` as generated evidence; only commit deliberately reviewed summaries.
- Update `docs/progress.md` and `docs/learning-guide.md` when a milestone changes.
- Run `docker compose config`, application tests, and configuration checks before committing.

## Operational conventions

- Use `docker compose` and the fixed project name `opsguard`.
- Use PowerShell scripts as the primary Windows/Docker Desktop interface.
- Keep alert expressions in `monitoring/prometheus/rules/alerts.yml` and dashboard queries aligned with them.
- An incident is verified only when Prometheus fires the alert, Alertmanager receives it, recovery is applied, and the alert resolves.
