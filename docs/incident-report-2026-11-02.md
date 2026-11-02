# Verified incident report — 2026-11-02

## Summary

A controlled payment-dependency failure was injected into the local order API. Prometheus detected the sustained 5xx rate, Alertmanager received the firing alert, investigation data isolated the problem to the application failure path, and disabling fault injection restored successful requests. Prometheus subsequently resolved the alert.

This report is derived from the final Debian Trixie runtime evidence in `artifacts/incidents/20261102-222300/`. Raw evidence remains local and ignored by Git because it includes runtime-specific paths and verbose service logs.

## Timeline

| Event | UTC time | Elapsed |
| --- | --- | --- |
| Failure mode enabled | 2026-11-02 22:23:01 | 0 s |
| `OrderServiceHighErrorRate` firing | 2026-11-02 22:24:01 | 60.2 s detection |
| Recovery applied | 2026-11-02 22:24:01 | 0.4 s after evidence capture |
| Alert resolved | 2026-11-02 22:24:52 | 50.2 s after recovery |

## Injection

- Error rate: 100%
- Added dependency latency: 200 ms
- Background traffic: one sequential order request every 250 ms, excluding response time

## Investigation evidence

At the firing point:

| Signal | Measured value | Interpretation |
| --- | --- | --- |
| Order request rate | 2.21 requests/s | Above the 1 request/s alert gate; reduced by injected delay |
| Order 5xx ratio | 100% | Above the 25% critical threshold |
| Order p95 latency | 232 ms | Consistent with the injected 200 ms delay |
| Prometheus target `up` | 1 | Process and metrics endpoint remained reachable |
| `opsguard_failure_mode` | 1 | Controlled dependency fault was active |

Alertmanager's API contained `OrderServiceHighErrorRate` with `severity=critical` and `service=order-api`. The service log contained the failure-mode transition and repeated 503 request completions.

## Recovery verification

Failure mode was set to false with error rate and delay reset to zero. After the rolling one-minute rate window cleared:

- Prometheus had no pending or firing `OrderServiceHighErrorRate` alert.
- Alert resolution completed 50.2 seconds after recovery.
- The post-recovery one-minute successful request rate reached 3.93 requests/s.
- The post-recovery one-minute 503 request rate returned to zero.

## Result

The complete incident → alert → investigation → recovery → resolution path passed on the final Trixie-based image. An earlier Bookworm-based trial also passed but is not used as the final runtime claim. This is evidence for the specified environment, not a production availability claim or a guarantee across Docker Desktop versions.
