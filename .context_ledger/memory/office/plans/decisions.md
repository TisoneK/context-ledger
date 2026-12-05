# Architectural Decisions (append-only, ADR-style)

Decisions already made — future agents respect these rather than
relitigating them. To reverse one, append a new ADR that supersedes it.

<!-- TEMPLATE — copy below the last entry:
---
## ADR-N: <short title> (YYYY-MM-DD)
- **Status:** accepted | superseded by ADR-M
- **Context:** <what forced the decision>
- **Decision:** <what was decided>
- **Consequences:** <trade-offs accepted; what future agents must respect>
-->

## ADR-1: A defect fix ships as a PATCH; related fixes batch into one release (2026-12-05)
- **Status:** accepted
- **Context:** release cadence had drifted toward one version bump per change, so version numbers stopped meaning much and the changelog filled with single-line releases.
- **Decision:** PATCH is the default for a defect fix. Related defects found together batch into one release instead of a bump each. MAJOR still needs the supervisor's go-ahead.
- **Consequences:** fewer, more meaningful versions; a session holds a fix until a batch exists rather than shipping alone; the changelog reads as releases, not commits.

## ADR-2: The parent agent is a manager, not a procedure (2026-12-05)
- **Status:** accepted
- **Context:** sibling cohorts that failed were dispatched with step-by-step prompts; the detailed how made drift worse and spent context the child needed for the work.
- **Decision:** dispatch the goal, the interface/contract and the quality bar, and point the child at the protocol — which already makes it name itself, check in and run the gates. Then supervise for drift rather than dictating the how.
- **Consequences:** the child owns its procedure; the parent's job is the bar and the integration; a parent that vanishes after dispatch is not supervising.

## ADR-3: `sh` is the reference implementation; `.ps1` ports are pure ASCII and must parse on 5.1 and 7 (2026-12-05)
- **Status:** accepted
- **Context:** Windows PowerShell 5.1 decodes a BOM-less script with the system codepage, so a non-ASCII byte can break a port that parses under pwsh 7; the `.cmd` launchers deliberately target 5.1 because it ships with Windows.
- **Decision:** the POSIX sh script is canonical. Ports emit non-ASCII characters from code points (`[char]0x2014`), never as literals. `verify` checks parsability on every engine on PATH, not just the first.
- **Consequences:** behavior parity is the bar; byte-identical help text is an open package decision, not a requirement. A non-ASCII byte in a port fails verify and the suite.

## ADR-4: Memory is written for an LLM (2026-12-05)
- **Status:** accepted
- **Context:** startup reads pay for every line of memory; prose padding and narrative "context" cost context without changing what the next agent does.
- **Decision:** memory is terse and factual — what happened, what was decided, what to do next. Append-only logs compact only by mechanical rules (resolved entries move verbatim to the archive; 3+ repeats roll into one recurring entry).
- **Consequences:** write facts, not stories; prune by rule, not by taste; a finding that needs keeping is a row, not a paragraph.

## ADR-5: A push is the only durable write; sync never fails a session (2026-12-05)
- **Status:** accepted
- **Context:** sandbox resets and lost checkouts showed that uncommitted work evaporates, while a sync failure once blocked a session that had nothing to do with the source.
- **Decision:** durable means pushed. Check-in and close-out are pushed commits. A failing `ledger-sync status`/`update` is reported and logged, never fatal — recovery beats a hard stop.
- **Consequences:** push early and often; a sync error is a flaw entry, not a blocker; the ledger must never take a session down with it.
