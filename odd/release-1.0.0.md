# Release day: Stare 1.0.0

Tuesday 15 December 2026, 9:00 PST (17:00 UTC, 11:00 in Mexico City), the moment in
`site.releaseAt` (`landing/src/site.ts`). Fallback date if anything blocks: Tuesday
12 January 2027 (move `site.releaseAt` and redeploy the landing).

## Already done (2026-12-13)

- `main` pushed to `origin`, version 1.0.0 in `Resources/Info.plist`, `CHANGELOG.md`'s top
  section is `## 1.0.0` (it becomes the release notes).
- Old tags deleted from `origin` and locally; no GitHub releases existed. Their commits, if
  ever needed: `v0.3.0` 0a54716, `v0.4.0` cd88a20, `archive/v08-loupe-wip` 3c6d623,
  `backup/pre-rebase-capture-extras` be3690d, `backup/pre-rebase-capture-filenames` 4a0a152.
- `CHANGELOG.md` rewritten as one `## 1.0.0` section describing the whole app; the old
  version sections live in git history only.
- `Casks/stare.rb` exists in `alvaldes/homebrew-tap` at version 1.0.0 with a placeholder
  sha256. `Scripts/release.sh --upload` refuses to publish without it, and rewrites its
  version and sha256 lines.
- Signing identity: Apple Development `D9E2ED13…`, valid until 2027-10-24.

## Before 9:00 (Monday or Tuesday morning)

1. Deploy the landing from `main`, so the countdown is live and flips by itself:
   `git switch main && git pull && cd landing && pnpm run deploy`
2. Check <https://stare.alvaldes.workers.dev>: countdown visible, "Get notified" button.
3. Dry run: `docs/release/ship.sh --dry-run`. It runs every check, then builds and packs the DMG
   without publishing; it must print `signed by: Apple Development…`. If macOS asks for
   keychain access while signing, choose Always Allow. Open `dist/Stare.dmg`, drag Stare
   to Applications, launch it, grant Screen Recording, draw and capture once.

## At 9:00 PT (11:00 in Mexico City)

4. `docs/release/ship.sh` (local, in the git-ignored kit). In order it: checks everything again (main, clean tree, gh, signing
   identity, CHANGELOG section, cask in the tap, tag not taken), restores the README's
   Download link (reverts `0b7ad70`), links the demo video from the README, tags `v1.0.0` and pushes `main` and the tag, runs
   `Scripts/release.sh --upload` (GitHub release + DMG + Homebrew cask), swaps in the launch
   kit's release notes, redeploys the landing (its demo video section shows once the release
   exists), merges `feat/stare-video` into the portfolio's main and pushes it, checks the DMG URL and the cask version, and
   posts a macOS notification. Safe to re-run after a failure.

The rest of launch day (Show HN 9:05, X/LinkedIn/Instagram 9:15, Reddit 10:00, Product Hunt
Dec 16 00:01 PT) is in the local launch kit, `docs/release/README.md` (ignored by git).

## Verify

5. <https://github.com/alvaldes/stare/releases/latest/download/Stare.dmg> downloads 1.0.0.
6. Landing: reload; the countdown is gone, the pill says "Out now", the button says
   Download 1.0.0, and the Homebrew command with its copy button shows.
7. Browser download: the first launch is stopped by Gatekeeper; Privacy & Security →
   Open Anyway works (the cask caveat describes this path).
8. Homebrew from scratch (remove the local copy first):
   `brew update && brew install --cask alvaldes/tap/stare`, then launch it.
9. Mark the backlog's 1.0.0 entry as shipped in `odd/backlog.md`.

## If something fails

- `release.sh --upload` stops before publishing when the tree is dirty, HEAD is not tagged
  `v1.0.0`, the signature is ad-hoc, or the cask cannot be read or rewritten. Fix and re-run;
  it re-uploads with `--clobber` and edits the existing release.
- A broken DMG after publishing: fix on `main`, move the tag
  (`git tag -f v1.0.0 && git push -f origin v1.0.0`), re-run `--upload`.
- Not shippable on the day: set `site.releaseAt` to `2027-01-12T17:00:00Z`, redeploy the landing.
