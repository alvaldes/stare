# Agent instructions

## Running the tests

Default to the headless suite:

```sh
Scripts/tests/serial-test.sh --headless
```

It runs every test that keeps the screen clear (all of StareCoreTests and the
UI tests that stay offscreen) in about 16 s, and puts no window on the screen
of the person working at this Mac. Use it for every change by default.

Run the tests it skips only when your change needs them. The skipped classes
are listed in `Scripts/tests/on-screen-tests.txt`: the classes that put a
window on screen (a test window, the drawing overlay, the board, a picker, a
capture card, the history sheet). If your change touches what one of those
classes covers, run that class on its own:

```sh
Scripts/tests/serial-test.sh --filter StareTests.PinnedImageWindowTests
```

Run the full suite (`Scripts/tests/serial-test.sh`, about 60 s, windows on
screen) only when your change reaches across many of those classes, or as the
last check before a commit or a pull request.

Rules that apply to every run:

- Always go through `Scripts/tests/serial-test.sh`, never a bare `swift test`:
  several sessions share this machine, and the script's lock keeps their test
  windows and synthesized input from colliding.
- Never pass `--parallel`: it is slower here and the UI tests fail when they
  overlap.
- A new test class that shows a window belongs in the skip list. Regenerate it
  with `Scripts/tests/screen-audit.sh` (it measures; do not edit the list by
  hand).

See `docs/DEVELOPMENT.md` for how to read a run's output.
