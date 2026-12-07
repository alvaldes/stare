# Contributing to Stare

Thanks for helping. This page covers how to propose a change and what a pull
request needs. How Stare is built, how it is put together and why are in
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md); read its Architecture section
before a larger change.

## Before you start

- **Bugs and small fixes** (a typo, a crash with a clear cause): open a pull
  request directly.
- **New behaviour, a new shortcut or a changed default**: open an issue first,
  so we agree on what it should do before you write it.
- **Questions**: open an issue.

## Requirements

- macOS 26 or later
- Xcode with Swift 6 (the package uses `swift-tools-version: 6.0`)
- For capture work, the **Screen Recording** permission for your local build.
  macOS ties the grant to the app's signature, so a build signed with a
  different identity asks for it again; see
  [Signing and the Screen Recording grant](docs/DEVELOPMENT.md#signing-and-the-screen-recording-grant).

## Build and test

```sh
swift build
Scripts/tests/serial-test.sh --headless   # while you work: no windows on screen, ~16 s
Scripts/tests/serial-test.sh              # before you open a pull request: everything, ~60 s
Scripts/bundle.sh release install         # build Stare.app and copy it to /Applications
```

- Always run tests through `Scripts/tests/serial-test.sh`, not a bare
  `swift test`. Its lock keeps parallel sessions on one Mac from fighting
  over test windows and synthesized input.
- Never pass `--parallel`: the UI tests share the pasteboard, key focus and
  screen, and fail when they overlap.
- A new test class that shows a window belongs in
  `Scripts/tests/on-screen-tests.txt`. Regenerate the list with
  `Scripts/tests/screen-audit.sh`; do not edit it by hand.
- To run one class: `Scripts/tests/serial-test.sh --filter StareTests.PinnedImageWindowTests`.

## Making the change

- Add or update tests with the behaviour they cover, in the same pull request.
- If you change a shortcut, a setting or what a user sees, update the
  [README](README.md) to match.
- Add one short line to the top section of [CHANGELOG.md](CHANGELOG.md) for
  anything a user will notice. Those lines become the release notes, so write
  them about what the user gets, not about the code.

## Commits and pull requests

- Use [Conventional Commits](https://www.conventionalcommits.org/) with a
  scope: `feat(editor): …`, `fix(toolbar): …`, `docs(readme): …`,
  `test(overlay): …`. The history has plenty of examples.
- Keep one change per pull request. A pull request that does several
  unrelated things will be asked to split.
- Fill in the pull request template, including how you tested it.

## The website

The landing page lives in [`landing/`](landing/) (Hono on Cloudflare Workers,
built with pnpm). See [landing/README.md](landing/README.md) for its commands.
It is deployed only from `main`, by the maintainer.

## Releases

Versioning, signing and publishing releases are done by the maintainer and are
described in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## License

By contributing, you agree that your contributions are licensed under the
[MIT License](LICENSE).
