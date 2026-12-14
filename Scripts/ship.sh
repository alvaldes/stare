#!/usr/bin/env bash
# Ships the version in Resources/Info.plist in one command: checks everything that
# could stop the release before anything public happens, then tags, publishes the
# GitHub release with the DMG, updates the Homebrew cask, and redeploys the landing.
#
#   Scripts/ship.sh --dry-run   checks, then builds and packs the DMG locally; publishes nothing
#   Scripts/ship.sh             the release
#
# Safe to re-run: an existing tag on HEAD is reused, and Scripts/release.sh
# re-uploads the DMG with --clobber and edits an existing release.
set -euo pipefail

dry_run=false
case "${1:-}" in
  "") ;;
  --dry-run) dry_run=true ;;
  *) echo "usage: Scripts/ship.sh [--dry-run]" >&2; exit 64 ;;
esac

root="$(git rev-parse --show-toplevel)"
cd "$root"

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
fail() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; notify "Stare release failed: $*"; exit 1; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
notify() { osascript -e "display notification \"${1//\"/\\\"}\" with title \"Stare ship\"" >/dev/null 2>&1 || true; }

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
tag="v$version"
kit_notes="docs/release/github/release-notes.md"
readme_note_commit="0b7ad70"

# 1. Preflight: nothing public happens until all of these pass.
step "Checking Stare $version before publishing anything"
[[ "$(git branch --show-current)" == "main" ]] || fail "not on main; run: git switch main"
[[ -z "$(git status --porcelain)" ]] || fail "the working tree has changes; commit or stash them first"
git pull --ff-only --quiet || fail "git pull failed; main diverged from origin"
gh auth status >/dev/null 2>&1 || fail "gh is not signed in; run: gh auth login"
grep -q 'Apple Development' <<<"$(security find-identity -v -p codesigning)" \
  || fail "no Apple Development signing identity in the keychain"
Scripts/release-notes.sh "$version" >/dev/null || fail "CHANGELOG.md has no \"## $version\" section"
gh api repos/alvaldes/homebrew-tap/contents/Casks/stare.rb --silent \
  || fail "Casks/stare.rb is missing from alvaldes/homebrew-tap"
remote_tag="$(git ls-remote --tags origin "refs/tags/$tag^{}" | cut -f1)"
[[ -z "$remote_tag" ]] && remote_tag="$(git ls-remote --tags origin "refs/tags/$tag" | cut -f1)"
if [[ -n "$remote_tag" && "$remote_tag" != "$(git rev-parse HEAD)" ]]; then
  fail "$tag already exists on origin at another commit ($remote_tag)"
fi
echo "All checks passed."

if $dry_run; then
  step "Dry run: building and packing the DMG (nothing is published)"
  Scripts/release.sh
  echo
  echo "Dry run OK. Open dist/Stare.dmg and try the app; then run Scripts/ship.sh."
  notify "Dry run OK for Stare $version"
  exit 0
fi

# 2. The README stops saying "Out December 15" and links the download again.
if grep -q 'Out December 15' README.md; then
  step "Restoring the README's Download link"
  git revert --no-edit "$readme_note_commit" || fail "could not revert $readme_note_commit; fix README.md by hand"
fi

# 3. Tag and push.
step "Tagging $tag and pushing"
if ! git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
  git tag -a "$tag" -m "Stare $version"
fi
[[ "$(git rev-parse "$tag^{commit}")" == "$(git rev-parse HEAD)" ]] || fail "local tag $tag is not on HEAD"
git push origin main
git push origin "$tag"

# 4. Build, sign, pack, create the GitHub release and update the Homebrew cask.
step "Publishing the release and the Homebrew cask"
Scripts/release.sh --upload || fail "Scripts/release.sh --upload failed (see above); re-run Scripts/ship.sh after fixing it"

# 5. The launch kit's fuller release notes, when present.
if [[ -f "$kit_notes" ]]; then
  step "Using the launch kit's release notes"
  gh release edit "$tag" --notes-file "$kit_notes" || warn "could not set the kit's notes; the CHANGELOG notes stay"
fi

# 6. Redeploy the landing from main (it switches to "Out now" once the release exists).
step "Deploying the landing"
(cd landing && pnpm install --frozen-lockfile --silent && pnpm run deploy) \
  || warn "the landing deploy failed; run: cd landing && pnpm run deploy"

# 7. Verify what users will hit.
step "Verifying"
dmg_url="https://github.com/alvaldes/stare/releases/latest/download/Stare.dmg"
status="$(curl -sL -o /dev/null -w '%{http_code}' "$dmg_url")"
if [[ "$status" == "200" ]]; then echo "DMG download: OK"; else warn "DMG download returned HTTP $status"; fi
cask_version="$(gh api repos/alvaldes/homebrew-tap/contents/Casks/stare.rb -q .content | base64 -D | sed -n 's/^ *version "\(.*\)"/\1/p')"
if [[ "$cask_version" == "$version" ]]; then echo "Homebrew cask: $cask_version"; else warn "the cask says $cask_version, expected $version"; fi

echo
echo "Stare $version is out."
echo "  Release:  https://github.com/alvaldes/stare/releases/tag/$tag"
echo "  Landing:  https://stare.alvaldes.workers.dev"
echo "  Homebrew: brew update && brew install --cask alvaldes/tap/stare"
notify "Stare $version is out"
