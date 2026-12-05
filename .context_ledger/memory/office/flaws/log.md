# Flaws Log (append-only — flows to the protocol package)

Friction caused by the `.context_ledger/` system or the protocol itself. See
`README.md` in this directory for the split between `flaws/` and
`inefficiencies/`.

Append-only, but compactable — the log never grows without bound:

- **Resolved entries move verbatim** to cold storage: once an entry is
  explicitly marked `RESOLVED` / `superseded` / fixed, cut it unchanged
  into `archive.md` in this directory so startup reads only the live
  entries. Age alone never makes an entry eligible — an unresolved flaw
  stays here as a live trap.
- **Repeats roll up:** when 3+ entries describe the same recurring
  protocol trap, append ONE consolidated `Recurring` entry — the pattern,
  how many times, the current workaround — and move the individual
  entries verbatim into `archive.md`. The live log keeps the pattern, not
  the repeats.

`ledger-mem prune` reports log sizes, archive-eligible entries (`--list`
names them), and roll-up candidates.

---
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

<!-- TEMPLATE — copy below the last entry:
---
## YYYY-MM-DD — <agent> / <model> (Session N)

- **Flaw:** <what in the protocol or .context_ledger/ system didn't work>
- **Symptom:** <what happened to the agent — the observable friction>
- **Root cause:** <why the protocol/.context_ledger/ let this happen>
- **Suggested fix:** <concrete change to the package — a step, a pitfall,
  a template, a rule>
- **Status:** open | fixed in package <commit-sha or date>
-->
