# Current Task (overwrite each session)

Holds exactly one task — the one being worked on right now. Set it at
session start (protocol Step 3), clear it at session end (Step 15). If
you find a stale in-progress entry here, a prior session died mid-task —
its roster row (if left behind) says who was here; check the session
entry and backlog before starting.

<!-- TEMPLATE — replace everything below this comment:
- **Session:** YYYY-MM-DD — <agent> / <model>
- **Task:** <what is being worked on right now>
- **Status:** in-progress | done | blocked (<blocker>)
-->

- **Session:** 2026-12-05 — Dara / deepseek-v4.1-flash:free (Session 1 follow-up)
- **Task:** Close the defect 2.5.1 left open: the exit gate must FAIL a step it cannot execute (no silent skip) and the ps1 ports must resolve `sh` through `git --exec-path`, shipped as core 2.5.2
- **Status:** done — core 2.5.2 shipped: an unrunnable gate step now fails the gate, and every ps1 port resolves `sh` through `git --exec-path`