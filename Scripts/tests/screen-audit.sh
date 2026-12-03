#!/usr/bin/env bash
# Measures which StareTests classes put a window on screen and rewrites
# Scripts/tests/on-screen-tests.txt, the list `serial-test.sh --headless`
# skips. Run it after adding a test class that shows a window.
#
# Usage: Scripts/tests/screen-audit.sh
#
# It builds the tests, compiles screen-audit.m into a scratch directory, and
# runs the StareTests bundle once through serial-test.sh (so it takes the same
# machine-wide lock and watchdog) with that library injected. The library
# records every window ordered onto the screen, per test; this script keeps
# the class names.
set -euo pipefail

cd "$(dirname "$0")/../.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

frameworks="$(xcode-select -p)/Platforms/MacOSX.platform/Developer/Library/Frameworks"
clang -dynamiclib -fobjc-arc -F"$frameworks" -framework XCTest -framework AppKit \
  -Wl,-rpath,"$frameworks" Scripts/tests/screen-audit.m -o "$scratch/screen-audit.dylib"

swift build --build-tests
report="$scratch/audit.tsv"
status=0
Scripts/tests/serial-test.sh --screen-audit "$scratch/screen-audit.dylib" "$report" || status=$?
if [ "$status" -ne 0 ]; then
  echo "screen-audit: the audited run failed (exit $status); the list was not rewritten." >&2
  exit "$status"
fi

list=Scripts/tests/on-screen-tests.txt
{
  echo "# Test classes that put a window on screen (a test window, the overlay, the"
  echo "# board, a picker, a card or the history sheet). Measured, not guessed:"
  echo "# regenerate with Scripts/tests/screen-audit.sh after adding a class that"
  echo "# shows a window. Scripts/tests/serial-test.sh --headless skips these."
  awk -F'\t' '$2 == "shown" { print $1 }' "$report" \
    | sed -E 's/^-\[([A-Za-z0-9_]+) .*/\1/' | sort -u
} > "$list"
echo "screen-audit: $(grep -vc '^#' "$list") classes show a window; wrote $list"
