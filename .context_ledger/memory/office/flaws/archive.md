# Flaws Log — archive (verbatim moves from log.md)

Entries below were explicitly marked `RESOLVED` / `superseded` / fixed in
the live log and moved here verbatim (no edits), per the log's pruning
rule (`ledger-mem prune --apply`). Startup reads only the live log; this
archive stays in git, grep-able.

## 2026-12-05 — Dara / deepseek-v4.1-flash:free (Session 1)

- **Flaw:** the PowerShell ports failed silently in three ways: (1) every
  zero-flag `ledger-sync` command (`status`, `update`, `migrate`) died with
  `PropertyNotFoundException: The property 'Count' cannot be found on this
  object` and printed nothing, while every flagged invocation worked; (2)
  `ledger-guard.ps1 remind` discarded the reminder it had just built and exited
  1 when no `sh` was on PATH; (3) that fallback's board filter matched only
  legacy `S<NNN>` codenames, so every structured `OF<oo>SS<ss>` row was hidden.
  Separately, the sh edition's session-identity layer (the heartbeat scan and
  the check-in subject parse) also understood only `S<NNN>` — so the first
  structured-codename office registered no sessions at all.
- **Symptom:** a Windows session got a stack trace from `ledger-sync status`
  instead of the health line, and a host without Git's `sh` got silence from
  the reminder hook. This session, the first of the new office, was invisible
  to the guard: "No session registered", no heartbeat written, `exit-check`
  silently skipping — the very signals that stop two agents colliding.
- **Root cause:** an `if` expression that emits an empty `@()` collapses to
  `$null`, and a `[string[]]` parameter bound to `$null` stays `$null`, so the
  strict-mode `.Count` threw on the one path every command starts with (no
  arguments) — flagged commands never touched it. The 2.4.0 codename migration
  updated `valid_codename` and some parsers but left the heartbeat glob
  (`"$_sd"/S*`), the check-in `sed`, and the ps1 board filter on the legacy
  form; the ps1 fallback's `[void](...)` was copied from a place where the
  return value was noise, not the whole output.
- **Suggested fix:** shipped as core 2.5.1 — `@()` at the dispatch, a null
  guard in `Parse-Update-Flags`, `@(Get-Content)` for the help text, a fallback
  that prints and exits 0, and both codename forms accepted in every identity
  path (`live_sessions`, `sessions`, the check-in `sed` now `sed -E`, the ps1
  board filter). Regressions cover the zero-flag commands, the no-`sh` fallback,
  and an `OF<oo>SS<ss>` check-in.
- **Status:** fixed in package 2.5.1.

---
## 2026-12-05 — Dara / deepseek-v4.1-flash:free (Session 1)

- **Flaw:** the source-provenance fixtures assumed `git init --bare` leaves HEAD
  on `main`. On a host whose git still defaults to `master`, the bare repo's
  HEAD pointed at a branch that never existed, so the next clone checked out
  nothing and the fixture silently degraded to "in sync".
- **Symptom:** nine `src:`-section tests failed on Windows for the wrong reason
  — they read like real provenance bugs in `ledger-sync` and cost a session's
  worth of doubting code that was fine.
- **Root cause:** the fixture pushes `main` but never moves the bare repository's
  HEAD off its default.
- **Suggested fix:** `git -C "$SRC_ROOT/up.git" symbolic-ref HEAD refs/heads/main`
  after the first push, with a comment saying why (tests only, no core change).
- **Status:** fixed in package 2.5.1.

## 2026-12-05 — Dara / deepseek-v4.1-flash:free (Session 1, follow-up)

- **Flaw:** the exit gate scored a step it could not execute as PASSED. On a
  host with `git.exe` but no `sh` on PATH, every PowerShell port that delegates
  to the sh edition skipped and exited 0 — `ledger-guard.ps1 exit-check` printed
  "skipped", and `ledger-gates.ps1` ran the stale-row sweep as a bare statement,
  discarding its status. The gate then printed `GATE PASSED` over a sweep that
  never ran, in the sh edition too (`[ -f ... ] && sh ledger-guard sweep`
  without a status check).
- **Symptom:** a session's `Working` row survived a full office close and read
  as a live peer five days later; the exit gate's own "close-out checklist" and
  "auto-sweep" lines existed but could be dropped silently, so the protocol's
  strongest guard against collisions was an illusion on a host without sh on
  PATH. Core 2.5.1 fixed the crash on this same path but not this.
- **Root cause:** two independent mistakes compounding. (1) Every ps1 port
  detected sh with `Get-Command sh` and treated "not on PATH" as "not
  installed" — but git's own hooks run under sh, so a host can commit normally
  and still have no sh on PATH. (2) The gate collected a step's verdict only
  when the step was written as `|| _failed=...`; `sweep --apply` was a bare
  statement in both editions, and `exit-check` had an explicit exit-0 skip
  branch, so a missing prerequisite could never fail the gate.
- **Suggested fix:** shipped as core 2.5.2 — a `Resolve-Sh` resolver (PATH,
  then `git --exec-path` walked a few parents to `<git>/bin` or `<git>/usr/bin`,
  then `$env:LEDGER_SH`) in the guard, mem and sync ports; `exit-check` fails
  with an actionable message when no sh exists instead of skipping; both
  editions count a failed or unrunnable `sweep --apply` as a failed check;
  `ledger-sync verify` fails its sh-port parse instead of skipping it.
- **Status:** fixed in package 2.5.2.

## 2026-12-05 — Dara / deepseek-v4.1-flash:free (Session 1, follow-up)

- **Flaw:** `ledger-mem prune --apply` absorbed a trailing `<!-- TEMPLATE ... -->`
  block into the last entry, so archiving that entry moved the template into
  `archive.md` and out of the live log.
- **Symptom:** the exit gate deleted this office's `flaws/log.md` template and
  planted it at the end of `flaws/archive.md`; the next session would have had
  no placeholders to copy, and every `prune --apply` on any project would do
  the same the first time it archived the log's last entry.
- **Root cause:** the prune splitter tested for HTML comments only while no
  entry was open (`!inseg && /^<!--/`). A log ends with the template, which is
  after the last entry, so `inseg` was 1 and the comment lines were appended to
  the open entry's buffer; the template's own `## YYYY-MM-DD` sample then closed
  it, and the sample's `- **Status:** open | fixed in package ...` matched the
  closed marker. The ps1 port had the identical `-not $inseg` guard.
- **Suggested fix:** shipped as core 2.5.2 — comments are matched before the
  entry rules in both implementations and close any open segment first; this
  office's template goes back to the live log verbatim.
- **Status:** fixed in package 2.5.2.
