#!/bin/zsh
# TestFlight from the CLI, same recipe as beach-coach's scripts/testflight.sh: Release archive, clean-PATH export +
# upload, then tag the commit ios-v<version>-<build> and push the branch and the tag to origin.
# (The ios- prefix keeps these apart from the web app's v0.0.N tags from deploy.mjs.)
#
#   ios/testflight.sh [--bump] [--no-push] [--dry-run]
#
# --bump: increment CURRENT_PROJECT_VERSION in project.yml and commit it ("ios build N") before archiving.
# Refuses uncommitted changes under ios/, so every upload is a commit. Xcode's signed-in Apple ID handles the auth:
# on "Failed to Use Accounts" / "missing Xcode-Token", sign in again in Xcode → Settings → Accounts and re-run.
# Logs under ~/Library/Logs/tognu-testflight/.
set -u
cd "$(dirname "$0")" || exit 1
BUMP=0; PUSH=1; DRY=0
for a in "$@"; do case $a in --bump) BUMP=1;; --no-push) PUSH=0;; --dry-run) DRY=1;; *) echo "unknown $a"; exit 2;; esac; done
# Untracked files count too: XcodeGen compiles everything in the source folders.
if [ -n "$(git status --porcelain -- . | head -1)" ]; then
  echo "uncommitted changes under ios/ — commit first:"; git status --short -- .; exit 1
fi
VER=$(grep -E '^\s*MARKETING_VERSION:' project.yml | head -1 | grep -oE '[0-9.]+')
BUILD=$(grep -E '^\s*CURRENT_PROJECT_VERSION:' project.yml | head -1 | grep -oE '[0-9]+')
[ $BUMP = 1 ] && BUILD=$((BUILD + 1))
TAG="ios-v$VER-$BUILD"
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then echo "tag $TAG exists — bump the build number (--bump)"; exit 1; fi
LOGS=$HOME/Library/Logs/tognu-testflight
ARCHIVE=$HOME/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)/Tognu-build$BUILD.xcarchive
[ $DRY = 1 ] && { echo "dry run: would archive $ARCHIVE, upload, tag $TAG and push"; exit 0; }
if [ $BUMP = 1 ]; then
  sed -i '' -E "s/(CURRENT_PROJECT_VERSION: )\"[0-9]+\"/\1\"$BUILD\"/" project.yml
  git commit -q -m "ios build $BUILD" -- project.yml || exit 1
  echo "== bumped to build $BUILD (committed)"
fi
COMMIT=$(git rev-parse --short=10 HEAD); BRANCH=$(git rev-parse --abbrev-ref HEAD)
echo "== $TAG = $COMMIT ($BRANCH); archive $ARCHIVE"
mkdir -p $LOGS
xcodegen generate >/dev/null || exit 1
echo "== archive (Release)"
xcodebuild -project Tognu.xcodeproj -scheme Tognu -destination 'generic/platform=iOS' -configuration Release archive -archivePath "$ARCHIVE" -allowProvisioningUpdates > $LOGS/archive-$BUILD.log 2>&1
if ! grep -q '\*\* ARCHIVE SUCCEEDED \*\*' $LOGS/archive-$BUILD.log; then
  grep -E 'error:' $LOGS/archive-$BUILD.log | head -5; echo "archive failed: $LOGS/archive-$BUILD.log"; exit 1
fi
echo "== export + upload (clean PATH: Homebrew's rsync breaks Xcode's IPA step)"
env PATH="/usr/bin:/bin:/usr/sbin:/sbin" xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist ExportOptions.plist -allowProvisioningUpdates > $LOGS/export-$BUILD.log 2>&1
if ! grep -qE 'EXPORT SUCCEEDED|Uploaded package|Upload succeeded' $LOGS/export-$BUILD.log; then
  grep -E 'error:|Failed|missing Xcode-Token' $LOGS/export-$BUILD.log | head -5; echo "export failed: $LOGS/export-$BUILD.log (fix and re-run without --bump)"; exit 1
fi
echo "== uploaded build $BUILD"
git tag -a "$TAG" -m "TestFlight $VER ($BUILD) from $COMMIT on $BRANCH, $(date '+%Y-%m-%d %H:%M')"
echo "== tagged $TAG"
if [ $PUSH = 1 ]; then
  git push -u origin "$BRANCH" 2>&1 | tail -1
  git push origin "$TAG" 2>&1 | tail -1
  echo "== pushed $BRANCH and $TAG to origin"
fi
