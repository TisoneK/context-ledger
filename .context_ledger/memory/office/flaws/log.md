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

## 2026-12-05 — Dara / deepseek-v4.1-flash:free (Session 1, follow-up)

- **Flaw:** two commits in this session landed with no `Ledger-Session` trailer
  even though the guard hooks were installed and had just attributed the
  check-in commit; `push-check` reported "2 of 2 commit(s) carry no
  Ledger-Session trailer".
- **Symptom:** the two commits that actually shipped 2.5.2 (the code commit and
  the close-out commit) lost their attribution, while the check-in commit
  eighty minutes earlier carried `Ledger-Session: OF02SS01`. The trailer is how
  a commit is tied to a session log entry, so a reader loses that link
  silently.
- **Root cause:** not established. `git-prepare-commit-msg` adds the trailer
  from `resolve_session`, which answers empty when `live_sessions` is empty --
  and the OF02SS01 heartbeat was gone by commit time (`.git/ledger-sessions/`
  held only a stale S019). Nothing visible between the check-in and the code
  commit removed it, and re-writing the heartbeat makes the same hook append
  the trailer on a probe, so the hook and the TTL are fine. Ruled out: a stale
  TTL, a second live session making the answer ambiguous, missing hooks
  (pre-commit, prepare-commit-msg and pre-push are all installed and run).
- **Suggested fix:** make `git-prepare-commit-msg` announce why it could not
  attribute (no live session vs. several, and which) instead of writing nothing
  silently, and record heartbeat removals so a vanished heartbeat is traceable.
  Then a missing trailer is a visible fact at commit time, not a `push-check`
  notice afterwards.
- **Status:** open — needs a reproduction; do not guess a cause.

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
