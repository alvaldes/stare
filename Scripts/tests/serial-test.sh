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
#
# The lock is an atomic mkdir on /tmp/stare-swift-test.lock (local, per
# machine) recording the owner's PID. It is released when the run ends;
# a lock left by a crashed run is taken over only when its PID is no longer
# alive, so a live session's lock is never stolen.
set -euo pipefail

lock=/tmp/stare-swift-test.lock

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
trap 'rm -r "$lock" 2>/dev/null' EXIT

cd "$(dirname "$0")/../.."
# NOT `exec`: `exec` replaces this shell, so the EXIT trap above would never
# run and every successful run would leave its lock behind — the next session
# then waits out its whole limit against a lock nobody holds. That is the bug
# this script shipped with for one run; the pass-through below keeps the exit
# status and still releases the lock.
swift test "$@"
status=$?
exit $status
