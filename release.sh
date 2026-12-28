#!/bin/bash

set -euo pipefail
cd "$(dirname "$0")"

fail() { echo "Error: $*" >&2; exit 1; }

# Configuration
PLIST_PATH="Quitty/Info.plist"
PBXPROJ_PATH="Quitty.xcodeproj/project.pbxproj"
RESULT_DIR="./dist"

# Helper function to get current version
get_current_version() {
    grep -A 1 "CFBundleShortVersionString" "$PLIST_PATH" | grep "<string>" | sed -E 's/.*<string>(.*)<\/string>.*/\1/'
}

# Helper function to get current build
get_current_build() {
    grep -A 1 "CFBundleVersion" "$PLIST_PATH" | grep "<string>" | sed -E 's/.*<string>(.*)<\/string>.*/\1/'
}

CURRENT_VERSION=$(get_current_version)
CURRENT_BUILD=$(get_current_build)

echo "----------------------------------------"
echo "Current Version: $CURRENT_VERSION"
echo "Current Build  : $CURRENT_BUILD"
echo "----------------------------------------"

SKIP_BUILD=false
NEW_VERSION_ARG=""

# Parse arguments
while [[ "$#" -gt 0 ]]; do
    case $1 in
        -s|--skip-build) SKIP_BUILD=true ;;
        *) NEW_VERSION_ARG="$1" ;;
    esac
    shift
done

if [ "$SKIP_BUILD" = "true" ]; then
    # When skipping build, default to current version/build if not specified
    if [ -z "$NEW_VERSION_ARG" ]; then
        NEW_VERSION="$CURRENT_VERSION"
    else
        NEW_VERSION="$NEW_VERSION_ARG"
    fi
    NEW_BUILD="$CURRENT_BUILD"
    echo "⏩ Skipping build step. Using current version $NEW_VERSION (Build $NEW_BUILD)."
else
    if [ -z "$NEW_VERSION_ARG" ]; then
        read -r -p "Version (Enter to keep $CURRENT_VERSION): " NEW_VERSION || exit 1
        NEW_VERSION="${NEW_VERSION:-$CURRENT_VERSION}"
    else
        NEW_VERSION="$NEW_VERSION_ARG"
    fi

fi

[[ "$NEW_VERSION" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]] || fail "Expected a version like 1.2.3"
TAG="v$NEW_VERSION"
BRANCH=$(git symbolic-ref --short HEAD)
DMG="$RESULT_DIR/Quitty.dmg"
gh auth status --hostname github.com >/dev/null
REMOTE_TAG=$(git ls-remote origin "refs/tags/$TAG")
if [ "$SKIP_BUILD" = true ]; then
    [[ "$NEW_VERSION" = "$CURRENT_VERSION" ]] || fail "Version does not match Info.plist"
else
    if [[ -n "$REMOTE_TAG" ]] || git show-ref --verify --quiet "refs/tags/$TAG"; then
        fail "$TAG already exists. Choose a new version."
    fi
    [[ -n "${APPLE_ID:-}" && -n "${APPLE_PASSWORD:-}" ]] || fail "Apple notarization credentials required"
    # Determine NEW_BUILD (Always increment for new builds)
    NEW_BUILD=$((CURRENT_BUILD + 1))
    
    echo "🚀 Preparing local release $NEW_VERSION (Build $NEW_BUILD)..."

    # 1. Update Version Files
    sed -i '' -E "/<key>CFBundleShortVersionString<\/key>/{n;s/<string>.*<\/string>/<string>$NEW_VERSION<\/string>/;}" "$PLIST_PATH"
    sed -i '' -E "/<key>CFBundleVersion<\/key>/{n;s/<string>.*<\/string>/<string>$NEW_BUILD<\/string>/;}" "$PLIST_PATH"
    sed -i '' "s/MARKETING_VERSION = .*;/MARKETING_VERSION = $NEW_VERSION;/" "$PBXPROJ_PATH"
    sed -i '' "s/CURRENT_PROJECT_VERSION = .*;/CURRENT_PROJECT_VERSION = $NEW_BUILD;/" "$PBXPROJ_PATH"

    echo "✅ Local configuration updated."

    # 2. Run Local Build
    chmod +x package.sh
    ./package.sh "$NEW_VERSION" || exit $?

    if [ ! -f "${RESULT_DIR}/Quitty.dmg" ]; then
        echo "❌ Local Build Failed: Quitty.dmg not found in ${RESULT_DIR}"
        exit 1
    fi
fi

# Validate reused artifacts too, before changing any Git refs.
xcrun stapler validate "$DMG"
SHA=$(shasum -a 256 "$DMG" | awk '{print $1}')
feed_value() {
    xmllint --xpath "string(/rss/channel/item[1]/$1)" appcast.xml
}
[[ $(feed_value "*[local-name()='shortVersionString']") = "$NEW_VERSION" &&
   $(feed_value "*[local-name()='version']") = "$NEW_BUILD" &&
   $(feed_value 'enclosure/@url') = "https://github.com/chentao1006/quitty/releases/download/$TAG/Quitty.dmg" &&
   $(feed_value 'enclosure/@length') = "$(stat -f%z "$DMG")" &&
   -n $(feed_value "enclosure/@*[local-name()='edSignature']") ]] || fail "Appcast mismatch"

# Retry only from the original release commit. Never move or delete a tag.
if git show-ref --verify --quiet "refs/tags/$TAG"; then
    [[ $(git rev-parse "$TAG^{commit}") = "$(git rev-parse HEAD)" && -z $(git status --porcelain) ]] ||
        fail "$TAG exists with different content"
else
    [[ -z "$REMOTE_TAG" ]] || fail "$TAG already exists on origin"
    git add "$PLIST_PATH" "$PBXPROJ_PATH" appcast.xml
    git diff --quiet || fail "Stage remaining source changes before releasing"
    git diff --cached --check
    if ! git diff --cached --quiet; then
        git commit -m "chore: release version $NEW_VERSION build $NEW_BUILD"
    fi
    git tag -a "$TAG" -m "Release $TAG"
fi
git push origin "refs/tags/$TAG"

# Upload to a draft, then verify GitHub's digest before publishing the feed.
if ! gh release view "$TAG" >/dev/null 2>&1; then
    gh release create "$TAG" --verify-tag --draft --title "Release $TAG" \
        --notes "${RELEASE_NOTES:-Quitty $NEW_VERSION (Build $NEW_BUILD)}"
fi
asset_digest() {
    gh release view "$TAG" --json assets --jq '.assets[] | select(.name == "Quitty.dmg") | .digest'
}
if [[ -z "$(asset_digest)" ]]; then
    [[ $(gh release view "$TAG" --json isDraft --jq .isDraft) = true ]] || fail "Published release missing DMG"
    gh release upload "$TAG" "$DMG"
fi
[[ $(asset_digest) = "sha256:$SHA" ]] || fail "GitHub DMG checksum mismatch"
if [[ $(gh release view "$TAG" --json isDraft --jq .isDraft) = true ]]; then
    gh release edit "$TAG" --draft=false --latest
fi
[[ $(gh release view "$TAG" --json isDraft --jq .isDraft) = false ]] || fail "Release still in draft"
git push origin "$BRANCH"

if [[ "${SKIP_HOMEBREW_RELEASE:-0}" != 1 ]]; then
    bash release-to-brew.sh "$DMG" "$NEW_VERSION"
fi
echo "Published $TAG"
