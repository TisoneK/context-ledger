#!/bin/sh
# Package test suite for the context-ledger protocol (maintainers; this
# directory is NOT vendored into projects).
#
# Run from anywhere:  sh tests/run-tests.sh
#
# What it covers (core 1.0.3): the gate verdict (shipped 1.0.1, completed
# 1.0.3) and the UTF-8 encoding regressions (shipped 1.0.2). The gate half:
# a POSIX pipeline reports only its last stage's status, so a gated
# `failing-cmd | tee out.txt` used to pass with the tool under test failing
# (flaw back-ported from a fleet project). Core 1.0.3 closes the second half
# of the same flaw on the PowerShell edition: Run-One ran the gated command
# inline, so a command that PRINTS to stdout and exits nonzero returned
# @(lines..., $false) -- -not on a non-empty array never registered the
# failure, and the gate printed FAILED (N) and then GATE PASSED with rc=0.
# The suite asserts, on scratch projects, against BOTH editions:
#   - a gated failing command piped into a succeeding consumer fails the gate
#     (via pipefail where the shell supports it, via rejection where it does
#     not -- either way the gate fails);
#   - a gated command that prints a line and exits nonzero fails the gate,
#     its output stays visible, and the verdict line (FAILED (N)) is asserted
#     -- never the wrapper rc alone;
#   - a gated succeeding pipeline still passes where the verdict is verifiable;
#   - `||` fallbacks and quoted `|` are not rejected on no-pipefail shells;
#   - the PowerShell edition rejects pipelines with two or more external
#     stages (its verdict would be the last native command's exit code) and
#     keeps passing/failing single-native pipelines correctly.
# The ps1 half runs only where a PowerShell engine is on PATH; elsewhere it is
# skipped with a notice.
#
# Exit: 0 all green, 1 any failure.

set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PKG_DIR=$(dirname -- "$SCRIPT_DIR")
CORE=$PKG_DIR/core
PASS=0; FAIL=0

say() { printf '%s\n' "$*"; }
ok()  { PASS=$((PASS + 1)); say "  ok: $1"; }
bad() { FAIL=$((FAIL + 1)); say "  FAIL: $1"; }

# A scratch project: a git repo with a vendored copy of core/bin, so the gate
# tools resolve their own project dir to the scratch, plus a gates.conf. The
# universal pre-commit check needs one commit so `git diff --cached` is clean.
make_scratch() { # $1 = dir
  rm -rf "$1"
  mkdir -p "$1/.context_ledger/core" "$1/.context_ledger/memory/workflows"
  cp -R "$CORE/bin" "$1/.context_ledger/core/bin"
  : > "$1/.context_ledger/memory/workflows/gates.conf"
  git -C "$1" -c init.defaultBranch=main init -q 2>/dev/null || git -C "$1" init -q
  git -C "$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
}

set_conf() { # $1 = scratch dir, $2 = one conf line
  printf '%s\n' "$2" > "$1/.context_ledger/memory/workflows/gates.conf"
}

# expect_rc <want:fail|pass> <name> <scratch> <gate invocation...>
expect_rc() {
  _want=$1; _name=$2; _scratch=$3; shift 3
  "$@" > "$_scratch/.test-out.log" 2>&1
  _rc=$?
  case "$_want:$_rc" in
    pass:0)        ok "$_name" ;;
    fail:*)        ok "$_name (rc=$_rc)" ;;
    *) bad "$_name -- rc=$_rc, want $_want"; tail -n 5 "$_scratch/.test-out.log" ;;
  esac
}

say "package tests -- core $(head -n1 "$CORE/VERSION" | tr -d '[:space:]')"

# ---- sh edition -------------------------------------------------------------
SH_SCRATCH=${TMPDIR:-/tmp}/ledger-test-sh
make_scratch "$SH_SCRATCH"
SH_GATE="sh $SH_SCRATCH/.context_ledger/core/bin/ledger-gates run pre-commit"

# The headline case: a gated failing tool piped into a succeeding consumer
# must fail the gate. Passes via pipefail where available, via rejection
# where not -- either way, no silent pass.
set_conf "$SH_SCRATCH" "pre-commit|sh -c 'exit 3' | tee out.txt"
expect_rc fail "sh: gated 'failing-cmd | tee' fails the gate" "$SH_SCRATCH" $SH_GATE

if sh -c 'set -o pipefail' >/dev/null 2>&1 || bash -c 'set -o pipefail' >/dev/null 2>&1; then
  PIPEFAIL_OK=1
  set_conf "$SH_SCRATCH" "pre-commit|sh -c 'exit 0' | tee out.txt"
  expect_rc pass "sh: gated 'ok-cmd | tee' passes (pipefail host)" "$SH_SCRATCH" $SH_GATE
else
  PIPEFAIL_OK=0
  set_conf "$SH_SCRATCH" "pre-commit|sh -c 'exit 0' | tee out.txt"
  expect_rc fail "sh: gated 'ok-cmd | tee' is rejected (no pipefail host)" "$SH_SCRATCH" $SH_GATE
fi

set_conf "$SH_SCRATCH" "pre-commit|sh -c 'exit 3'"
expect_rc fail "sh: plain failing command fails" "$SH_SCRATCH" $SH_GATE

set_conf "$SH_SCRATCH" "pre-commit|sh -c 'exit 0'"
expect_rc pass "sh: plain succeeding command passes" "$SH_SCRATCH" $SH_GATE

# The chatty-failure half of the gate-teeth flaw: stdout must never change
# the verdict, the tool's output must stay visible, and the per-command
# verdict line must be asserted -- never the wrapper rc alone.
set_conf "$SH_SCRATCH" "pre-commit|sh -c 'echo gate-teeth-probe; exit 3'"
expect_rc fail "sh: chatty failing command fails the gate" "$SH_SCRATCH" $SH_GATE
if grep -q "gate-teeth-probe" "$SH_SCRATCH/.test-out.log"; then
  ok "sh: chatty failing command's output stays visible"
else
  bad "sh: chatty failing command's output was swallowed"
fi
if grep -q "FAILED (3):" "$SH_SCRATCH/.test-out.log"; then
  ok "sh: verdict line asserted (FAILED (3))"
else
  bad "sh: no FAILED verdict line for the chatty failure"
fi

# `||` is deliberate fallback semantics -- never rejected, on any shell.
set_conf "$SH_SCRATCH" "pre-commit|sh -c 'exit 3' || sh -c 'exit 0'"
expect_rc pass "sh: '||' fallback is not rejected" "$SH_SCRATCH" $SH_GATE

# A quoted `|` is argument text, not a pipeline -- never rejected.
printf 'a|b\n' > "$SH_SCRATCH/fixture.txt"
set_conf "$SH_SCRATCH" "pre-commit|grep -q 'a|b' fixture.txt"
expect_rc pass "sh: quoted '|' is not rejected" "$SH_SCRATCH" $SH_GATE

# ---- PowerShell edition -----------------------------------------------------
PS_BIN=$(command -v powershell || command -v pwsh) || PS_BIN=""
if [ -z "$PS_BIN" ]; then
  say "  skip: PowerShell edition (no powershell/pwsh on PATH)"
else
  PS_SCRATCH=${TMPDIR:-/tmp}/ledger-test-ps
  make_scratch "$PS_SCRATCH"
  GATE_PS=$PS_SCRATCH/.context_ledger/core/bin/ledger-gates.ps1
  if command -v cygpath >/dev/null 2>&1; then GATE_PS_W=$(cygpath -w "$GATE_PS"); else GATE_PS_W=$GATE_PS; fi
  ps_gate() { "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$GATE_PS_W" run pre-commit; }

  # The case the pre-1.0.1 gate silently passed: two external stages, the
  # tail succeeding. The verdict would be the tail's -- so it is rejected.
  set_conf "$PS_SCRATCH" "pre-commit|cmd /c exit 3 | cmd /c exit 0"
  expect_rc fail "ps: pipeline with two external stages is rejected" "$PS_SCRATCH" ps_gate

  # The literal flaw shape on PowerShell: tee resolves to the Tee-Object
  # cmdlet, one external stage -- runs, and the failing tool's exit code
  # surfaces through \$LASTEXITCODE.
  set_conf "$PS_SCRATCH" "pre-commit|cmd /c exit 3 | Tee-Object out.txt"
  expect_rc fail "ps: gated 'failing-cmd | Tee-Object' fails the gate" "$PS_SCRATCH" ps_gate

  set_conf "$PS_SCRATCH" "pre-commit|cmd /c exit 0 | Tee-Object out.txt"
  expect_rc pass "ps: gated 'ok-cmd | Tee-Object' passes" "$PS_SCRATCH" ps_gate

  set_conf "$PS_SCRATCH" "pre-commit|cmd /c exit 3"
  expect_rc fail "ps: plain failing command fails" "$PS_SCRATCH" ps_gate

  set_conf "$PS_SCRATCH" "pre-commit|cmd /c exit 0"
  expect_rc pass "ps: plain succeeding command passes" "$PS_SCRATCH" ps_gate

  # The headline 1.0.3 regression: a gated command that prints a line and
  # exits nonzero used to return @(lines..., $false) from Run-One -- -not on
  # a non-empty array never registered the failure, so the gate printed
  # FAILED (1) and then GATE PASSED with rc=0. Assert the verdict line AND
  # the gate-level failure, with the child's output visible.
  set_conf "$PS_SCRATCH" 'pre-commit|cmd /c "echo gate-teeth-probe & exit /b 1"'
  expect_rc fail "ps: chatty failing command fails the gate" "$PS_SCRATCH" ps_gate
  if grep -q "gate-teeth-probe" "$PS_SCRATCH/.test-out.log"; then
    ok "ps: chatty failing command's output is re-emitted, not swallowed"
  else
    bad "ps: chatty failing command's output was swallowed"
  fi
  if grep -q "FAILED (1):" "$PS_SCRATCH/.test-out.log" \
     && grep -q "pre-commit gate failed" "$PS_SCRATCH/.test-out.log"; then
    ok "ps: verdict lines asserted (FAILED (1) + gate failed)"
  else
    bad "ps: no FAILED (1)/gate-failed verdict line for the chatty failure"
  fi

  set_conf "$PS_SCRATCH" 'pre-commit|cmd /c "echo ok-probe & exit /b 0"'
  expect_rc pass "ps: chatty succeeding command still passes" "$PS_SCRATCH" ps_gate
  if grep -q "ok-probe" "$PS_SCRATCH/.test-out.log"; then
    ok "ps: chatty succeeding command's output stays visible"
  else
    bad "ps: chatty succeeding command's output was swallowed"
  fi
fi

# ---- ledger-mem: roster Status column (core 1.1.0) ---------------------------
# The roster board is the next worker's at-a-glance coordination surface: a
# real row (codename S<NNN>) with an empty or missing Status cell draws a
# warn-only nudge — never a failure, and legacy four-column rows warn too.
MEM_SCRATCH=${TMPDIR:-/tmp}/ledger-test-mem
rm -rf "$MEM_SCRATCH"
mkdir -p "$MEM_SCRATCH/.context_ledger/core" "$MEM_SCRATCH/.context_ledger/memory/office/agents"
cp -R "$CORE/bin" "$MEM_SCRATCH/.context_ledger/core/bin"
MEM_SH="$MEM_SCRATCH/.context_ledger/core/bin/ledger-mem"
ROSTER="$MEM_SCRATCH/.context_ledger/memory/office/agents/roster.md"

cat > "$ROSTER" <<'EOF'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Ada | S001 | m | reviewing the loop | Working | Phase 2 review, Step 9 |
| Kwame | S002 | m | docs pass | Done | Shipped: docs released |
EOF
if sh "$MEM_SH" check > "$MEM_SCRATCH/.mem-out.log" 2>&1 \
   && ! grep -q "WARN roster.md" "$MEM_SCRATCH/.mem-out.log"; then
  ok "mem: filled Status cells pass check with no warn"
else
  bad "mem: filled Status cells flagged or check failed"
  tail -n 5 "$MEM_SCRATCH/.mem-out.log"
fi

cat > "$ROSTER" <<'EOF'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Ada | S001 | m | reviewing the loop |  |  |
EOF
if sh "$MEM_SH" check > "$MEM_SCRATCH/.mem-out.log" 2>&1; then
  if grep -q "WARN roster.md" "$MEM_SCRATCH/.mem-out.log" \
     && grep -q "no Status" "$MEM_SCRATCH/.mem-out.log"; then
    ok "mem: empty Status cell draws a warn-only nudge"
  else
    bad "mem: empty Status cell not flagged"
  fi
else
  bad "mem: empty Status cell failed the check (should warn only)"
fi

cat > "$ROSTER" <<'EOF'
| Name | Codename | Model | Doing |
|------|----------|-------|-------|
| Ada | S001 | m | reviewing the loop |
EOF
if sh "$MEM_SH" check > "$MEM_SCRATCH/.mem-out.log" 2>&1 \
   && grep -q "no Status" "$MEM_SCRATCH/.mem-out.log"; then
  ok "mem: legacy four-column row warns without failing"
else
  bad "mem: legacy four-column row not warned or check failed"
fi

if [ -n "$PS_BIN" ]; then
  if command -v cygpath >/dev/null 2>&1; then
    MEM_PS_W=$(cygpath -w "$MEM_SCRATCH/.context_ledger/core/bin/ledger-mem.ps1")
  else
    MEM_PS_W=$MEM_SCRATCH/.context_ledger/core/bin/ledger-mem.ps1
  fi
  cat > "$ROSTER" <<'EOF'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Ada | S001 | m | reviewing the loop |  |  |
EOF
  if "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$MEM_PS_W" check > "$MEM_SCRATCH/.mem-out.log" 2>&1 \
     && grep -q "no Status" "$MEM_SCRATCH/.mem-out.log"; then
    ok "mem ps1: empty Status cell draws the same warn-only nudge"
  else
    bad "mem ps1: empty Status cell not warned or check failed"
  fi
fi

# ---- ledger-mem: codename format enforcement (core 2.4.0) --------------------
# A live roster codename must be a valid form -- S<NNN> (solo) or OF<NN>SS<NN>
# (cohort, reserved by ledger-collab cohort). A malformed one (single-S
# OF01S01, lowercase) FAILS the check so a drifted identity cannot land; a
# valid-but-unpadded S5 only warns.
cat > "$ROSTER" <<'EOF'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Ada | S001 | m | solo | Working | stage |
| Ivy | OF01SS02 | m | cohort | Working | stage |
EOF
if sh "$MEM_SH" check >/dev/null 2>&1; then
  ok "mem: canonical S<NNN> and cohort OF<NN>SS<NN> both pass check"
else
  bad "mem: a valid codename form was rejected"
fi

cat > "$ROSTER" <<'EOF'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Ada | OF01S01 | m | drift | Working | stage |
EOF
if sh "$MEM_SH" check > "$MEM_SCRATCH/.mem-out.log" 2>&1; then
  bad "mem: malformed codename OF01S01 did not fail the check"
else
  grep -q "not a valid form" "$MEM_SCRATCH/.mem-out.log" \
    && ok "mem: malformed codename OF01S01 fails the check (teeth)" \
    || bad "mem: codename failed but without the expected message"
fi

cat > "$ROSTER" <<'EOF'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Ada | S5 | m | unpadded | Working | stage |
EOF
if sh "$MEM_SH" check > "$MEM_SCRATCH/.mem-out.log" 2>&1 \
   && grep -q "not zero-padded" "$MEM_SCRATCH/.mem-out.log"; then
  ok "mem: valid-but-unpadded S5 warns without failing"
else
  bad "mem: unpadded S5 failed the check or did not warn"
fi

if [ -n "$PS_BIN" ]; then
  cat > "$ROSTER" <<'EOF'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Ada | OF01S01 | m | drift | Working | stage |
EOF
  if "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$MEM_PS_W" check > "$MEM_SCRATCH/.mem-out.log" 2>&1; then
    bad "mem ps1: malformed codename OF01S01 did not fail"
  else
    grep -q "not a valid form" "$MEM_SCRATCH/.mem-out.log" \
      && ok "mem ps1: malformed codename fails the check (parity)" \
      || bad "mem ps1: failed without the expected message"
  fi
fi
rm -rf "$MEM_SCRATCH"

# ---- ledger-guard: cross-checkout stale-row sweep (core 2.5.0) ---------------
# A roster row left Working by a session that never clocked out used to linger
# forever: stale_rows() keyed off the LOCAL heartbeat, blind to a row checked
# in on another checkout -- exactly the row that goes stale. The fix reads the
# committed `Ledger-Session:` trailer date (visible from every checkout) and
# retires a row past the horizon. Dry run by default; the exit gate applies it.
GUARD_SCRATCH=${TMPDIR:-/tmp}/ledger-test-guard
rm -rf "$GUARD_SCRATCH"
mkdir -p "$GUARD_SCRATCH/.context_ledger/core" "$GUARD_SCRATCH/.context_ledger/memory/office/agents" "$GUARD_SCRATCH/.context_ledger/memory/workflows"
cp -R "$CORE/bin" "$GUARD_SCRATCH/.context_ledger/core/bin"
GROSTER="$GUARD_SCRATCH/.context_ledger/memory/office/agents/roster.md"
GSESS="$GUARD_SCRATCH/.context_ledger/memory/office/agents/sessions.md"
cat > "$GROSTER" <<'EOF'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Elias | S019 | unknown | synced, awaiting brief | Working | Phase 2 reached |
| Omar | S015 | m | shipped 2.0.3 | Done | Shipped: core 2.0.3 |
| Nia | S022 | m | active work | Working | mid-task |
| Mateo | S023 | m | the sweep itself | Working | building 2.5.0 |
EOF
printf '# Agent Sessions\n' > "$GSESS"
git -C "$GUARD_SCRATCH" -c init.defaultBranch=main init -q 2>/dev/null || git -C "$GUARD_SCRATCH" init -q
git -C "$GUARD_SCRATCH" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
# S019 last acted in the ancient past (abandoned); S022 and S023 act "now".
GIT_COMMITTER_DATE="2000-01-01T00:00:00 +0000" git -C "$GUARD_SCRATCH" -c user.name=t -c user.email=t@t \
  commit -q --allow-empty -m "elias work

Ledger-Session: S019"
git -C "$GUARD_SCRATCH" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "nia work

Ledger-Session: S022"
git -C "$GUARD_SCRATCH" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "mateo work

Ledger-Session: S023"
GUARD_SH="$GUARD_SCRATCH/.context_ledger/core/bin/ledger-guard"

# detection: S019 (ancient trailer) is flagged; the Done row, the fresh peer,
# and the acting session's own row are not.
sr=$(LEDGER_SESSION=S023 LEDGER_ROW_STALE_HOURS=72 sh "$GUARD_SH" stale-rows 2>/dev/null)
case "$sr" in
  *S019*) case "$sr" in
            *S015*|*S022*|*S023*) bad "guard: stale-rows flagged a Done/fresh/self row" ;;
            *) ok "guard: stale-rows flags only the abandoned cross-checkout row (S019)" ;;
          esac ;;
  *) bad "guard: stale-rows did not flag the abandoned row S019"; say "$sr" ;;
esac

# dry run reports but changes nothing.
LEDGER_SESSION=S023 LEDGER_ROW_STALE_HOURS=72 sh "$GUARD_SH" sweep > "$GUARD_SCRATCH/.sweep.log" 2>&1
if grep -q "would sweep" "$GUARD_SCRATCH/.sweep.log" && grep -q "S019" "$GROSTER"; then
  ok "guard: sweep (dry run) reports S019 but leaves the roster untouched"
else
  bad "guard: sweep dry run changed the roster or did not report"
fi

# --apply removes the row and logs the sweep; the acting session's row stays.
LEDGER_SESSION=S023 LEDGER_ROW_STALE_HOURS=72 sh "$GUARD_SH" sweep --apply > "$GUARD_SCRATCH/.sweep2.log" 2>&1
if ! grep -q "S019" "$GROSTER" && grep -q "S023" "$GROSTER" \
   && grep -q "Stale row swept" "$GSESS" && grep -q "S019" "$GSESS"; then
  ok "guard: sweep --apply retires S019, logs it, keeps the acting row"
else
  bad "guard: sweep --apply did not retire+log S019 correctly"
fi

# a live peer past no horizon is never swept (fresh trailer within the window).
if grep -q "S022" "$GROSTER"; then
  ok "guard: a fresh peer (recent committed activity) is never swept"
else
  bad "guard: sweep wrongly removed a live peer's row"
fi

if [ -n "$PS_BIN" ]; then
  # ps1 edition delegates stale-rows to the sh edition; assert parity on a
  # freshly restored S019 row.
  cat > "$GROSTER" <<'EOF'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Elias | S019 | unknown | synced, awaiting brief | Working | Phase 2 reached |
EOF
  if command -v cygpath >/dev/null 2>&1; then
    GUARD_PS_W=$(cygpath -w "$GUARD_SCRATCH/.context_ledger/core/bin/ledger-guard.ps1")
  else
    GUARD_PS_W=$GUARD_SCRATCH/.context_ledger/core/bin/ledger-guard.ps1
  fi
  srp=$(LEDGER_SESSION=S023 LEDGER_ROW_STALE_HOURS=72 "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$GUARD_PS_W" stale-rows 2>/dev/null)
  case "$srp" in
    *S019*) ok "guard ps1: stale-rows flags the abandoned row (parity via sh)" ;;
    *) bad "guard ps1: stale-rows did not flag S019"; say "$srp" ;;
  esac
fi
rm -rf "$GUARD_SCRATCH"

# ---- ledger-mem: capped backlog queue (core 1.2.0) ---------------------------
# The backlog is a work queue, not a knowledge base: actionable rows only,
# capped at backlog_cap (default 20) — past it, check draws a warn-only
# nudge to prune into parking-lot.md. A backlog at or under the cap, and a
# parking lot of any size, stay silent.
MEM_SCRATCH=${TMPDIR:-/tmp}/ledger-test-mem-cap
rm -rf "$MEM_SCRATCH"
mkdir -p "$MEM_SCRATCH/.context_ledger/core" "$MEM_SCRATCH/.context_ledger/memory/office/agents" "$MEM_SCRATCH/.context_ledger/memory/office/tasks" "$MEM_SCRATCH/.context_ledger/memory/workflows"
cp -R "$CORE/bin" "$MEM_SCRATCH/.context_ledger/core/bin"
: > "$MEM_SCRATCH/.context_ledger/memory/office/agents/roster.md"
BACKLOG="$MEM_SCRATCH/.context_ledger/memory/office/tasks/backlog.md"
PARKING="$MEM_SCRATCH/.context_ledger/memory/office/tasks/parking-lot.md"

make_rows() { # $1 file, $2 count — B-<date> table rows, the shape check counts
  {
    echo '# Backlog'
    echo ''
    echo '### High Priority'
    echo ''
    echo '| ID | Summary |'
    echo '|----|---------|'
    i=1
    while [ "$i" -le "$2" ]; do
      printf '| B-2026-09-01-%d | do the thing %d |\n' "$i" "$i"
      i=$((i + 1))
    done
  } > "$1"
}

make_rows "$BACKLOG" 20
cat > "$PARKING" <<'EOF'
# Parking Lot

## Findings

| ID | Summary |
|----|---------|
| P-2026-09-01-1 | the queue was never the problem, the culture was |
EOF
if sh "$MEM_SCRATCH/.context_ledger/core/bin/ledger-mem" check > "$MEM_SCRATCH/.mem-out.log" 2>&1 \
   && ! grep -q "WARN backlog.md" "$MEM_SCRATCH/.mem-out.log"; then
  ok "mem: backlog at the cap passes check with no warn"
else
  bad "mem: backlog at the cap (20 rows) warned"
  tail -n 5 "$MEM_SCRATCH/.mem-out.log"
fi

make_rows "$BACKLOG" 21
if sh "$MEM_SCRATCH/.context_ledger/core/bin/ledger-mem" check > "$MEM_SCRATCH/.mem-out.log" 2>&1; then
  if grep -q "WARN backlog.md" "$MEM_SCRATCH/.mem-out.log" \
     && grep -q "past the cap of 20" "$MEM_SCRATCH/.mem-out.log" \
     && grep -q "parking-lot.md" "$MEM_SCRATCH/.mem-out.log"; then
    ok "mem: backlog past the cap draws a warn-only prune nudge"
  else
    bad "mem: over-cap backlog not flagged"
  fi
else
  bad "mem: over-cap backlog failed the check (should warn only)"
fi

# backlog_cap is read from history.conf — a raised cap silences the warn
printf 'backlog_cap=30\n' > "$MEM_SCRATCH/.context_ledger/memory/workflows/history.conf"
if sh "$MEM_SCRATCH/.context_ledger/core/bin/ledger-mem" check > "$MEM_SCRATCH/.mem-out.log" 2>&1 \
   && ! grep -q "WARN backlog.md" "$MEM_SCRATCH/.mem-out.log"; then
  ok "mem: backlog_cap in history.conf raises the cap"
else
  bad "mem: backlog_cap conf key ignored"
  tail -n 5 "$MEM_SCRATCH/.mem-out.log"
fi

if [ -n "$PS_BIN" ]; then
  if command -v cygpath >/dev/null 2>&1; then
    MEM_PS_W=$(cygpath -w "$MEM_SCRATCH/.context_ledger/core/bin/ledger-mem.ps1")
  else
    MEM_PS_W=$MEM_SCRATCH/.context_ledger/core/bin/ledger-mem.ps1
  fi
  rm -f "$MEM_SCRATCH/.context_ledger/memory/workflows/history.conf"
  if "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$MEM_PS_W" check > "$MEM_SCRATCH/.mem-out.log" 2>&1 \
     && grep -q "past the cap of 20" "$MEM_SCRATCH/.mem-out.log"; then
    ok "mem ps1: over-cap backlog draws the same warn-only nudge"
  else
    bad "mem ps1: over-cap backlog not flagged or check failed"
    tail -n 5 "$MEM_SCRATCH/.mem-out.log"
  fi
fi
rm -rf "$MEM_SCRATCH"

# ---- ledger-history: door-triggered close (core 1.1.0) ------------------------
# A registry past office_size (default 20) means the next worker through the
# door closes the office before working: status must say the close is due and
# name the door rule, and the close checklist must demand re-seeded entries
# that never cite the closed office's session numbers or codenames.
HIST_SCRATCH=${TMPDIR:-/tmp}/ledger-test-hist
rm -rf "$HIST_SCRATCH"
mkdir -p "$HIST_SCRATCH/.context_ledger/memory/office/agents"
cp -R "$CORE" "$HIST_SCRATCH/.context_ledger/core"
: > "$HIST_SCRATCH/.context_ledger/memory/office/agents/roster.md"
{
  i=1
  while [ "$i" -le 21 ]; do
    printf '## 2026-09-01 — Session %d\n- **Agent:** t | **Model:** m | **Platform:** p | **Role:** engineer | **Core:** 1.0.6\n- **Task:** filler\n- **Outcome:** done\n\n' "$i"
    i=$((i + 1))
  done
} > "$HIST_SCRATCH/.context_ledger/memory/office/agents/sessions.md"
# real-world shape: the scratch is a git repo (Cmd-Close checks for a dirty
# tree, and the ps1 port runs under Stop on native stderr)
git -C "$HIST_SCRATCH" -c init.defaultBranch=main init -q 2>/dev/null || git -C "$HIST_SCRATCH" init -q
git -C "$HIST_SCRATCH" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init

sh "$HIST_SCRATCH/.context_ledger/core/bin/ledger-history" status > "$HIST_SCRATCH/.hist-out.log" 2>&1
if grep -q "A close is DUE" "$HIST_SCRATCH/.hist-out.log" \
   && grep -q "The next worker through the door runs it" "$HIST_SCRATCH/.hist-out.log"; then
  ok "hist: status at office_size names the door rule (close is DUE)"
else
  bad "hist: status does not report the door-triggered close"
  tail -n 8 "$HIST_SCRATCH/.hist-out.log"
fi

sh "$HIST_SCRATCH/.context_ledger/core/bin/ledger-history" close > "$HIST_SCRATCH/.hist-close.log" 2>&1
if grep -q "Dry run" "$HIST_SCRATCH/.hist-close.log" \
   && grep -q "never cite" "$HIST_SCRATCH/.hist-close.log" \
   && grep -q "session numbers or codenames" "$HIST_SCRATCH/.hist-close.log" \
   && grep -q "numbering starts clean" "$HIST_SCRATCH/.hist-close.log"; then
  ok "hist: close checklist demands no old-office session numbers in re-seeds"
else
  bad "hist: close checklist lacks the no-leak re-seed rule"
  tail -n 12 "$HIST_SCRATCH/.hist-close.log"
fi
if grep -q "re-seed WORK, not knowledge" "$HIST_SCRATCH/.hist-close.log" \
   && grep -q "parking-lot" "$HIST_SCRATCH/.hist-close.log"; then
  ok "hist: close checklist demands re-seeding work, not knowledge (parking lot)"
else
  bad "hist: close checklist lacks the work-not-knowledge re-seed rule"
  tail -n 12 "$HIST_SCRATCH/.hist-close.log"
fi

if [ -n "$PS_BIN" ]; then
  if command -v cygpath >/dev/null 2>&1; then
    HIST_PS_W=$(cygpath -w "$HIST_SCRATCH/.context_ledger/core/bin/ledger-history.ps1")
  else
    HIST_PS_W=$HIST_SCRATCH/.context_ledger/core/bin/ledger-history.ps1
  fi
  "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$HIST_PS_W" close > "$HIST_SCRATCH/.hist-close.log" 2>&1
  if grep -q "Dry run" "$HIST_SCRATCH/.hist-close.log" \
     && grep -q "never cite" "$HIST_SCRATCH/.hist-close.log" \
     && grep -q "numbering starts clean" "$HIST_SCRATCH/.hist-close.log"; then
    ok "hist ps1: close checklist carries the no-leak re-seed rule"
  else
    bad "hist ps1: close checklist lacks the no-leak re-seed rule"
    tail -n 12 "$HIST_SCRATCH/.hist-close.log"
  fi
fi
rm -rf "$HIST_SCRATCH"

# ---- ledger-mem prune: log compaction reports (core 1.1.0) -------------------
# prune stays advisory but must see all three compaction signals: a resolved
# inefficiency entry and a superseded ADR are archive-eligible, and 3+ entries
# sharing a Problem line surface as a roll-up candidate -- both ports. The
# closed marker counts ONLY from an entry's own **Status:** line: prose that
# merely mentions the words is not a marker, and a `<!-- -->` template
# comment is never segmented at all (its placeholder Status lines carry the
# words literally).
PRUNE_SCRATCH=${TMPDIR:-/tmp}/ledger-test-prune
rm -rf "$PRUNE_SCRATCH"
mkdir -p "$PRUNE_SCRATCH/.context_ledger/core/bin" "$PRUNE_SCRATCH/.context_ledger/memory/office/flaws" "$PRUNE_SCRATCH/.context_ledger/memory/office/inefficiencies" "$PRUNE_SCRATCH/.context_ledger/memory/office/plans"
cp "$CORE/bin/ledger-mem" "$PRUNE_SCRATCH/.context_ledger/core/bin/ledger-mem"
cp "$CORE/bin/ledger-mem.ps1" "$PRUNE_SCRATCH/.context_ledger/core/bin/ledger-mem.ps1"
cat > "$PRUNE_SCRATCH/.context_ledger/memory/office/inefficiencies/log.md" <<FIXTURE1
# Inefficiency Log
<!-- TEMPLATE -- copy below the last entry:
## YYYY-MM-DD -- T / m
- **Flaw:** placeholder
- **Status:** open | fixed in package <sha> | superseded by <something>
-->
## 2026-09-01 -- A / m
- **Problem:** flaky test on CI runner
- **Status:** open
## 2026-09-02 -- B / m
- **Problem:** flaky test on CI runner
- **Status:** open
## 2026-09-03 -- C / m
- **Problem:** Flaky  test on CI runner
- **Status:** open
## 2026-09-04 -- D / m
- **Problem:** unrelated one-off
- **Status:** RESOLVED -- installed psql
## 2026-09-05 -- E / m
- **Problem:** entry describing the compaction rule in prose
- **Root cause:** resolved/superseded entries move verbatim to the archive, so mentions of them appear in accepted entries too
- **Status:** open
FIXTURE1
cat > "$PRUNE_SCRATCH/.context_ledger/memory/office/plans/decisions.md" <<FIXTURE2
# Decisions
<!-- TEMPLATE:
## D-N: <short title> (YYYY-MM-DD)
- **Status:** accepted | superseded by D-M
-->
## D-1: use sh ports only (2026-09-01)
- **Status:** superseded by D-2
## D-2: keep both ports (2026-09-02)
- **Context:** the compaction rule moves resolved and superseded entries to the archive
- **Status:** accepted
FIXTURE2

sh "$PRUNE_SCRATCH/.context_ledger/core/bin/ledger-mem" prune > "$PRUNE_SCRATCH/.prune.log" 2>&1
if grep -q "1 marked resolved/superseded" "$PRUNE_SCRATCH/.prune.log" && grep -q "roll-up: 3 entries hit the same recurring thing (flaky test on ci runner)" "$PRUNE_SCRATCH/.prune.log" && grep -q "plans/decisions.md" "$PRUNE_SCRATCH/.prune.log" && grep -q "5 entries" "$PRUNE_SCRATCH/.prune.log" && grep -q "2 entries" "$PRUNE_SCRATCH/.prune.log"; then
  ok "prune: resolved entries + superseded ADR + 3-repeat roll-up all reported"
else
  bad "prune: compaction reports incomplete"
  cat "$PRUNE_SCRATCH/.prune.log"
fi
# the closed-marker is scoped to **Status:** lines and skips template comments:
# entry E mentions "resolved/superseded" in prose, accepted D-2 mentions them
# too, and both template placeholders say "superseded" / "fixed in package".
# None may be listed as eligible (--list names every candidate: D-2 resolved
# entry, the superseded D-1, and the roll-up instance line — three bullets).
sh "$PRUNE_SCRATCH/.context_ledger/core/bin/ledger-mem" prune --list > "$PRUNE_SCRATCH/.prune-list.log" 2>&1
if [ "$(grep -c '^    - ' "$PRUNE_SCRATCH/.prune-list.log")" -eq 3 ] \
   && ! grep -q "YYYY-MM-DD -- T" "$PRUNE_SCRATCH/.prune-list.log" \
   && ! grep -q "D-N" "$PRUNE_SCRATCH/.prune-list.log" \
   && ! grep -q "E / m" "$PRUNE_SCRATCH/.prune-list.log" \
   && ! grep -q "D-2: keep" "$PRUNE_SCRATCH/.prune-list.log"; then
  ok "prune: prose mentions + template comments are NOT archive-eligible"
else
  bad "prune: over-matches prose/template closed words"
  cat "$PRUNE_SCRATCH/.prune-list.log"
fi

if [ -n "$PS_BIN" ]; then
  if command -v cygpath >/dev/null 2>&1; then
    PRUNE_PS_W=$(cygpath -w "$PRUNE_SCRATCH/.context_ledger/core/bin/ledger-mem.ps1")
  else
    PRUNE_PS_W=$PRUNE_SCRATCH/.context_ledger/core/bin/ledger-mem.ps1
  fi
  "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$PRUNE_PS_W" prune > "$PRUNE_SCRATCH/.prune-ps.log" 2>&1
  if grep -q "1 marked resolved/superseded" "$PRUNE_SCRATCH/.prune-ps.log" && grep -q "roll-up: 3 entries hit the same recurring thing (flaky test on ci runner)" "$PRUNE_SCRATCH/.prune-ps.log" && grep -q "plans/decisions.md" "$PRUNE_SCRATCH/.prune-ps.log" && grep -q "5 entries" "$PRUNE_SCRATCH/.prune-ps.log" && grep -q "2 entries" "$PRUNE_SCRATCH/.prune-ps.log"; then
    ok "prune ps1: same archive-eligible + roll-up signals reported"
  else
    bad "prune ps1: compaction reports incomplete or diverging"
    cat "$PRUNE_SCRATCH/.prune-ps.log"
  fi
fi

# ---- ledger-mem prune: widened closed-marker vocabulary (core 2.4.0) --------
# The closed-marker match is case-insensitive and covers resolved / closed /
# retired / fixed / no longer (not just uppercase RESOLVED / "fixed in
# package"), but a partly/still-open/unverified tail keeps an entry active.
PRUNE2=${TMPDIR:-/tmp}/ledger-test-prune-vocab
rm -rf "$PRUNE2"
mkdir -p "$PRUNE2/.context_ledger/core/bin" "$PRUNE2/.context_ledger/memory/office/flaws"
cp "$CORE/bin/ledger-mem" "$PRUNE2/.context_ledger/core/bin/ledger-mem"
cat > "$PRUNE2/.context_ledger/memory/office/flaws/log.md" <<'FX'
# Flaws
## 2026-01-01 -- open one
- **Status:** open -- still being worked
## 2026-01-02 -- lowercase resolved
- **Status:** resolved in 2.1.0 on the sh edition
## 2026-01-03 -- partial
- **Status:** partly fixed in core 2.3.2. Still open: the rest
## 2026-01-04 -- closed by design
- **Status:** closed by design -- no package change
## 2026-01-05 -- fixed sha
- **Status:** fixed in package abc123
FX
sh "$PRUNE2/.context_ledger/core/bin/ledger-mem" prune --list > "$PRUNE2/.log" 2>&1
if grep -q "3 marked resolved/superseded" "$PRUNE2/.log" \
   && grep -q "lowercase resolved" "$PRUNE2/.log" \
   && grep -q "closed by design" "$PRUNE2/.log" \
   && grep -q "fixed sha" "$PRUNE2/.log" \
   && ! grep -q "    - ## 2026-01-03 -- partial" "$PRUNE2/.log" \
   && ! grep -q "    - ## 2026-01-01 -- open one" "$PRUNE2/.log"; then
  ok "prune: widened vocab catches resolved/closed/fixed; partly+still-open kept active"
else
  bad "prune: widened closed-marker vocabulary wrong"
  cat "$PRUNE2/.log"
fi
if [ -n "$PS_BIN" ]; then
  cp "$CORE/bin/ledger-mem.ps1" "$PRUNE2/.context_ledger/core/bin/ledger-mem.ps1"
  if command -v cygpath >/dev/null 2>&1; then P2W=$(cygpath -w "$PRUNE2/.context_ledger/core/bin/ledger-mem.ps1"); else P2W=$PRUNE2/.context_ledger/core/bin/ledger-mem.ps1; fi
  "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$P2W" prune --list > "$PRUNE2/.log-ps" 2>&1
  if grep -q "3 marked resolved/superseded" "$PRUNE2/.log-ps" \
     && ! grep -q "    - ## 2026-01-03 -- partial" "$PRUNE2/.log-ps"; then
    ok "prune ps1: widened vocab + partly guard parity"
  else
    bad "prune ps1: widened vocab diverges"
    cat "$PRUNE2/.log-ps"
  fi
fi
rm -rf "$PRUNE2"
# ---- ledger-mem prune --apply: mechanical move, roll-up stays manual (core 2.0.0) ----
# --apply must cut exactly the closed entries (D in inefficiencies, D-1 in
# decisions) verbatim into archive.md, leave every open entry (A/B/C's
# roll-up candidates, E, D-2) and the template comment untouched in the
# live log, and NOT attempt the 3-repeat roll-up (that stays a manual edit).
sh "$PRUNE_SCRATCH/.context_ledger/core/bin/ledger-mem" prune --apply > "$PRUNE_SCRATCH/.prune-apply.log" 2>&1
INEFF_LOG="$PRUNE_SCRATCH/.context_ledger/memory/office/inefficiencies/log.md"
INEFF_ARCHIVE="$PRUNE_SCRATCH/.context_ledger/memory/office/inefficiencies/archive.md"
DEC_LOG="$PRUNE_SCRATCH/.context_ledger/memory/office/plans/decisions.md"
DEC_ARCHIVE="$PRUNE_SCRATCH/.context_ledger/memory/office/plans/archive.md"
if grep -q "moved 1 entry to inefficiencies/archive.md" "$PRUNE_SCRATCH/.prune-apply.log" \
   && grep -q "moved 1 entry to plans/archive.md" "$PRUNE_SCRATCH/.prune-apply.log" \
   && ! grep -q "## 2026-09-04 -- D / m" "$INEFF_LOG" \
   && grep -q "## 2026-09-04 -- D / m" "$INEFF_ARCHIVE" \
   && grep -q "RESOLVED -- installed psql" "$INEFF_ARCHIVE" \
   && grep -q "## 2026-09-01 -- A / m" "$INEFF_LOG" \
   && grep -q "## 2026-09-05 -- E / m" "$INEFF_LOG" \
   && grep -q "TEMPLATE -- copy below the last entry" "$INEFF_LOG" \
   && ! grep -q "## D-1: use sh ports only" "$DEC_LOG" \
   && grep -q "## D-1: use sh ports only" "$DEC_ARCHIVE" \
   && grep -q "## D-2: keep both ports" "$DEC_LOG"; then
  ok "prune --apply: moves closed entries verbatim, leaves open entries + roll-up + template alone"
else
  bad "prune --apply: closed-entry move incorrect"
  cat "$PRUNE_SCRATCH/.prune-apply.log"
  echo "--- inefficiencies/log.md ---"; cat "$INEFF_LOG" 2>/dev/null
  echo "--- inefficiencies/archive.md ---"; cat "$INEFF_ARCHIVE" 2>/dev/null
fi
# a second --apply on the now-clean logs must be a no-op, not an error
sh "$PRUNE_SCRATCH/.context_ledger/core/bin/ledger-mem" prune --apply > "$PRUNE_SCRATCH/.prune-apply-2.log" 2>&1
if grep -q "nothing marked resolved/superseded" "$PRUNE_SCRATCH/.prune-apply-2.log"; then
  ok "prune --apply: idempotent -- nothing left to move reports cleanly"
else
  bad "prune --apply: re-running on a clean log misbehaves"
  cat "$PRUNE_SCRATCH/.prune-apply-2.log"
fi
rm -rf "$PRUNE_SCRATCH"

# ---- ledger-mem audit: self-correcting flaw surfacing (core 2.3.3) ----------
# The flaw log must stop being write-only: audit reports the OPEN flaws and the
# themes that recur across 3+ OPEN entries, so the ledger raises "this keeps
# happening" itself. Closed entries count toward neither. --brief is the compact
# line the per-turn remind hook shows.
AUD=${TMPDIR:-/tmp}/ledger-test-audit
rm -rf "$AUD"
mkdir -p "$AUD/.context_ledger/core/bin" "$AUD/.context_ledger/memory/office/flaws"
cp "$CORE/bin/ledger-mem" "$AUD/.context_ledger/core/bin/ledger-mem"
cat > "$AUD/.context_ledger/memory/office/flaws/log.md" <<'AUDFIX'
# Flaws Log
<!-- TEMPLATE -- copy below the last entry:
## YYYY-MM-DD -- T / m
- **Flaw:** placeholder clock-out clock-out clock-out
- **Status:** open
-->
## 2026-09-01 -- A / m
- **Flaw:** the clock-out step was skipped after a resume
- **Status:** open
## 2026-09-02 -- B / m
- **Flaw:** clock-out missed again at closeout time
- **Status:** open
## 2026-09-03 -- C / m
- **Flaw:** forgot clock-out when ending the shift
- **Status:** open
## 2026-09-04 -- D / m
- **Flaw:** clock-out reminder absent
- **Status:** fixed in package abc1234
## 2026-09-05 -- E / m
- **Flaw:** staging the whole directory committed a peer file
- **Status:** open
AUDFIX
AUDM="sh $AUD/.context_ledger/core/bin/ledger-mem"
out=$($AUDM audit 2>&1)
case $out in *"5 entries, 4 open"*) ok "audit: counts total entries and open ones (closed excluded)" ;; *) bad "audit: wrong entry/open counts"; say "$out" ;; esac
case $out in *'"clock-out" in 3 open entries'*) ok "audit: surfaces a theme recurring across 3+ open entries" ;; *) bad "audit: recurrence not detected"; say "$out" ;; esac
# the closed entry's clock-out must NOT push the count to 4; the template comment must not segment
case $out in *'"clock-out" in 4 open'*) bad "audit: closed entry/template counted toward recurrence" ;; *) ok "audit: closed entry and template comment excluded from recurrence" ;; esac
out=$($AUDM audit --brief 2>&1)
case $out in *"Open flaws"*"4"*"recurring"*"clock-out (3)"*) ok "audit --brief: compact open-count + recurrence line for the remind hook" ;; *) bad "audit --brief: wrong compact line"; say "$out" ;; esac
# a log with no open entries stays quiet in --brief (nothing for remind to show)
printf '# Flaws\n## 2026-09-09 -- Z / m\n- **Flaw:** one-off\n- **Status:** fixed in package deadbee\n' > "$AUD/.context_ledger/memory/office/flaws/log.md"
out=$($AUDM audit --brief 2>&1)
[ -z "$out" ] && ok "audit --brief: silent when nothing is open or recurring" || { bad "audit --brief: noisy on a clean log"; say "$out"; }
rm -rf "$AUD"

# ---- ledger-mem check: flaws_cap / inefficiencies_cap nudge (core 2.0.0) -----
# Mirrors the existing backlog_cap test shape: past the cap warns without
# failing; the conf key raises it. 16 entries vs. the default cap of 15.
CAP_SCRATCH=${TMPDIR:-/tmp}/ledger-test-logcap
rm -rf "$CAP_SCRATCH"
mkdir -p "$CAP_SCRATCH/.context_ledger/core/bin" "$CAP_SCRATCH/.context_ledger/memory/office/flaws" "$CAP_SCRATCH/.context_ledger/memory/workflows"
cp "$CORE/bin/ledger-mem" "$CAP_SCRATCH/.context_ledger/core/bin/ledger-mem"
{
  printf '# Flaws Log\n'
  i=1
  while [ "$i" -le 16 ]; do
    printf '## 2026-09-%02d -- T / m\n- **Flaw:** x\n- **Status:** open\n' "$i"
    i=$((i + 1))
  done
} > "$CAP_SCRATCH/.context_ledger/memory/office/flaws/log.md"
sh "$CAP_SCRATCH/.context_ledger/core/bin/ledger-mem" check > "$CAP_SCRATCH/.check.log" 2>&1
_cap_rc=$?
if [ "$_cap_rc" -eq 0 ] && grep -q "WARN flaws/log.md: 16 entries past the cap of 15" "$CAP_SCRATCH/.check.log"; then
  ok "mem: flaws.log past the default cap draws a warn-only prune nudge"
else
  bad "mem: flaws_cap default nudge missing or check failed"
  cat "$CAP_SCRATCH/.check.log"
fi
printf 'flaws_cap=20\n' > "$CAP_SCRATCH/.context_ledger/memory/workflows/history.conf"
sh "$CAP_SCRATCH/.context_ledger/core/bin/ledger-mem" check > "$CAP_SCRATCH/.check2.log" 2>&1 \
  && ! grep -q "WARN flaws/log.md" "$CAP_SCRATCH/.check2.log"
_cap2_ok=$?
if [ "$_cap2_ok" -eq 0 ]; then
  ok "mem: flaws_cap in history.conf raises the cap and silences the warn"
else
  bad "mem: flaws_cap override not honored"
  cat "$CAP_SCRATCH/.check2.log"
fi
rm -rf "$CAP_SCRATCH"

# ---- ledger-mem lint --tree: sweep old-session leaks (core 1.1.0) ------------
# A leak an earlier session committed into product code is stripped on sight;
# the --tree sweep finds it (the staged-diff lint can't). Scratch repo with one
# product file leaking ADR-3 and a .context_ledger/ path, one clean file, and a
# legitimate .context_ledger/memory file that must NOT be reported.
LINT_SCRATCH=${TMPDIR:-/tmp}/ledger-test-lint
rm -rf "$LINT_SCRATCH"
mkdir -p "$LINT_SCRATCH/.context_ledger/core/bin" "$LINT_SCRATCH/.context_ledger/memory/plans" "$LINT_SCRATCH/src"
cp "$CORE/bin/ledger-mem" "$LINT_SCRATCH/.context_ledger/core/bin/ledger-mem"
cp "$CORE/bin/ledger-mem.ps1" "$LINT_SCRATCH/.context_ledger/core/bin/ledger-mem.ps1"
printf 'def load():\n    return 1  # see ADR-3 for the cap\n' > "$LINT_SCRATCH/src/a.py"
printf 'value = 2  # documented in .context_ledger/memory/plans/decisions.md\n' > "$LINT_SCRATCH/src/b.py"
printf 'clean = 3  # no ledger vocabulary here\n' > "$LINT_SCRATCH/src/ok.py"
printf 'ADR-3 is a memory file; it may reference itself.\n' > "$LINT_SCRATCH/.context_ledger/memory/plans/decisions.md"
( cd "$LINT_SCRATCH" && git -c init.defaultBranch=main init -q && git add -A \
  && git -c user.name=t -c user.email=t@t commit -q -m init )

sh "$LINT_SCRATCH/.context_ledger/core/bin/ledger-mem" lint --tree > "$LINT_SCRATCH/.lint.log" 2>&1
_lrc=$?
if [ "$_lrc" -ne 0 ] \
   && grep -q "src/a.py:2 cites an ADR reference" "$LINT_SCRATCH/.lint.log" \
   && grep -q "src/b.py:1 cites a .context_ledger/ path" "$LINT_SCRATCH/.lint.log" \
   && ! grep -q "src/ok.py" "$LINT_SCRATCH/.lint.log" \
   && ! grep -q "memory/plans/decisions.md cites" "$LINT_SCRATCH/.lint.log"; then
  ok "lint --tree: reports product leaks with file:line, skips .context_ledger + clean files"
else
  bad "lint --tree: wrong verdict or mis-scoped report"
  cat "$LINT_SCRATCH/.lint.log"
fi

# a leak-free tree passes
LINT_CLEAN=${TMPDIR:-/tmp}/ledger-test-lint-clean
rm -rf "$LINT_CLEAN"
mkdir -p "$LINT_CLEAN/.context_ledger/core/bin" "$LINT_CLEAN/src"
cp "$CORE/bin/ledger-mem" "$LINT_CLEAN/.context_ledger/core/bin/ledger-mem"
printf 'x = 1  # plain comment, nothing forbidden\n' > "$LINT_CLEAN/src/a.py"
( cd "$LINT_CLEAN" && git -c init.defaultBranch=main init -q && git add -A \
  && git -c user.name=t -c user.email=t@t commit -q -m init )
if sh "$LINT_CLEAN/.context_ledger/core/bin/ledger-mem" lint --tree > "$LINT_CLEAN/.lint.log" 2>&1; then
  ok "lint --tree: a leak-free product tree passes"
else
  bad "lint --tree: false positive on a clean tree"
  cat "$LINT_CLEAN/.lint.log"
fi

if [ -n "$PS_BIN" ]; then
  if command -v cygpath >/dev/null 2>&1; then
    LINT_PS_W=$(cygpath -w "$LINT_SCRATCH/.context_ledger/core/bin/ledger-mem.ps1")
  else
    LINT_PS_W=$LINT_SCRATCH/.context_ledger/core/bin/ledger-mem.ps1
  fi
  "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$LINT_PS_W" lint --tree > "$LINT_SCRATCH/.lint-ps.log" 2>&1
  if [ $? -ne 0 ] \
     && grep -q "src/a.py:2 cites an ADR reference" "$LINT_SCRATCH/.lint-ps.log" \
     && grep -q "src/b.py:1 cites a .context_ledger/ path" "$LINT_SCRATCH/.lint-ps.log" \
     && ! grep -q "src/ok.py" "$LINT_SCRATCH/.lint-ps.log" \
     && ! grep -q "memory/plans/decisions.md cites" "$LINT_SCRATCH/.lint-ps.log"; then
    ok "lint --tree ps1: same report and scoping as the sh port"
  else
    bad "lint --tree ps1: wrong verdict or mis-scoped report"
    cat "$LINT_SCRATCH/.lint-ps.log"
  fi
fi
rm -rf "$LINT_SCRATCH" "$LINT_CLEAN"

# ---- UTF-8 encoding (core 1.0.2) --------------------------------------------
# Windows PowerShell 5.1 reads BOM-less files in the ANSI codepage unless
# -Encoding UTF8 is passed. The office migration rewrote history.conf through
# such a read and corrupted the em-dash in the template comment; the lockfile
# writer had the same class of bug (ASCII header instead of the sh port's
# em-dash, churning the file on every port alternation). Regressions, on a
# scratch project, against the ps1 edition only (the sh tools read raw bytes):
#   - a ps1 migrate over a UTF-8 history.conf holding an em-dash preserves the
#     em-dash bytes and still renames the group_size key;
#   - a ps1 verify writes a core.lock byte-identical to the sh port's
#     (em-dash present, no BOM).
if [ -n "$PS_BIN" ]; then
  ENC_SCRATCH=${TMPDIR:-/tmp}/ledger-test-enc
  rm -rf "$ENC_SCRATCH"
  mkdir -p "$ENC_SCRATCH/.context_ledger/memory/agents" "$ENC_SCRATCH/.context_ledger/memory/workflows"
  cp -R "$CORE" "$ENC_SCRATCH/.context_ledger/core"
  # flat-layout marker (memory/agents) so the office migration must fire; the
  # conf holds the real template comment with its em-dash, plus the legacy key.
  printf '# Session-group rotation config \xe2\x80\x94 read by ledger-history.\ngroup_size=20\n' \
    > "$ENC_SCRATCH/.context_ledger/memory/workflows/history.conf"
  CONF_W=$ENC_SCRATCH/.context_ledger/memory/workflows/history.conf
  if command -v cygpath >/dev/null 2>&1; then
    SYNC_PS_W=$(cygpath -w "$ENC_SCRATCH/.context_ledger/core/bin/ledger-sync.ps1")
  else
    SYNC_PS_W=$ENC_SCRATCH/.context_ledger/core/bin/ledger-sync.ps1
  fi
  "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$SYNC_PS_W" migrate --backfill-only >/dev/null 2>&1

  if grep -q "$(printf '\xe2\x80\x94')" "$CONF_W"; then
    ok "ps: migrate preserves the em-dash in history.conf (UTF-8 read)"
  else
    bad "ps: migrate corrupted history.conf non-ASCII (cp1252 regression)"
  fi
  if grep -q '^office_size=' "$CONF_W" && ! grep -q '^group_size=' "$CONF_W"; then
    ok "ps: migrate still renames group_size -> office_size"
  else
    bad "ps: migrate lost the config key rename"
  fi

  LOCK_W=$ENC_SCRATCH/.context_ledger/memory/core.lock
  "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$SYNC_PS_W" verify >/dev/null 2>&1
  if grep -q "$(printf '\xe2\x80\x94')" "$LOCK_W" \
     && [ "$(head -c 3 "$LOCK_W" | od -An -tx1 | tr -d ' ')" != "efbbbf" ]; then
    ok "ps: verify writes a core.lock byte-identical to the sh port (em-dash, no BOM)"
  else
    bad "ps: core.lock lost the em-dash or grew a BOM"
  fi
  rm -rf "$ENC_SCRATCH" 2>/dev/null || true
else
  say "  skip: UTF-8 encoding regressions (no powershell/pwsh on PATH)"
fi

# ---- strict-mode null args: zero-flag ledger-sync commands (core 2.5.1) -----
# The ps1 dispatch built its argv with an `if` expression whose empty branch
# emitted @(); an empty @() emitted from an expression collapses to $null, the
# $null bound into Parse-Update-Flags' [string[]] parameter, and .Count threw
# PropertyNotFoundException under Set-StrictMode -- so every bare command
# (status/update/migrate) died on Windows while flagged ones worked. Both
# engines enforce strict mode, so the regression is engine-independent.
if [ -n "$PS_BIN" ]; then
  ARG_SCRATCH=${TMPDIR:-/tmp}/ledger-test-args
  rm -rf "$ARG_SCRATCH"
  mkdir -p "$ARG_SCRATCH/.context_ledger/memory"
  cp -R "$CORE" "$ARG_SCRATCH/.context_ledger/core"
  if command -v cygpath >/dev/null 2>&1; then
    ARG_SYNC_W=$(cygpath -w "$ARG_SCRATCH/.context_ledger/core/bin/ledger-sync.ps1")
  else
    ARG_SYNC_W=$ARG_SCRATCH/.context_ledger/core/bin/ledger-sync.ps1
  fi

  "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$ARG_SYNC_W" status \
    > "$ARG_SCRATCH/.status.log" 2>&1; _rc=$?
  if [ "$_rc" -eq 0 ] && grep -q '^core:' "$ARG_SCRATCH/.status.log"; then
    ok "sync ps1: bare 'status' (no flags) exits 0 under strict mode"
  else
    bad "sync ps1: bare 'status' crashed (rc=$_rc)"
    tail -n 3 "$ARG_SCRATCH/.status.log"
  fi

  # A fresh scratch project has no update source: 'update' must die with its own
  # message (rc=1), never with the null .Count.
  "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$ARG_SYNC_W" update \
    > "$ARG_SCRATCH/.update.log" 2>&1
  if grep -qi "cannot be found on this object\|PropertyNotFoundException" "$ARG_SCRATCH/.update.log"; then
    bad "sync ps1: bare 'update' still throws a null .Count"
    tail -n 3 "$ARG_SCRATCH/.update.log"
  else
    ok "sync ps1: bare 'update' reaches its own error, not a null .Count"
  fi
  rm -rf "$ARG_SCRATCH" 2>/dev/null || true
else
  say "  skip: zero-flag sync regression (no powershell/pwsh on PATH)"
fi

# ---- ps1 guard reminder: works with no sh, shows structured codenames (2.5.1) ----
# With sh on PATH the ps1 guard re-execs the sh edition, so this asserts the
# fallback a bare Windows host runs: it used to discard its own output
# ([void](Cmd-Remind)) and exit 1, and its board filter matched only S<NNN>.
if [ -n "$PS_BIN" ]; then
  RM_SCRATCH=${TMPDIR:-/tmp}/ledger-test-remind
  rm -rf "$RM_SCRATCH"
  mkdir -p "$RM_SCRATCH/.context_ledger/memory/office/agents" \
           "$RM_SCRATCH/.context_ledger/memory/office/tasks"
  cp -R "$CORE" "$RM_SCRATCH/.context_ledger/core"
  # A real hook runs inside a repository; outside one, git's stderr becomes a
  # terminating NativeCommandError on 5.1 and the port dies before printing.
  git -C "$RM_SCRATCH" -c init.defaultBranch=main init -q
  printf '| Name | Codename | Model | Doing | Status | Status detail |\n|------|----------|-------|-------|--------|---------------|\n| Tia | OF01SS02 | m | testing | Working | Phase 2, step 9 |\n| Bo | S004 | m | shipped | Done | done |\n' \
    > "$RM_SCRATCH/.context_ledger/memory/office/agents/roster.md"
  printf -- '- **Session:** x\n- **Task:** t\n- **Status:** in-progress\n' \
    > "$RM_SCRATCH/.context_ledger/memory/office/tasks/current.md"
  if command -v cygpath >/dev/null 2>&1; then
    RM_GUARD_W=$(cygpath -w "$RM_SCRATCH/.context_ledger/core/bin/ledger-guard.ps1")
  else
    RM_GUARD_W=$RM_SCRATCH/.context_ledger/core/bin/ledger-guard.ps1
  fi
  # Hide `sh` only: keep git's own directory on PATH, because Cmd-Remind talks to
  # git (Marker-State) and an empty PATH would fail it for the wrong reason.
  RM_PATH="/c/Windows/System32:$(dirname "$(command -v git)")"
  if PATH="$RM_PATH" command -v sh >/dev/null 2>&1; then
    say "  skip: ps1 reminder fallback (sh still reachable in $RM_PATH)"
  else
    PATH="$RM_PATH" "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$RM_GUARD_W" remind \
      > "$RM_SCRATCH/.remind.log" 2>&1; _rc=$?
    if [ "$_rc" -eq 0 ] && grep -q 'protocol reminder' "$RM_SCRATCH/.remind.log"; then
      ok "guard ps1: no-sh fallback prints the reminder and exits 0"
    else
      bad "guard ps1: no-sh fallback was silent or non-zero (rc=$_rc)"
      tail -n 3 "$RM_SCRATCH/.remind.log"
    fi
    if grep -q 'Tia (OF01SS02)' "$RM_SCRATCH/.remind.log" && ! grep -q 'Bo (S004)' "$RM_SCRATCH/.remind.log"; then
      ok "guard ps1: board shows an OF<oo>SS<ss> row and hides a Done row"
    else
      bad "guard ps1: structured-codename row missing or Done row shown"
    fi
  fi
  # A host with git but no sh on PATH: the ps1 ports resolve the sh Git ships
  # (`git --exec-path` -> <git>/bin/sh.exe), so the sh-backed steps RUN instead
  # of skipping. Before 2.5.2 they skipped, exited 0, and the exit gate printed
  # PASSED for work it never did -- the hole that let an abandoned Working row
  # outlive an office close. The second half is the fix's floor: when no sh can
  # be found anywhere, the step must FAIL, not skip.
  if [ -n "$RM_GUARD_W" ]; then
    PATH="$RM_PATH" "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$RM_GUARD_W" exit-check \
      > "$RM_SCRATCH/.exitcheck.log" 2>&1; _rc=$?
    if [ "$_rc" -eq 0 ] && ! grep -qi 'needs sh\|cannot run\|no POSIX sh' "$RM_SCRATCH/.exitcheck.log"; then
      ok "guard ps1: exit-check runs with no sh on PATH (finds the sh beside git)"
    else
      bad "guard ps1: exit-check skipped or failed with no sh on PATH (rc=$_rc)"
      tail -n 3 "$RM_SCRATCH/.exitcheck.log"
    fi
    PATH="/c/Windows/System32" "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$RM_GUARD_W" exit-check \
      > "$RM_SCRATCH/.exitcheck2.log" 2>&1; _rc=$?
    if [ "$_rc" -ne 0 ] && grep -qi 'cannot run\|POSIX sh' "$RM_SCRATCH/.exitcheck2.log"; then
      ok "guard ps1: exit-check FAILS when no sh exists anywhere (no silent skip)"
    else
      bad "guard ps1: exit-check skipped instead of failing with no sh anywhere (rc=$_rc)"
      tail -n 3 "$RM_SCRATCH/.exitcheck2.log"
    fi
    # Gate level: an exit gate whose sh-backed steps cannot run must fail. It
    # used to print GATE PASSED with the sweep silently dropped.
    if command -v cygpath >/dev/null 2>&1; then
      RM_GATES_W=$(cygpath -w "$RM_SCRATCH/.context_ledger/core/bin/ledger-gates.ps1")
    else
      RM_GATES_W=$RM_SCRATCH/.context_ledger/core/bin/ledger-gates.ps1
    fi
    git -C "$RM_SCRATCH" -c user.email=t@example.invalid -c user.name=t commit -q --allow-empty -m init
    PATH="/c/Windows/System32" "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$RM_GATES_W" run exit \
      > "$RM_SCRATCH/.gate.log" 2>&1; _rc=$?
    if [ "$_rc" -ne 0 ] && ! grep -q 'GATE PASSED' "$RM_SCRATCH/.gate.log"; then
      ok "gates ps1: exit gate FAILS when its sh-backed steps cannot run"
    else
      bad "gates ps1: exit gate passed with its sh-backed steps unable to run (rc=$_rc)"
      tail -n 4 "$RM_SCRATCH/.gate.log"
    fi
  fi
  rm -rf "$RM_SCRATCH" 2>/dev/null || true
else
  say "  skip: ps1 reminder fallback regression (no powershell/pwsh on PATH)"
fi

# ---- manifest is line-ending independent (core 2.5.1) -----------------------
# `manifest` hashed RAW bytes while `verify` hashed CR-stripped bytes, so a
# manifest regenerated on a CRLF checkout (a Windows clone made outside
# .gitattributes, core.autocrlf=true) was written against CRLF hashes: verify
# then failed on that very tree, and once committed it failed on every LF
# checkout too. Regenerating on a CRLF copy must reproduce the LF manifest
# byte-for-byte, and that copy must verify against it.
MF_SCRATCH=${TMPDIR:-/tmp}/ledger-test-manifest
rm -rf "$MF_SCRATCH"; mkdir -p "$MF_SCRATCH"
cp -R "$CORE" "$MF_SCRATCH/core"
cp "$CORE/MANIFEST.sha256" "$MF_SCRATCH/lf.sha256"
(cd "$MF_SCRATCH/core" && find . -type f ! -name 'MANIFEST.sha256*' | LC_ALL=C sort) \
  | while IFS= read -r _mf_f; do
      sed 's/$/\r/' "$MF_SCRATCH/core/$_mf_f" > "$MF_SCRATCH/core/$_mf_f.crlf" \
        && mv "$MF_SCRATCH/core/$_mf_f.crlf" "$MF_SCRATCH/core/$_mf_f"
    done
# the runner itself must stay LF or no sh can parse it
cp "$CORE/bin/ledger-sync" "$MF_SCRATCH/core/bin/ledger-sync"
sh "$MF_SCRATCH/core/bin/ledger-sync" manifest >/dev/null 2>&1
if cmp -s "$MF_SCRATCH/lf.sha256" "$MF_SCRATCH/core/MANIFEST.sha256"; then
  ok "manifest: regeneration on a CRLF tree reproduces the LF manifest"
else
  bad "manifest: CRLF regeneration differs from the LF manifest"
  diff "$MF_SCRATCH/lf.sha256" "$MF_SCRATCH/core/MANIFEST.sha256" | head -n 4
fi
if sh "$MF_SCRATCH/core/bin/ledger-sync" verify >/dev/null 2>&1; then
  ok "manifest: a CRLF tree verifies against its regenerated manifest"
else
  bad "manifest: a CRLF tree fails verify"
fi
rm -rf "$MF_SCRATCH" 2>/dev/null || true

# ---- Windows port health (core 2.0.4) ---------------------------------------
# 2.0.3 shipped ledger-state.ps1 with two defects a Windows session could not
# work around, because ledger-sync verify (and every gate that calls it) exits
# 3 on a port it cannot parse:
#   * `"\*\*$Label:"` -- $Label: inside a double-quoted string reads as a
#     scope-qualified variable reference, which NO PowerShell engine accepts;
#   * non-ASCII bytes -- Windows PowerShell 5.1 decodes a BOM-less script with
#     the *system codepage*, so a UTF-8 em-dash (E2 80 94) becomes U+201D,
#     which the parser reads as a string terminator; pwsh 7 parses the very
#     same bytes fine (so the defect stayed invisible on a pwsh-only host).
# Three assertions:
#   (a) the shipped ports are pure ASCII -- the engine-free half of the rule,
#       and the half that also holds on a host with no PowerShell at all;
#   (b) every port parses under EVERY engine on PATH (each engine runs the ps1
#       verify, whose Parse-Ports walks bin/ledger-*.ps1);
#   (c) sh verify rejects a port carrying a non-ASCII byte (the guard), with
#       the tree otherwise manifest-clean so only the guard can fire.
PORTS_SCRATCH=${TMPDIR:-/tmp}/ledger-test-ports
rm -rf "$PORTS_SCRATCH"
mkdir -p "$PORTS_SCRATCH/pkg"
cp -R "$CORE" "$PORTS_SCRATCH/pkg/core"
PORTS_CORE=$PORTS_SCRATCH/pkg/core

NA_BYTES=$(for _f in "$CORE"/bin/*.ps1; do LC_ALL=C tr -d '\11\12\15\40-\176' < "$_f"; done | wc -c | tr -d ' ')
if [ "$NA_BYTES" = "0" ]; then
  ok "ports: core/bin/*.ps1 are pure ASCII (5.1-safe on any system codepage)"
else
  bad "ports: $NA_BYTES non-ASCII byte(s) in core/bin/*.ps1 -- 5.1 will mis-decode them"
fi

for _eng in powershell pwsh; do
  command -v "$_eng" >/dev/null 2>&1 || continue
  if command -v cygpath >/dev/null 2>&1; then
    PORTS_SYNC_W=$(cygpath -w "$PORTS_CORE/bin/ledger-sync.ps1")
  else
    PORTS_SYNC_W=$PORTS_CORE/bin/ledger-sync.ps1
  fi
  if "$_eng" -NoProfile -ExecutionPolicy Bypass -File "$PORTS_SYNC_W" verify > "$PORTS_SCRATCH/.test-out.log" 2>&1; then
    ok "ports: every port parses under $_eng"
  else
    bad "ports: a port fails to parse under $_eng"
    tail -n 5 "$PORTS_SCRATCH/.test-out.log"
  fi
done

printf '# probe \342\200\224\n' >> "$PORTS_CORE/bin/ledger-gates.ps1"
sh "$PORTS_CORE/bin/ledger-sync" manifest >/dev/null 2>&1
sh "$PORTS_CORE/bin/ledger-sync" verify > "$PORTS_SCRATCH/.test-out.log" 2>&1
_rc=$?
if [ "$_rc" -eq 3 ] && grep -q "ps1 encoding:" "$PORTS_SCRATCH/.test-out.log"; then
  ok "ports: sh verify rejects a non-ASCII ps1 byte (encoding guard, rc=3)"
else
  bad "ports: encoding guard did not fire (rc=$_rc, want 3)"
  tail -n 5 "$PORTS_SCRATCH/.test-out.log"
fi
rm -rf "$PORTS_SCRATCH" 2>/dev/null || true

# ---- state digest: sh and ps1 emit the same bytes (core 2.0.4) ---------------
# The ps1 port builds STATE.md from the same strings the sh port writes, so the
# two must stay byte-identical -- em-dashes included. That is what forces the
# code-point form in the port: a literal em-dash in a ps1 source cannot survive
# Windows PowerShell 5.1's BOM-less decoding, and swapping it for a plain
# hyphen diverges from the sh port (exactly the drift the Core block had).
if [ -n "$PS_BIN" ]; then
  ST_SCRATCH=${TMPDIR:-/tmp}/ledger-test-state
  rm -rf "$ST_SCRATCH"
  mkdir -p "$ST_SCRATCH/.context_ledger/memory/office/agents" \
           "$ST_SCRATCH/.context_ledger/memory/office/tasks" \
           "$ST_SCRATCH/.context_ledger/memory/workflows"
  cp -R "$CORE" "$ST_SCRATCH/.context_ledger/core"
  cat > "$ST_SCRATCH/.context_ledger/memory/office/agents/roster.md" <<'EOF'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Ada | S001 | m1 | parity probe | Working | Phase 2, Step 9 |
EOF
  cat > "$ST_SCRATCH/.context_ledger/memory/office/tasks/current.md" <<'EOF'
- **Session:** probe -- Ada / m1
- **Task:** parity probe
- **Status:** in-progress
EOF
  cat > "$ST_SCRATCH/.context_ledger/memory/office/tasks/backlog.md" <<'EOF'
### High Priority

| ID | Summary |
|----|---------|
| B-2026-09-23-1 | probe row |
EOF
  printf '# active\n- **Target:** probe\n- **Scope:** probe\n- **Push policy:** push\n' \
    > "$ST_SCRATCH/.context_ledger/memory/workflows/active.md"
  printf 'version=2.0.4\nverified=2026-09-23\n' > "$ST_SCRATCH/.context_ledger/memory/core.lock"

  ST_OUT=$ST_SCRATCH/.context_ledger/memory/office/STATE.md
  rm -f "$ST_OUT"
  sh "$ST_SCRATCH/.context_ledger/core/bin/ledger-state" generate >/dev/null 2>&1
  _sh_ok=$([ -s "$ST_OUT" ] && echo 1 || echo 0)
  if [ "$_sh_ok" = "1" ]; then grep -v '^_Regenerated:' "$ST_OUT" > "$ST_SCRATCH/.state-sh.n"; fi
  if command -v cygpath >/dev/null 2>&1; then
    ST_PS_W=$(cygpath -w "$ST_SCRATCH/.context_ledger/core/bin/ledger-state.ps1")
  else
    ST_PS_W=$ST_SCRATCH/.context_ledger/core/bin/ledger-state.ps1
  fi
  rm -f "$ST_OUT"
  "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$ST_PS_W" generate >/dev/null 2>&1
  _ps_ok=$([ -s "$ST_OUT" ] && echo 1 || echo 0)
  if [ "$_ps_ok" = "1" ]; then grep -v '^_Regenerated:' "$ST_OUT" > "$ST_SCRATCH/.state-ps.n"; fi
  # guard against a vacuous pass: both ports must have written a digest
  if [ "$_sh_ok" != "1" ] || [ "$_ps_ok" != "1" ]; then
    bad "state: a port wrote no STATE.md (sh=$_sh_ok ps=$_ps_ok) -- parity not proven"
  elif diff "$ST_SCRATCH/.state-sh.n" "$ST_SCRATCH/.state-ps.n" > "$ST_SCRATCH/.test-out.log" 2>&1; then
    ok "state: ps1 writes a STATE.md byte-identical to the sh port's (dashes included)"
  else
    bad "state: ps1 STATE.md differs from the sh port's"
    head -n 6 "$ST_SCRATCH/.test-out.log"
  fi
  rm -rf "$ST_SCRATCH" 2>/dev/null || true
else
  say "  skip: STATE.md sh/ps1 parity (no powershell/pwsh on PATH)"
fi

# ---- ledger-sync harvest: office-era log paths ------------------------------
# Since core 1.0.0 the flaw/inefficiency logs live under memory/office/;
# harvest (package-mode, sh-only) must read the office layout or it collects
# NOTHING from every migrated project (flaws reported upstream, never
# harvested). Scratch package clone + sibling project checkout with open
# entries in both office logs and a [core-defect] override (overrides stay
# at the memory root in both layouts).
HV_SCRATCH=${TMPDIR:-/tmp}/ledger-test-harvest
rm -rf "$HV_SCRATCH"
mkdir -p "$HV_SCRATCH/pkg/core/bin" "$HV_SCRATCH/proj/.context_ledger/memory/office/flaws" \
         "$HV_SCRATCH/proj/.context_ledger/memory/office/inefficiencies" \
         "$HV_SCRATCH/proj/.context_ledger/memory/overrides"
cp "$CORE/bin/ledger-sync" "$HV_SCRATCH/pkg/core/bin/ledger-sync"
printf 'https://example.invalid/proj.git  bootstrapped=2026-09-14  core=1.1.2\n' > "$HV_SCRATCH/pkg/fleet.md"
cat > "$HV_SCRATCH/proj/.context_ledger/memory/office/flaws/log.md" <<'HVF1'
# Flaws (office)
## 2026-09-14 -- Tester / m (Session 1)
- **Flaw:** office-era flaw entry for the harvest regression.
- **Status:** open
HVF1
cat > "$HV_SCRATCH/proj/.context_ledger/memory/office/inefficiencies/log.md" <<'HVF2'
# Inefficiencies (office)
## 2026-09-14 -- Tester / m
- **Problem:** office-era inefficiency entry for the harvest regression.
- **Upstream:** candidate
HVF2
printf -- '- **[core-defect]** harvest regression override bullet (set by tester, 2026-09-14)\n' \
  > "$HV_SCRATCH/proj/.context_ledger/memory/overrides/rules.md"
( cd "$HV_SCRATCH/proj" && git -c init.defaultBranch=main init -q \
  && git remote add origin https://example.invalid/proj.git )
sh "$HV_SCRATCH/pkg/core/bin/ledger-sync" harvest > "$HV_SCRATCH/.harvest.log" 2>&1
if grep -q "proj: +1 flaws, +1 inefficiencies, +1 overrides" "$HV_SCRATCH/.harvest.log" \
   && ls "$HV_SCRATCH/pkg/inbox"/harvest-*.md >/dev/null 2>&1 \
   && grep -q "office-era flaw entry" "$HV_SCRATCH/pkg/inbox"/harvest-*.md \
   && grep -q "office-era inefficiency entry" "$HV_SCRATCH/pkg/inbox"/harvest-*.md; then
  ok "harvest: reads office-era memory/office/ logs (+ root overrides)"
else
  bad "harvest: missed the office-era layout"
  cat "$HV_SCRATCH/.harvest.log"
fi
rm -rf "$HV_SCRATCH"

# ---- weak-agent floor: AGENTS.md/CLAUDE.md must state check-in directly (core 2.0.2) --
# Regression guard: core 2.0.0 reduced AGENTS.md to a pure router ("go read
# kickoff.md") and dropped the standalone check-in-before-analysis directive
# it used to restate as a deliberate safety margin for agents that read only
# the root digest and never reliably chain into kickoff.md's phases. That
# silent removal caused a real collision (sessions fighting during init,
# reported directly by the supervisor) that no other test caught, because
# every other test exercises an agent that faithfully follows the documented
# phases. This test does not run the protocol -- it just asserts the floor
# still says what it must say, in the file some sessions never read past.
for f in "$CORE/templates/AGENTS.md" "$CORE/templates/CLAUDE.md"; do
  if grep -qi "check in" "$f" && grep -q "roster.md" "$f" \
     && grep -qiE "before (reading|doing|analyz)" "$f"; then
    ok "floor: $(basename "$f") states check-in-before-analysis directly"
  else
    bad "floor: $(basename "$f") is missing a direct check-in-before-analysis directive"
    cat "$f"
  fi
done

# ---- weak-agent floor: the rest of the cut list (core 2.0.3) ---------------
# 2.0.2 restored only check-in after it caused a reported collision; the
# other ~8 rules 2.0.0 cut from AGENTS.md/CLAUDE.md were left exposed to the
# same "weak agent reads only the floor file" failure mode with no incident
# yet on record. This asserts the highest-severity ones (a silently-skipped
# office-full close, a leaked secret, a mixed-surface commit) are restated
# directly in both floor files, not only routed to kickoff.md.
for f in "$CORE/templates/AGENTS.md" "$CORE/templates/CLAUDE.md"; do
  if grep -qi "office_size" "$f" && grep -qi "ledger-history close" "$f"; then
    ok "floor: $(basename "$f") states the office-full close trigger directly"
  else
    bad "floor: $(basename "$f") is missing the office-full close trigger"
  fi
  if grep -qi "no secret" "$f" && grep -q "secrets/" "$f"; then
    ok "floor: $(basename "$f") states the no-secrets rule directly"
  else
    bad "floor: $(basename "$f") is missing a direct no-secrets rule"
  fi
  if grep -qiE "separately|never.*both|mixed" "$f" && grep -q "git add" "$f"; then
    ok "floor: $(basename "$f") states the two-surface commit split directly"
  else
    bad "floor: $(basename "$f") is missing the two-surface commit split"
  fi
done

# ---- routing table integrity: every playbook kickoff.md names must exist --
# Regression guard for the pitfalls.md ghost reference: 2.0.0 shipped a
# Phase 4 table row pointing at core/rules/playbooks/pitfalls.md, a file
# that never existed (Common Pitfalls stayed inline by design). Nothing
# caught it for three releases because no test walked the table against
# the filesystem. This does, generically, so a future edit that names a
# playbook file which doesn't exist on disk fails loudly instead of
# shipping quietly.
KICKOFF_T="$CORE/templates/kickoff.md"
phase4_names=$(awk '/^### Phase 4/{p=1} p&&/^### Phase 5/{p=0} p' "$KICKOFF_T" \
  | grep -oE '[A-Za-z0-9_-]+\.md' | sort -u)
missing_playbook=0
for name in $phase4_names; do
  case "$name" in
    ai-engineering-protocol*.md) continue ;;  # the editions themselves, not a playbook
    rules.md) continue ;;  # memory/overrides/rules.md, mentioned in the same phase, not a playbook
  esac
  if [ ! -f "$CORE/rules/playbooks/$name" ]; then
    bad "routing: kickoff.md Phase 4 names $name but core/rules/playbooks/$name does not exist"
    missing_playbook=1
  fi
done
[ "$missing_playbook" = 0 ] && ok "routing: every playbook kickoff.md's Phase 4 table names exists on disk"

# ---- two v1 rules that were deleted, not deduplicated (core 2.0.3) --------
# "verify before trusting" and "small and current beats big and stale" were
# in v1's edition Rules list and had zero replacement anywhere in 2.0.0-2.0.2
# (confirmed by grep across the whole vendored core). Asserts both editions
# state them again.
for f in "$CORE/rules/ai-engineering-protocol-local.md" "$CORE/rules/ai-engineering-protocol.md"; do
  if grep -qi "codebase wins" "$f"; then
    ok "rules: $(basename "$f") restates verify-before-trusting (codebase wins over stale memory)"
  else
    bad "rules: $(basename "$f") is missing verify-before-trusting"
  fi
  if grep -qi "small and current" "$f"; then
    ok "rules: $(basename "$f") restates small-and-current-beats-big-and-stale"
  else
    bad "rules: $(basename "$f") is missing small-and-current-beats-big-and-stale"
  fi
done


# ---- source provenance: status compares with upstream, update records it (core 2.0.5) ----
# A stale sibling clone used to read "up to date" while origin was releases
# ahead, and nothing recorded where an upgrade came from. Builds a bare
# upstream, a stale clone of it, and a host project vendoring the older core.
SRC_ROOT=${TMPDIR:-/tmp}/ledger-test-src
rm -rf "$SRC_ROOT"; mkdir -p "$SRC_ROOT"
GIT="git -c user.name=t -c user.email=t@t"
git init -q --bare "$SRC_ROOT/up.git"
git clone -q "$SRC_ROOT/up.git" "$SRC_ROOT/pkgA" 2>/dev/null
cp -R "$CORE" "$SRC_ROOT/pkgA/core"
# Carry the package's line-ending policy into the fixture clone. Without it a
# Windows checkout with core.autocrlf=true rewrites every text file to CRLF, the
# manifest (hashed over LF) mismatches, and `update --from-upstream` correctly
# refuses to install "a corrupt core" -- a failure of the fixture, not of sync.
cp "$PKG_DIR/.gitattributes" "$SRC_ROOT/pkgA/.gitattributes"
echo 9.0.0 > "$SRC_ROOT/pkgA/core/VERSION"
sh "$SRC_ROOT/pkgA/core/bin/ledger-sync" manifest >/dev/null 2>&1
$GIT -C "$SRC_ROOT/pkgA" add -A && $GIT -C "$SRC_ROOT/pkgA" commit -qm v900
$GIT -C "$SRC_ROOT/pkgA" branch -M main
git -C "$SRC_ROOT/pkgA" push -q origin main 2>/dev/null
# A bare repo's HEAD still points at master, so a clone of it later would check
# out nothing at all -- and the whole fixture would silently degrade to "in
# sync". Point the bare HEAD at the branch this fixture actually pushes.
git -C "$SRC_ROOT/up.git" symbolic-ref HEAD refs/heads/main
# the host vendors 9.0.0 (a copy of pkgA's core) in a project dir with no sibling-name clash
HOST=$SRC_ROOT/host
mkdir -p "$HOST/.context_ledger/memory"
cp -R "$SRC_ROOT/pkgA/core" "$HOST/.context_ledger/core"
git -C "$HOST" -c init.defaultBranch=main init -q 2>/dev/null || git -C "$HOST" init -q
HSYNC="sh $HOST/.context_ledger/core/bin/ledger-sync"
LOCK=$HOST/.context_ledger/memory/core.lock
$HSYNC lock >/dev/null 2>&1
# upstream publishes 9.0.1 from a second clone; pkgA stays stale at 9.0.0
git clone -q "$SRC_ROOT/up.git" "$SRC_ROOT/pkgB" 2>/dev/null
echo 9.0.1 > "$SRC_ROOT/pkgB/core/VERSION"
sh "$SRC_ROOT/pkgB/core/bin/ledger-sync" manifest >/dev/null 2>&1
$GIT -C "$SRC_ROOT/pkgB" add -A && $GIT -C "$SRC_ROOT/pkgB" commit -qm v901
git -C "$SRC_ROOT/pkgB" push -q origin HEAD:main 2>/dev/null
UP_SHA=$(git -C "$SRC_ROOT/pkgB" rev-parse HEAD)

lockv() { sed -n "s/^$1=//p" "$LOCK" | head -n1; }
out=$(LEDGER_PKG="$SRC_ROOT/pkgA" $HSYNC status --no-record 2>&1)
case $out in *"BEHIND upstream"*"UPDATE AVAILABLE"*) ok "src: a stale clone is reported BEHIND upstream with the update available" ;; *) bad "src: stale clone not reported behind"; say "$out" ;; esac
case $out in *"up to date"*) bad "src: stale clone still says up to date" ;; *) ok "src: a stale clone never says up to date" ;; esac
[ -z "$(lockv source_state)" ] && ok "src: status --no-record leaves core.lock without a source record" || bad "src: --no-record wrote a source record"

LEDGER_PKG="$SRC_ROOT/pkgA" $HSYNC status >/dev/null 2>&1
[ "$(lockv source_state)" = behind ] && [ "$(lockv source_kind)" = upstream ] && [ "$(lockv source_path)" = "$(git -C "$SRC_ROOT/pkgA" rev-parse --show-toplevel)" ] \
  && ok "src: status records state=behind, kind=upstream and the clone path" || { bad "src: source record wrong"; cat "$LOCK"; }
[ "$(lockv source_version)" = 9.0.1 ] && [ "$(lockv source_commit)" = "$UP_SHA" ] \
  && ok "src: the record carries the upstream version and commit it saw" || bad "src: record has wrong upstream version/commit"
[ -n "$(lockv source_url)" ] && ok "src: the record carries the source url update will fetch from" || bad "src: no source_url recorded"
sum1=$(grep -v '^source_checked=\|^verified=' "$LOCK" | cksum)
LEDGER_PKG="$SRC_ROOT/pkgA" $HSYNC status >/dev/null 2>&1
sum2=$(grep -v '^source_checked=\|^verified=' "$LOCK" | cksum)
[ "$sum1" = "$sum2" ] && ok "src: an unchanged re-run does not churn the lock" || bad "src: lock churned on identical re-run"

# the PowerShell port reads the same record and compares with upstream the same way
if [ -n "${PS_BIN:-}" ]; then
  PS_SYNC=$HOST/.context_ledger/core/bin/ledger-sync.ps1
  if command -v cygpath >/dev/null 2>&1; then PS_SYNC=$(cygpath -w "$PS_SYNC"); fi
  out=$(LEDGER_PKG="$SRC_ROOT/pkgA" "$PS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$PS_SYNC" status --no-record 2>&1)
  case $out in *"BEHIND upstream"*"UPDATE AVAILABLE"*) ok "src: ps1 reports a stale clone BEHIND upstream with the update available" ;; *) bad "src: ps1 stale-clone status"; say "$out" ;; esac
else
  say "  skip: ps1 source-provenance status (no powershell/pwsh on PATH)"
fi

$HSYNC verify >/dev/null 2>&1
[ "$(lockv source_state)" = behind ] && ok "src: verify's re-lock keeps the source record" || bad "src: verify erased the source record"

# update refuses to install from the stale clone, and says how to proceed
out=$(LEDGER_PKG="$SRC_ROOT/pkgA" $HSYNC update 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then case $out in *"behind upstream"*"--from-upstream"*) ok "src: update refuses a stale clone and names --from-upstream" ;; *) bad "src: refusal message lacks the remedy"; say "$out" ;; esac
else bad "src: update installed from a stale clone"; fi
[ "$(core_v=$(head -n1 "$HOST/.context_ledger/core/VERSION"); echo "$core_v")" = 9.0.0 ] && ok "src: the refused update left core untouched" || bad "src: core changed despite refusal"

# --from-upstream installs from origin and records the provenance
out=$(LEDGER_PKG="$SRC_ROOT/pkgA" $HSYNC update --from-upstream 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ "$(head -n1 "$HOST/.context_ledger/core/VERSION")" = 9.0.1 ]; then ok "src: update --from-upstream installs the upstream release"; else bad "src: --from-upstream failed (rc=$rc)"; say "$out"; fi
[ "$(lockv installed_kind)" = upstream ] && [ "$(lockv installed_commit)" = "$UP_SHA" ] && [ "$(lockv installed_from_version)" = 9.0.0 ] \
  && ok "src: installed_* records kind=upstream, the upstream commit and the version it replaced" || { bad "src: installed record wrong"; cat "$LOCK"; }
sh "$HOST/.context_ledger/core/bin/ledger-sync" verify >/dev/null 2>&1
[ "$(sed -n 's/^installed_kind=//p' "$LOCK")" = upstream ] && ok "src: the install record survives later verify/lock" || bad "src: install record lost on re-lock"

# in sync once the clone catches up
git -C "$SRC_ROOT/pkgA" pull -q --ff-only origin main 2>/dev/null
out=$(LEDGER_PKG="$SRC_ROOT/pkgA" sh "$HOST/.context_ledger/core/bin/ledger-sync" status --no-record 2>&1)
case $out in *"in sync with upstream"*"up to date"*) ok "src: a caught-up clone reads in sync and up to date" ;; *) bad "src: in-sync clone misreported"; say "$out" ;; esac

# ahead: an unpushed local commit is a local-only core
echo "x" >> "$SRC_ROOT/pkgA/core/CHANGELOG.md"
$GIT -C "$SRC_ROOT/pkgA" commit -qam local
out=$(LEDGER_PKG="$SRC_ROOT/pkgA" sh "$HOST/.context_ledger/core/bin/ledger-sync" status 2>&1)
case $out in *"AHEAD of upstream"*) ok "src: unpushed commits are reported AHEAD (local-only core)" ;; *) bad "src: ahead not reported"; say "$out" ;; esac
[ "$(sed -n 's/^source_kind=//p' "$LOCK")" = local ] && ok "src: an ahead source records kind=local" || bad "src: ahead source not recorded as local"

# offline: cannot verify, so must not claim up to date
out=$(LEDGER_OFFLINE=1 LEDGER_PKG="$SRC_ROOT/pkgA" sh "$HOST/.context_ledger/core/bin/ledger-sync" status --no-record 2>&1)
case $out in *"UNREACHABLE"*"unverified"*) ok "src: offline reads UNREACHABLE and unverified, never up to date" ;; *) bad "src: offline misreported"; say "$out" ;; esac
rm -rf "$SRC_ROOT"

# ---- ledger-guard (core 2.1.0): mechanical backing for gate/commit rules -----
GD_SCRATCH=${TMPDIR:-/tmp}/ledger-test-guard
make_scratch "$GD_SCRATCH"
mkdir -p "$GD_SCRATCH/.context_ledger/core/templates" "$GD_SCRATCH/.context_ledger/memory/office/agents" "$GD_SCRATCH/.context_ledger/memory/office/tasks"
cp "$CORE/templates/guard-reminder.md" "$GD_SCRATCH/.context_ledger/core/templates/"
cat > "$GD_SCRATCH/.context_ledger/memory/office/agents/roster.md" <<'R'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Zed | S001 | m | thing | Working | mid-way |
| Old | S002 | m | thing | Done | shipped |
R
printf -- '- **Task:** guard-probe\n- **Status:** in-progress\n' > "$GD_SCRATCH/.context_ledger/memory/office/tasks/current.md"
GDG="sh $GD_SCRATCH/.context_ledger/core/bin/ledger-guard"
GDGATE="sh $GD_SCRATCH/.context_ledger/core/bin/ledger-gates run pre-commit"
gcommit() { git -C "$GD_SCRATCH" -c user.name=t -c user.email=t@t commit -q "$@"; }
set_conf "$GD_SCRATCH" "pre-commit|sh -c 'exit 0'"
$GDG install >/dev/null 2>&1
[ -f "$GD_SCRATCH/.git/hooks/pre-commit" ] && ok "guard: install writes the git pre-commit hook" || bad "guard: no git hook installed"
[ -f "$GD_SCRATCH/.claude/settings.json" ] && grep -q 'ledger-guard.*remind' "$GD_SCRATCH/.claude/settings.json" && ok "guard: install writes the Claude Code hooks" || bad "guard: no .claude/settings.json hooks"
if command -v python3 >/dev/null 2>&1; then
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["hooks"]["PreToolUse"][0]["hooks"][0]["command"].endswith("ledger-guard tool-check")' "$GD_SCRATCH/.claude/settings.json" 2>/dev/null \
    && ok "guard: the generated .claude/settings.json is valid JSON with the hook commands" || bad "guard: generated settings.json is not valid JSON"
fi
out=$($GDG remind 2>&1)
case $out in *"Zed (S001) Working"*"guard-probe"*) ok "guard: remind shows the live row and current task" ;; *) bad "guard: remind output wrong"; say "$out" ;; esac
case $out in *"Old (S002)"*) bad "guard: remind lists a Done row" ;; *) ok "guard: remind omits Done rows" ;; esac
echo one > "$GD_SCRATCH/f1"; git -C "$GD_SCRATCH" add f1
gcommit -m one >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && ok "guard: commit with no gate pass is blocked" || bad "guard: ungated commit went through"
$GDGATE >/dev/null 2>&1
gcommit -m one >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] && ok "guard: commit after a fresh pre-commit pass is allowed" || bad "guard: gated commit blocked"
echo two > "$GD_SCRATCH/f2"; git -C "$GD_SCRATCH" add f2
$GDGATE >/dev/null 2>&1
echo three > "$GD_SCRATCH/f3"; git -C "$GD_SCRATCH" add f3
gcommit -m two >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && ok "guard: staging after the gate pass invalidates it" || bad "guard: stale pass accepted"
git -C "$GD_SCRATCH" rm -q --cached f3
$GDGATE >/dev/null 2>&1
set_conf "$GD_SCRATCH" "pre-commit|sh -c 'exit 3'"
$GDGATE >/dev/null 2>&1
gcommit -m two >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && ok "guard: a red gate revokes an earlier pass on the same tree" || bad "guard: red gate marked as a pass"
(LEDGER_GUARD_SKIP=1; export LEDGER_GUARD_SKIP; gcommit -m two) >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] && [ -s "$GD_SCRATCH/.git/ledger-guard.log" ] && ok "guard: LEDGER_GUARD_SKIP=1 passes loudly and is logged" || bad "guard: skip hatch broken (rc=$rc)"
tc() { printf '{"tool_input":{"command":"%s"}}' "$1" | $GDG tool-check >/dev/null 2>&1; }
tc 'sh x/ledger-gates run exit | tail -3'; [ $? -eq 2 ] && ok "guard: tool-check blocks a piped gate verdict" || bad "guard: piped gate allowed"
tc 'git commit --no-verify -m x'; [ $? -eq 2 ] && ok "guard: tool-check blocks --no-verify" || bad "guard: --no-verify allowed"
tc 'sh x/ledger-gates run pre-commit 2>&1|tail -1'; [ $? -eq 2 ] && ok "guard: tool-check blocks a piped gate with no spaces around the pipe" || bad "guard: tight pipe allowed"
# prose that merely names the tool, followed by a pipe on a LATER line (JSON newline = backslash-n)
printf '%s' '{"tool_input":{"command":"cat <<E\nabout ledger-gates run exit here\nE\nls | tail"}}' | $GDG tool-check >/dev/null 2>&1
[ $? -eq 0 ] && ok "guard: tool-check ignores gate names in prose that a later pipe merely follows" || bad "guard: prose false positive"
tc 'sh x/ledger-gates run exit || true'; r1=$?; tc 'sh x/ledger-gates run exit > o.txt; cat o.txt | tail'; r2=$?; tc 'ls | tail'; r3=$?
[ "$r1$r2$r3" = 000 ] && ok "guard: tool-check leaves '||', redirected gates and unrelated pipes alone" || bad "guard: tool-check false positive ($r1$r2$r3)"
out=$(sh "$GD_SCRATCH/.context_ledger/core/bin/ledger-gates" checkpoint 2>&1)
case $out in *"guard hooks are not installed"*|*"ledger-guard hooks are not installed"*) bad "guard: checkpoint nags although installed" ;; *) ok "guard: checkpoint is quiet once hooks are installed" ;; esac
rm -f "$GD_SCRATCH/.git/hooks/pre-commit"
out=$(sh "$GD_SCRATCH/.context_ledger/core/bin/ledger-gates" checkpoint 2>&1)
case $out in *"ledger-guard hooks are not installed"*) ok "guard: checkpoint nudges when the git hook is missing" ;; *) bad "guard: no install nudge" ;; esac
rm -rf "$GD_SCRATCH"

# ---- ledger-guard identity + push-check (core 2.2.0) -------------------------
GS=${TMPDIR:-/tmp}/ledger-test-guard2
make_scratch "$GS"
mkdir -p "$GS/.context_ledger/core/templates/ci" "$GS/.context_ledger/memory/office/agents" "$GS/.context_ledger/memory/office/flaws" "$GS/.context_ledger/memory/office/plans"
cp "$CORE/templates/guard-reminder.md" "$GS/.context_ledger/core/templates/"
cp "$CORE/templates/ci/ledger-guard.yml" "$GS/.context_ledger/core/templates/ci/"
cat > "$GS/.context_ledger/memory/office/agents/roster.md" <<'R'
| Name | Codename | Model | Doing | Status | Status detail |
|------|----------|-------|-------|--------|---------------|
| Zed | S001 | m | thing | Working | mid-way |
| Yan | S002 | m | thing | Working | mid-way |
R
set_conf "$GS" "pre-commit|sh -c 'exit 0'"
GSG="sh $GS/.context_ledger/core/bin/ledger-guard"
gsc() { git -C "$GS" add -A; sh "$GS/.context_ledger/core/bin/ledger-gates" run pre-commit >/dev/null 2>&1; git -C "$GS" -c user.name=t -c user.email=t@t commit -q "$@"; }
trailer_of() { git -C "$GS" log -1 --format=%B | sed -n 's/^Ledger-Session: //p'; }
$GSG install --ci >/dev/null 2>&1
[ -x "$GS/.git/hooks/prepare-commit-msg" ] && [ -x "$GS/.git/hooks/pre-push" ] && ok "guard2: install adds prepare-commit-msg and pre-push hooks" || bad "guard2: hooks missing"
grep -q 'sh .context_ledger/core/bin/ledger-guard push-check' "$GS/.github/workflows/ledger-guard.yml" 2>/dev/null && ok "guard2: install --ci writes the workflow with the ledger path filled in" || bad "guard2: CI workflow missing or unfilled"
gsc -qm "chore(ledger): Zed (S001) checks in -- probe" >/dev/null 2>&1
[ "$(trailer_of)" = S001 ] && $GSG sessions | grep -q 'S001  Zed' && ok "guard2: a check-in commit registers the session and carries its trailer" || bad "guard2: check-in did not register (trailer='$(trailer_of)')"
echo a > "$GS/a.txt"; gsc -qm "feat: a" >/dev/null 2>&1
[ "$(trailer_of)" = S001 ] && ok "guard2: the sole live session is attributed automatically" || bad "guard2: no automatic attribution"
# Backdate S002's only trailer commit so its COMMITTED last-seen is ancient too
# -- staleness now reads the committed trailer (cross-checkout), not just the
# local heartbeat, so a recent commit would (correctly) keep the row live.
(export GIT_COMMITTER_DATE="2001-09-09T01:46:40 +0000" GIT_AUTHOR_DATE="2001-09-09T01:46:40 +0000"; gsc -qm "chore(ledger): Yan (S002) checks in -- probe" --allow-empty) >/dev/null 2>&1
[ "$(trailer_of)" = S002 ] && ok "guard2: a second check-in is attributed to itself, not the first session" || bad "guard2: second check-in mis-attributed ($(trailer_of))"
echo b > "$GS/b.txt"; gsc -qm "feat: b" >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && ok "guard2: with two live sessions an unattributed commit is refused" || bad "guard2: ambiguous commit went through"
(LEDGER_SESSION=S001; export LEDGER_SESSION; gsc -qm "feat: b") >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] && [ "$(trailer_of)" = S001 ] && ok "guard2: LEDGER_SESSION names the author and disambiguates" || bad "guard2: LEDGER_SESSION not honoured (rc=$rc)"
(LEDGER_SESSION=bogus; export LEDGER_SESSION; gsc -qm "feat: z" --allow-empty) >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && ok "guard2: a malformed LEDGER_SESSION is refused" || bad "guard2: bogus LEDGER_SESSION accepted"
# aged heartbeat AND ancient committed trailer -> reported stale on the roster,
# and the session stops counting as live
sed -i.bak 's/^at=.*/at=1000000000/' "$GS/.git/ledger-sessions/S002" && rm -f "$GS/.git/ledger-sessions/S002.bak"
out=$($GSG remind 2>&1)
case $out in *"STALE? Yan (S002)"*) ok "guard2: remind flags a roster row whose session went quiet" ;; *) bad "guard2: stale row not flagged"; say "$out" ;; esac
case $out in *"You are: S001"*) ok "guard2: with the other session expired, remind identifies the author" ;; *) bad "guard2: remind identity wrong"; say "$out" ;; esac
# resume-proof exit reminder: the live author's own Working row is still open, so remind must surface the clock-out it owes
case $out in *"OPEN SESSION"*) ok "guard2: remind reminds the live author of the clock-out it still owes" ;; *) bad "guard2: no resume-proof exit reminder"; say "$out" ;; esac
# release drops the registry entry (a line beginning with the codename); the
# roster row may still be reported under stale-rows, so anchor to the registry.
$GSG release S002 >/dev/null 2>&1; $GSG sessions | grep -qE '^S002 ' && bad "guard2: release left the session registered" || ok "guard2: release drops the session"
# Structured codenames (OF<oo>SS<ss>) take the same identity path (core 2.5.1):
# a check-in subject registers the session, stamps its trailer and writes a
# heartbeat, and `sessions` lists it. The heartbeat scan used to glob only S*,
# so every structured-codename session was invisible to the reminder and to the
# "several sessions are live" check.
printf 'chore(ledger): Nia (OF02SS01) checks in -- probe\n' > "$GS/.msg"
sh "$GS/.context_ledger/core/bin/ledger-guard" git-prepare-commit-msg "$GS/.msg" >/dev/null 2>&1
grep -qx 'Ledger-Session: OF02SS01' "$GS/.msg" && ok "guard2: an OF<oo>SS<ss> check-in gets its trailer" || { bad "guard2: structured codename not attributed"; cat "$GS/.msg"; }
[ -f "$GS/.git/ledger-sessions/OF02SS01" ] && ok "guard2: a structured codename writes its heartbeat" || bad "guard2: no heartbeat for an OF codename"
$GSG sessions | grep -q '^OF02SS01 ' && ok "guard2: sessions lists a structured codename" || { bad "guard2: sessions hides an OF codename"; $GSG sessions; }
$GSG release OF02SS01 >/dev/null 2>&1
# push-check: surfaces and append-only logs
BASE=$(git -C "$GS" rev-parse HEAD)
echo c > "$GS/c.txt"; printf 'x\n' > "$GS/.context_ledger/memory/office/flaws/log.md"
(LEDGER_SESSION=S001; export LEDGER_SESSION; gsc -qm "mixed") >/dev/null 2>&1
out=$($GSG push-check "$BASE..HEAD" 2>&1); rc=$?
[ "$rc" -ne 0 ] && case $out in *"both surfaces"*) ok "guard2: push-check rejects a commit touching both surfaces" ;; *) bad "guard2: wrong reason"; say "$out" ;; esac || bad "guard2: mixed commit accepted"
BASE=$(git -C "$GS" rev-parse HEAD)
printf 'x\nsecond entry\n' > "$GS/.context_ledger/memory/office/flaws/log.md"; (LEDGER_SESSION=S001; export LEDGER_SESSION; gsc -qm "chore(ledger): append") >/dev/null 2>&1
$GSG push-check "$BASE..HEAD" >/dev/null 2>&1 && ok "guard2: push-check accepts a pure append to an append-only log" || bad "guard2: append rejected"
BASE=$(git -C "$GS" rev-parse HEAD)
printf 'x\nSECOND entry rewritten\n' > "$GS/.context_ledger/memory/office/flaws/log.md"; (LEDGER_SESSION=S001; export LEDGER_SESSION; gsc -qm "chore(ledger): rewrite") >/dev/null 2>&1
out=$($GSG push-check "$BASE..HEAD" 2>&1); rc=$?
[ "$rc" -ne 0 ] && case $out in *"append-only log edited"*) ok "guard2: push-check rejects a rewritten past entry" ;; *) bad "guard2: wrong reason"; say "$out" ;; esac || bad "guard2: rewrite accepted"
BASE=$(git -C "$GS" rev-parse HEAD)
printf 'x\n' > "$GS/.context_ledger/memory/office/flaws/log.md"; printf 'SECOND entry rewritten\n' > "$GS/.context_ledger/memory/office/flaws/archive.md"
(LEDGER_SESSION=S001; export LEDGER_SESSION; gsc -qm "chore(ledger): archive move") >/dev/null 2>&1
$GSG push-check "$BASE..HEAD" >/dev/null 2>&1 && ok "guard2: push-check accepts moving a line to the archive" || bad "guard2: archive move rejected"
# the pre-push hook feeds push-check the refs being pushed
git -C "$GS" init -q --bare "$GS.remote" 2>/dev/null; git -C "$GS" remote add origin "$GS.remote"
printf 'x\nreplaced\n' > "$GS/.context_ledger/memory/office/flaws/log.md"; (LEDGER_SESSION=S001; export LEDGER_SESSION; gsc -qm "chore(ledger): bad edit") >/dev/null 2>&1
git -C "$GS" push -q origin HEAD:refs/heads/main >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && ok "guard2: the pre-push hook blocks a push containing a violation" || bad "guard2: violating push went through"
LEDGER_GUARD_SKIP=1 git -C "$GS" push -q origin HEAD:refs/heads/main >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] && ok "guard2: LEDGER_GUARD_SKIP=1 lets one push through (logged)" || bad "guard2: skip hatch failed on push (rc=$rc)"
# ---- exit-check + push-check row-Working notice (core 2.3.3) -----------------
# The close-out made mechanical. S001 is the resolvable session; its roster row
# is still Working, so a push warns and a bare exit-check fails until the shift
# is properly ended.
mkdir -p "$GS/.context_ledger/memory/office/tasks"
# (a) push-check warns (never blocks) when you push with your own row Working
BASE=$(git -C "$GS" rev-parse HEAD)
printf 'x\nreplaced\nclean append\n' > "$GS/.context_ledger/memory/office/flaws/log.md"
(LEDGER_SESSION=S001; export LEDGER_SESSION; gsc -qm "chore(ledger): clean append") >/dev/null 2>&1
out=$(LEDGER_SESSION=S001 $GSG push-check "$BASE..HEAD" 2>&1)
case $out in *"row S001 is still Working"*) ok "guard2: push-check warns when you push with your own row still Working" ;; *) bad "guard2: no row-Working push notice"; say "$out" ;; esac
# (b) exit-check fails while the close-out is incomplete (row Working, no
#     session entry, task still in-progress -- all three reasons at once)
printf '# Current\n- **Status:** in-progress\n' > "$GS/.context_ledger/memory/office/tasks/current.md"
out=$(LEDGER_SESSION=S001 $GSG exit-check 2>&1); rc=$?
[ "$rc" -ne 0 ] && case $out in *"still Working"*) ok "guard2: exit-check fails when the row is left Working" ;; *) bad "guard2: exit-check wrong reason"; say "$out" ;; esac || bad "guard2: incomplete close-out passed exit-check"
case $out in *"in-progress"*) ok "guard2: exit-check fails on an in-progress current.md" ;; *) bad "guard2: exit-check missed in-progress"; say "$out" ;; esac
case $out in *"no session entry for S001"*) ok "guard2: exit-check fails when no session entry is logged" ;; *) bad "guard2: exit-check missed the missing session entry"; say "$out" ;; esac
# (c) exit-check passes once logged, cleared, and the row is no longer Working
#     (Done counts as clocked out -- a parked Done row is a legitimate ending)
printf '## 2026-01-01 Session 1 -- Zed (S001)\nshift notes\n' > "$GS/.context_ledger/memory/office/agents/sessions.md"
printf '# Current\n- **Status:** done\n' > "$GS/.context_ledger/memory/office/tasks/current.md"
sed -i.bak 's/| Zed | S001 | m | thing | Working | mid-way |/| Zed | S001 | m | thing | Done | shipped |/' "$GS/.context_ledger/memory/office/agents/roster.md" && rm -f "$GS/.context_ledger/memory/office/agents/roster.md.bak"
out=$(LEDGER_SESSION=S001 $GSG exit-check 2>&1); rc=$?
[ "$rc" -eq 0 ] && case $out in *"row not left Working. OK"*) ok "guard2: exit-check passes a complete close-out (Done row counts as ended)" ;; *) bad "guard2: exit-check pass message wrong"; say "$out" ;; esac || bad "guard2: complete close-out failed exit-check (rc=$rc)"
# (d) remind surfaces the open flaws every turn -- the ledger raises them itself
printf '# Flaws Log\n## 2026-01-02 -- Zed (S001)\n- **Flaw:** clock-out skipped again after a resume\n- **Status:** open\n' > "$GS/.context_ledger/memory/office/flaws/log.md"
out=$($GSG remind 2>&1)
case $out in *"Open flaws"*) ok "guard2: remind surfaces the open flaws each turn (ledger self-audit)" ;; *) bad "guard2: remind does not surface open flaws"; say "$out" ;; esac
rm -rf "$GS" "$GS.remote"

# ---- ledger-collab cohort + ledger-state reconcile (core 2.3.0) -------------
say ""
say "== sibling cohorts: pre-allocated codenames + the bookkeeping-merge step =="
CO=$SH_SCRATCH.cohort
make_scratch "$CO"
COLLAB=$CO/.context_ledger/core/bin/ledger-collab
STATE=$CO/.context_ledger/core/bin/ledger-state
MEM=$CO/.context_ledger/core/bin/ledger-mem
OFFICE=$CO/.context_ledger/memory/office
mkdir -p "$OFFICE/agents" "$OFFICE/flaws" "$CO/.context_ledger/memory/collaboration/events"
printf '| Name | Codename | Model | Doing | Status | Status detail |\n|---|---|---|---|---|---|\n' > "$OFFICE/agents/roster.md"
: > "$OFFICE/agents/sessions.md"

# open reserves a contiguous block from an empty board -> S001..S003
sh "$COLLAB" cohort open --count 3 --agent Tester --task "demo wave" --cohort C-T > "$CO/.open.log" 2>&1
n=$(grep -c 'cohort C-T slot' "$OFFICE/agents/roster.md")
[ "$n" -eq 3 ] && ok "cohort: 3 reserved roster rows appended" || bad "cohort: expected 3 reserved rows, got $n"
grep -q 'OF01SS01' "$OFFICE/agents/roster.md" && grep -q 'OF01SS03' "$OFFICE/agents/roster.md" && ok "cohort: structured codenames contiguous from a clean board (OF01SS01..03)" || bad "cohort: wrong codename block"
ev=$(ls "$CO/.context_ledger/memory/collaboration/events/"*.json 2>/dev/null | head -1)
{ [ -n "$ev" ] && grep -q '"type": "cohort"' "$ev" && grep -q '"participants": \["OF01SS01", "OF01SS02", "OF01SS03"\]' "$ev"; } && ok "cohort: one cohort event records the member list" || bad "cohort: event missing or wrong"

# list + status read it back
sh "$COLLAB" cohort list 2>&1 | grep -q 'C-T' && ok "cohort: list shows the cohort" || bad "cohort: list missed it"
sh "$COLLAB" cohort status --cohort C-T 2>&1 | grep -q 'OF01SS02.*\[Reserved\]' && ok "cohort: status shows members Reserved" || bad "cohort: status wrong"

# the trail validator and the registry check both tolerate it
sh "$COLLAB" check >/dev/null 2>&1 && ok "cohort: ledger-collab check tolerates a cohort event" || bad "cohort: collab check rejected the cohort event"
sh "$MEM" check >/dev/null 2>&1 && ok "cohort: reserved rows pass ledger-mem check (no dup-name/empty-status)" || bad "cohort: reserved rows tripped ledger-mem check"

# a second open continues after the reserved block (reads the new rows)
sh "$COLLAB" cohort open --count 1 --cohort C-U >/dev/null 2>&1
grep -q 'OF01SS04' "$OFFICE/agents/roster.md" && ok "cohort: a second open continues the numbering (OF01SS04)" || bad "cohort: second open did not continue numbering"

# backward-compat: a legacy S<NNN> row still counts for the next session number
printf '| Linus | S009 | m | legacy office-local codename | Done | x |\n' >> "$OFFICE/agents/roster.md"
sh "$COLLAB" cohort open --count 1 --cohort C-V >/dev/null 2>&1
grep -q 'OF01SS10' "$OFFICE/agents/roster.md" && ok "cohort: legacy S<NNN> row is read for the next session number (-> OF01SS10)" || bad "cohort: legacy codename not counted"

# office number comes from frozen offices in history/ (office 1 here, office 3 with two frozen)
mkdir -p "$OFFICE/../../history"; : > "$OFFICE/../../history/office-001.md"; : > "$OFFICE/../../history/office-002.md"
sh "$COLLAB" cohort open --count 1 --cohort C-W >/dev/null 2>&1
grep -q 'OF03SS' "$OFFICE/agents/roster.md" && ok "cohort: office number tracks frozen offices (OF03 after two closes)" || bad "cohort: office number wrong"

# bad input
sh "$COLLAB" cohort open --agent X >"$CO/.bad.log" 2>&1 && bad "cohort: open without --count should fail" || ok "cohort: open without --count is rejected"

# reconcile: clean regenerates STATE and exits 0; a leftover marker is flagged
sh "$STATE" reconcile >/dev/null 2>&1 && ok "reconcile: clean tree regenerates STATE and exits 0" || bad "reconcile: clean run did not exit 0"
[ -f "$OFFICE/STATE.md" ] && ok "reconcile: STATE.md written" || bad "reconcile: no STATE.md"
printf '<<<<<<< HEAD\na\n=======\nb\n>>>>>>> x\n' >> "$OFFICE/agents/sessions.md"
sh "$STATE" reconcile >"$CO/.rec.log" 2>&1; rc=$?
{ [ "$rc" -eq 2 ] && grep -q 'conflict markers REMAIN' "$CO/.rec.log"; } && ok "reconcile: a lingering conflict marker is flagged (rc=2)" || bad "reconcile: did not flag leftover marker (rc=$rc)"

# the .gitattributes union rule actually auto-resolves an append-only-log merge
U=$SH_SCRATCH.union
rm -rf "$U"; mkdir -p "$U/memory/office/agents"
git -C "$U" -c init.defaultBranch=main init -q
printf 'memory/office/agents/sessions.md merge=union\n' > "$U/.gitattributes"
printf '# Sessions\n\n## Session 1\n- base\n' > "$U/memory/office/agents/sessions.md"
git -C "$U" -c user.name=t -c user.email=t@t add -A
git -C "$U" -c user.name=t -c user.email=t@t commit -qm base
git -C "$U" -c user.name=t -c user.email=t@t checkout -q -b sibA
printf '\n## Session 2\n- A\n' >> "$U/memory/office/agents/sessions.md"
git -C "$U" -c user.name=t -c user.email=t@t commit -qam A
git -C "$U" -c user.name=t -c user.email=t@t checkout -q main
git -C "$U" -c user.name=t -c user.email=t@t checkout -q -b sibB
printf '\n## Session 3\n- B\n' >> "$U/memory/office/agents/sessions.md"
git -C "$U" -c user.name=t -c user.email=t@t commit -qam B
if git -C "$U" -c user.name=t -c user.email=t@t merge --no-edit sibA >/dev/null 2>&1; then
  if grep -q '<<<<<<<' "$U/memory/office/agents/sessions.md"; then bad "union: merged but markers remain"; else ok "union: sibling branches both appending to a log merge clean (merge=union)"; fi
else bad "union: merge conflicted despite merge=union"; fi
rm -rf "$U" "$CO" "$CO.remote" 2>/dev/null || true

rm -rf "$SH_SCRATCH" "${PS_SCRATCH:-}" 2>/dev/null || true

say ""
say "tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
