# Backlog (work queue — actionable items only)

The queue of work a session can pick up and **do**. One row per item, in
its priority table. It is a queue, not a knowledge base: the test for a
row is "can an agent start on this and finish it?" If the answer is no —
it's a finding, an open question, an advisory "should we…?", a deferred
"someday" idea — it belongs in [`parking-lot.md`](parking-lot.md), not
here. Writing discoveries into the backlog is how a queue turns into a
57-row document nobody can work from.

**Done = delete the row. Stale = delete the row.** The backlog holds
open, actionable work only. When an item is finished, delete its row —
the completion record is the finishing session's `agents/sessions.md`
entry and the commit, never a tombstone here. When an item stops
mattering, delete it too; if it still carries information worth keeping,
move it to the parking lot first. Git history keeps every removed row,
so deleting loses nothing. (The one thing you must not do is delete a row
whose work is genuinely still open and recorded nowhere else — a row
vanishing from the diff with no session entry or promotion behind it is a
dropped handoff, not cleanup. Legacy checkbox-format backlogs:
`ledger-mem closeout` sweeps checked-off `- [x]` tombstones a session
left behind — dry run by default; `--confirm` deletes.)

**The queue is capped at ~20 rows** (`backlog_cap` in
`workflows/history.conf`; `ledger-mem check` warns past it). Twenty is a
working set, not a limit to fill. When you'd add a 21st actionable item,
prune one first: the lowest-value open row goes to the parking lot
(deferred, still valuable) or is deleted (no longer relevant) — never a
row you can't justify dropping. A queue you can hold in your head beats
a comprehensive one you can't.

**Only actionable work, and context lives where the work is.** Every row
gets a stable **ID** — `B-<added YYYY-MM-DD>-<n>`, n = that date's next
sequence in the file — and a **Summary** cell that says what to *do*, not
everything known about it. A fresh agent should be able to start from the
one line; the deep context belongs in the linked issue, PR, ADR, or
parking-lot finding the row points at, not packed into the cell. Keep
status qualifiers short ("partial", "blocked on X"). Don't append
research narrative to a row to "preserve" it — that's the parking lot's
job.

**Priority is the table an item sits in (High / Medium / Low), and it is
dynamic.** Only the top of the queue really matters — when you start a
session, the handful of High rows (roughly the top 3–5) are the work; the
rest is context, and a row that has sat in Low for many sessions is a
candidate for the parking lot, not a permanent resident. When unsure
between two tables, pick the lower one; promoting a row later is cheap,
and a backlog where everything is High says nothing.

This backlog belongs to the **current office**. When the office closes,
open items do not carry over implicitly — the closing session re-seeds
into the new office's backlog **only items with an active owner or a
clear next step**; everything else is recorded in the permanent record
(`history/office-<NNN>.md`, "Open threads") or parked. A re-seeded row
describes the work in plain words and never cites the old office's
session numbers or codenames.

Full spec: `.context_ledger/core/schemas/ledger-schema.md` →
"The backlog: a capped work queue" and "The parking lot".

## Open Items

### High Priority

| ID | Summary |
|----|---------|
| B-2026-12-05-1 | Run the PowerShell halves on a Windows box (5.1 via `.cmd` and pwsh 7): `ledger-guard.ps1` `install`/`status`/`remind`/`tool-check` with JSON on stdin (exit 2 on a piped gate), then confirm the git hook (always the sh edition) accepts a commit after a ps1 gate run — the ps1 marker tree must equal the sh `write-tree`. Written with no engine on hand; fix what breaks, log it, add the ps1 test half. |
| B-2026-12-05-2 | Finish the Windows runtime pass of `ledger-sync.ps1`: `status --no-record`, `update --from-upstream`, `migrate --backfill-only`, `rollback`, then run `sh tests/run-tests.sh` on Windows (the gated ps1 provenance test). The zero-flag crash in `status`/`update`/`migrate` was fixed in 2.5.1 — verify the rest and fix what breaks. |

### Medium Priority

| ID | Summary |
|----|---------|
| B-2026-12-05-3 | One generated per-turn rules digest: extend `guard-reminder.md` / `ledger-state` so the reminder carries project overrides too, closing the gap where an agent that reads only its entry file misses scattered rules. Push-time/CI checks and per-session identity shipped already; this is the remaining read-time half. |

### Low Priority

| ID | Summary |
|----|---------|
| B-2026-12-05-4 | Match the GitHub repo's About description to the README tagline — "Persistent, repository-native memory for AI coding agents — and the protocol that keeps it honest" — via `gh repo edit TisoneK/context-ledger --description "<...>"` or the web UI; exact wording is the supervisor's call. |

<!-- TEMPLATE — add one ACTIONABLE row to the matching priority table
     (a finding, question, or someday idea goes in parking-lot.md instead):
| B-<YYYY-MM-DD>-<n> | <what to DO, one line, pointing at the issue/PR/
      parking-lot finding for detail — not the full context> |
-->
