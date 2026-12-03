#!/usr/bin/env bash
# Runs `swift test` in series, exclusively: for the sessions that share this
# machine (four agents run the suite from four worktrees at once) the suites
# otherwise open test windows on top of each other and — through synthesized
# events whose flags inherit the session's keyboard state — turn each other's
# "plain scroll" probes into ⌘-scroll ones. The lock makes the suite's
# windows and input the only ones on the machine for as long as this run
# lasts: a second process waits here instead of fighting.
#
# Usage: Scripts/tests/serial-test.sh [--filter PATTERN] [any swift test args]
#        Scripts/tests/serial-test.sh --headless [any swift test args]
#
# --headless skips every test class listed in Scripts/tests/on-screen-tests.txt
# (the classes that put a window on screen, measured by screen-audit.sh), so
# the run never covers the screen. It is the fast inner loop; the full run
# stays the check before a commit.
#
# --screen-audit DYLIB OUT is screen-audit.sh's mode: it runs the StareTests
# bundle through xctest directly with DYLIB injected, writing to OUT.
#
# The lock is an atomic mkdir on /tmp/stare-swift-test.lock (local, per
# machine) recording the owner's PID. It is released when the run ends;
# a lock left by a crashed run is taken over only when its PID is no longer
# alive, so a live session's lock is never stolen.
set -euo pipefail

lock=/tmp/stare-swift-test.lock
repo="$(cd "$(dirname "$0")/../.." && pwd)"

mode=swift
case "${1:-}" in
  --headless)
    shift
    list="$repo/Scripts/tests/on-screen-tests.txt"
    classes="$(grep -v '^#' "$list" | grep -v '^[[:space:]]*$' | paste -sd '|' -)"
    if [ -z "$classes" ]; then
      echo "serial-test: $list lists no classes; run Scripts/tests/screen-audit.sh." >&2
      exit 64
    fi
    set -- "$@" --skip "^StareTests\\.($classes)/"
    ;;
  --screen-audit)
    if [ "$#" -lt 3 ]; then
      echo "serial-test: --screen-audit needs DYLIB and OUT." >&2
      exit 64
    fi
    mode=audit
    audit_dylib="$2"
    audit_out="$3"
    shift 3
    ;;
esac

# Remove the lock only if THIS process created it, and install the trap before
# the wait: a wrapper killed while it was still waiting (an outer agent timeout,
# a closed terminal) used to die before the trap existed, and the next run then
# waited out the whole lock limit against a lock nobody held — a silent hang
# where the only symptom was a run that never printed anything.
owned=0
release_lock() {
  if [ "$owned" = "1" ]; then
    rm -r "$lock" 2>/dev/null || true
  fi
}
trap release_lock EXIT

wait_for_lock() {
  local waited=0
  local limit="${STARE_TEST_LOCK_TIMEOUT:-1800}"
  while ! mkdir "$lock" 2>/dev/null; do
    # A path that exists but is not a directory is never a live run: every
    # live run creates a directory holding its owner's PID. It is a leftover
    # (an old `flock` run, whose lock is a plain file). Taking it away once is
    # the difference between waiting and deadlocking — this script used to
    # spin forever against a file an earlier attempt had left behind.
    if [ ! -d "$lock" ]; then
      mv "$lock" "$lock.stale.$$" 2>/dev/null && rm -f "$lock.stale.$$" 2>/dev/null
      continue
    fi
    local_owner="$(cat "$lock/owner" 2>/dev/null || true)"
    if [ -n "$local_owner" ] && ! kill -0 "$local_owner" 2>/dev/null; then
      # The owner died without releasing: take the lock over. Two racers may
      # both try; only the one whose rename/move wins proceeds, and the other
      # loops back to the normal wait.
      if mv "$lock" "$lock.stale.$$" 2>/dev/null; then
        rm -r "$lock.stale.$$" 2>/dev/null || true
        continue
      fi
    fi
    # A wait with no end is a hang with extra steps: give up loudly and name
    # who holds it, so the session reads a message instead of a frozen run.
    waited=$((waited + 2))
    if [ "$waited" -ge "$limit" ]; then
      echo "serial-test: gave up after ${limit}s waiting for $lock (owner ${local_owner:-unknown})." >&2
      echo "serial-test: another session is running the suite. Delete $lock only if you know that run is gone." >&2
      exit 75
    fi
    if [ $((waited % 30)) -eq 0 ]; then
      echo "serial-test: waiting for the suite lock, owner ${local_owner:-unknown}, ${waited}s" >&2
    fi
    sleep 2
  done
}

wait_for_lock
echo $$ > "$lock/owner"
owned=1
cd "$(dirname "$0")/../.."
# NOT `exec`: `exec` replaces this shell, so the EXIT trap above would never
# run and every successful run would leave its lock behind — the next session
# then waits out its whole limit against a lock nobody holds. That is the bug
# this script shipped with for one run; the pass-through below keeps the exit
# status and still releases the lock.
#
# The wall-clock watchdog. A UI suite can hang — one did, with the whiteboard
# ordered front over the menu bar, and the machine had to be restarted because
# there was nothing left to click (the board's level is fixed; this is the
# second half of the same lesson). Nothing here can prove a run will finish,
# so a run that stops making progress is killed, and killing the test process
# takes its windows with it. STARE_TEST_TIMEOUT overrides the limit; exit 124
# is the timeout convention.
timeout_seconds="${STARE_TEST_TIMEOUT:-900}"
hung_marker="$lock/hung"
if [ "$mode" = audit ]; then
  # xctest directly: `swift test` does not hand DYLD_INSERT_LIBRARIES on.
  STARE_AUDIT_OUT="$audit_out" DYLD_INSERT_LIBRARIES="$audit_dylib" \
    "$(xcode-select -p)/usr/bin/xctest" "$(swift build --show-bin-path)/StareTests.xctest" &
else
  swift test "$@" &
fi
suite_pid=$!
(
  # The sleep holds no copy of the run's stdout/stderr: killing this subshell
  # leaves its sleep orphaned, and an orphan that kept the pipe open made a
  # piped run (`serial-test.sh | tee log`) wait out the whole limit after the
  # suite had already finished.
  sleep "$timeout_seconds" </dev/null >/dev/null 2>&1
  if kill -0 "$suite_pid" 2>/dev/null; then
    : > "$hung_marker"
    echo "serial-test: the suite was still running after ${timeout_seconds}s — killing it, because a hung test would otherwise leave its windows on screen with no way out." >&2
    kill -TERM "$suite_pid" 2>/dev/null || true
    sleep 10
    kill -KILL "$suite_pid" 2>/dev/null || true
  fi
) &
watchdog_pid=$!
status=0
wait "$suite_pid" || status=$?
pkill -P "$watchdog_pid" 2>/dev/null || true
kill "$watchdog_pid" 2>/dev/null || true
if [ -e "$hung_marker" ]; then
  echo "serial-test: killed after ${timeout_seconds}s. Re-run with --filter to narrow down, and name the test that opens a window. (STARE_TEST_TIMEOUT raises the limit.)" >&2
  status=124
fi
exit "$status"
