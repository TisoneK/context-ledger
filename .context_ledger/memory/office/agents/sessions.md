# Agent Sessions (append-only within the current office)

One entry per agent session in the **current office**, newest at the bottom.
Never edit or delete past entries — append corrections instead. This is not
append-only *forever*: when the office reaches `office_size` sessions (or a
milestone), `ledger-history close` freezes this whole office verbatim into
`.context_ledger/history/office-<NNN>/` (roster, registry, notes, logs —
nothing trimmed), writes the permanent accomplishments record
`.context_ledger/history/office-<NNN>.md`, and opens a fresh empty office
here. Closed offices in `history/` and `archive/` are never read at session
start. Before closing, note which open threads still matter — they are
re-seeded into the new office explicitly, and nothing else carries over.

---
## 2026-12-05 — Session 1
- **Agent:** Dara | **Model:** deepseek/deepseek-v4.1-flash:free | **Platform:** Windows 11 (10.0.26100), native checkout at `C:\Users\tison\Dev\context-ledger` | **Role:** engineer | **Core:** 2.5.1
- **Task:** Fix the reported Windows defect — bare `ledger-sync status`/`update`/`migrate` dying with `PropertyNotFoundException: The property 'Count' cannot be found on this object` — and ship it as a PATCH, without letting the fix widen into a rewrite.
- **Commits:** 2 (bf6aea4..0c8b871)
- **Outcome:** done — core 2.5.1 shipped and self-hosted. Root cause: an if-expression emitting an empty `@()` collapses to `$null`, and `$null` bound to a `[string[]]` parameter stays `$null`, so strict-mode `.Count` threw on the zero-flag path every command starts with. Fixed with `@($Rest)`, a null guard, and `@(Get-Content)` for the help text. Dogfooding the first structured-codename office surfaced three more silent gaps the same PATCH closes: the sh guard's heartbeat scan globbed only `S*` (no session ever registered for `OF<oo>SS<ss>`, so no heartbeat, no trailer, no "several sessions live" warning), the ps1 reminder fallback `[void]`-ed its own output and exited 1, and its board filter hid structured rows. `manifest` also hashed raw bytes while `verify` hashed CR-stripped content, so a CRLF checkout's manifest disagreed with verify and with every LF checkout. Windows suite: **161 passed, 0 failed** (was 9 failures, all fixture/channel artifacts the run exposed and fixed).
- **Open items:** none actionable. Recorded in `flaws/log.md` for the record: (1) the three silent port defects above, (2) the provenance fixture assuming a bare repo's HEAD is `main`. `core.lock` shows `installed_kind=local` / `source_state=ahead` — this host self-hosted before pushing; the next `ledger-sync update` will record the published commit instead.
- **Notes:** none
- **Report:** none
- **Addendum (same session, after the push):** the first `ledger-sync status` re-probed origin and rewrote `source_*` to `in-sync` at `61bb127` (2.5.1), so no `update` was needed to record the published commit; `installed_*` still records the local self-host at `bf6aea4`, which is what actually happened.
- **Addendum (follow-up the same session, core 2.5.2 — the defect 2.5.1 left open):** the supervisor pushed back on closing the flaw: 2.5.1 fixed the crash, but the exit gate still scored a step it could not execute as PASSED, so the path that let a dead peer linger five days stayed open. On a host with `git.exe` and no `sh` on PATH, every ps1 port that delegates to the sh edition skipped and exited 0 (`ledger-guard.ps1 exit-check` printed "skipped"; `ledger-gates.ps1` ran `sweep --apply` as a bare statement), and the gate printed `GATE PASSED` over a sweep that never ran — the sh edition had the same dropped status (`[ -f ... ] && sh ... sweep`, no `|| _failed`). 2.5.2: a `Resolve-Sh` resolver in the guard, mem and sync ports (PATH, then `git --exec-path` walked to `<git>/bin` or `<git>/usr/bin`, then `$env:LEDGER_SH`); `exit-check` FAILS with an actionable message when no sh exists; both editions count a failed or unrunnable `sweep --apply` as a failed check; `ledger-sync verify` fails its sh-port parse instead of skipping it. Also fixed a `prune --apply` splitter bug found while closing out: a log ending with `<!-- TEMPLATE ... -->` had the template absorbed by the last entry and moved into `archive.md` (it happened to `flaws/log.md`, restored verbatim). Windows suite: **164 passed, 0 failed**, including three new regressions (exit-check resolves the sh beside git; exit-check fails with no sh anywhere; the ps1 exit gate fails and never prints `GATE PASSED` when its sh-backed steps cannot run).

<!-- TEMPLATE — copy below the last entry and FILL IN every placeholder:
---
## YYYY-MM-DD — Session N
- **Agent:** <name> | **Model:** <model id> | **Platform:** <machine/sandbox + OS> | **Role:** <engineer, or overlay from .context_ledger/core/roles/> | **Core:** <version from .context_ledger/core/VERSION>
- **Task:** <what this session set out to do>
- **Commits:** <count> (<first-sha>..<last-sha>)
- **Outcome:** <done / partial / blocked — one line>
- **Open items:** <pointers into tasks/backlog.md (actionable) or tasks/parking-lot.md (findings/questions), or "none">
- **Notes:** .context_ledger/memory/office/sessions/<date>-<N>/notes.md  (or "none")
- **Report:** .context_ledger/memory/office/reviews/YYYY-MM-DD-review.md
-->
