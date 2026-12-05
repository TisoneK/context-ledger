# Office 001 - accomplishments record (permanent)

- Opened: 2026-09-10
- Closed: 2026-12-05
- Sessions: 20

The frozen office lives at history/office-001/ until it is zipped into archive/office-001.tar.gz. This record stays in history/ forever - even after the tarball is garbage-collected, the office is never forgotten. Not read at session start; deliberate lookback only.

## Accomplished

- Bootstrapped this repo as its own ledger host (protocol 0.22.0) and evolved the protocol to 2.5.0 over 20 sessions - a self-hosted release line, every version released here and pushed.
- Office lifecycle: one live unnumbered `memory/office/`, frozen verbatim at close, with a permanent record per office and the door trigger that closes a full office at check-in (1.0.0, 1.1.0). Roster Status columns, log compaction and `ledger-mem check` linkage followed.
- The weak-agent floor moved to the front door and the reading order got cheap: numbered kickoff phases, the `STATE.md` digest, playbook extraction, and `AGENTS.md`/`CLAUDE.md` routers (2.0.0-2.0.3); check-in-before-reading restated at every layer after cutting it caused a real collision.
- Gate integrity and enforcement: captured gate verdicts (1.0.1-1.0.3), then the prompt-time guard, pre-commit gate hook, push/CI checks, per-session identity + heartbeat, `push-check`, `exit-check`, `audit`, and the stale-row sweep (2.1.0-2.5.0).
- Backlog and memory hygiene: the backlog became a capped queue separate from the parking lot (1.2.0); memory is written for an LLM (terse, factual); PATCH is the default for a defect fix and related fixes batch into one release (2.3.3, 2.4.0).
- Windows/PowerShell first-class: all sh tools gained ASCII-only `.ps1` ports with parse/encoding verification (2.0.4 and later), and the `.cmd` launchers work on a stock machine with no execution-policy setup.
- Sandbox persistence: the 12-tier survival probe, the persistence matrix and the reset-recovery playbook shipped as core 2.2.1 guidance.
- Live dogfood beyond this repo: a sibling cohort with pre-allocated codenames built the public `rewind` repo (244 tests) on the 2.3.1 cohort mechanics.
- Test suite grew from 0 to 128 tests in `tests/run-tests.sh` (sh + ps1 parity, scratch-office harness).

## Decisions still in force

- Every session checks in before the deep read; a full office closes at the door, is frozen verbatim, and is never trimmed. The permanent record is the bridge between offices.
- The backlog is a capped (~20) queue of actionable work only; findings, questions and someday items live in the parking lot; done = delete the row.
- A defect fix ships as a PATCH; related defects batch into one release rather than a version bump per change.
- The parent agent is a manager (goal, interface, quality bar), not a step-by-step procedure; agents self-name and are supervised for drift.
- `sh` is the reference implementation; `.ps1` ports must be pure ASCII, parse on 5.1 and 7, and match behavior - help-text byte parity remains an open package decision.
- Memory is written for an LLM: terse, factual, no narrative padding; append-only logs compact only by mechanical rules.
- A push is the only durable write; sync must never fail a session, and recovery beats a hard stop.

## Open threads

Actionable (re-seeded into the new office's backlog):
- Windows runtime pass of the PowerShell halves: `ledger-guard.ps1`/`ledger-gates.ps1` (install, status, remind, tool-check with JSON on stdin, marker-tree equality) have never run on a Windows host, and the `ledger-sync.ps1` pass is only partly done.
- Rules digest: generate one per-turn digest that carries project overrides into the guard reminder, so an agent reading only its entry file does not miss scattered rules.
- GitHub repo About description should match the README tagline.

Recorded, not re-seeded (parking-lot findings / open questions / someday):
- Fleet-flaw harvest triage: 42 hand-harvested flaws from 10/10 fleet repos (2026-11-26) are still untriaged; the harvest can be re-run with `ledger-sync harvest` and triaged into backlog rows and releases.
- `ledger-mem lint --tree` has no exclusion for this repo's own self-documenting product files (845 false positives).
- The `.ps1` ports' user-visible text still diverges from the sh ports (131 diff lines after em-dash normalization); byte parity is a package decision, not a bug.
- A consumer reported `ledger-sync verify` diagnosing a CRLF-only working-tree difference as tampering; not reproducible on 2.0.4 in any engine, so it remains a question.
- `gates.conf` has no project commands, so the package test suite is enforced by README discipline, not by a gate.
- `core.lock` records absolute `source_path`/`installed_path` values from the machine that ran status/update (noisy, harmless).
- Deferred: a secrets-mode guard warning on group/world-readable `memory/secrets/` files.
- Someday: an atomic `ledger-checkin` script.
- The zero-flag `ledger-sync.ps1` crash (`status`/`update`/`migrate` failing on a null `.Count` on Windows) was found at this close and is fixed in 2.5.1 by the closing session.
