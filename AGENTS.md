# Flowatt working conventions

- Read README and docs/adr/001-实施基线.md before changing platform boundaries.
- Core only imports Foundation. IOKit stays in Platform and the C bridge.
- Keep app, helper and shared XPC protocol boundaries. No arbitrary SMC write API.
- No network calls, telemetry, persisted monitoring history or persistent forced fan state.
- Swift 6 strict concurrency. Explain every unchecked Sendable synchronization boundary.
- Build/run: ./script/build_and_run.sh. Checks: ./script/check.sh.
- Default ad-hoc signing is a monitoring build. Preserve ignored Config/Local.env.
- Record actual hardware/UI evidence in docs/验收记录.md; simulated tests do not establish hardware support.
- Do not claim 24-hour, fan-write or signing acceptance tests passed unless actually performed.
