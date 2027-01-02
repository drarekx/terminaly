#!/bin/zsh
# Publishes a release that installed copies pick up through Sparkle.
#   scripts/release.sh 0.2.0 ["release notes"]
# Goes to GitLab (where the app looks for updates) and to GitHub.
# Needs: clean git tree on main, `origin` pushing to both, `gh` and `glab` logged in, the Sparkle EdDSA private key in the login Keychain.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?usage: scripts/release.sh <version> [notes]}"
NOTES="${2:-Terminaly $VERSION}"
TAG="v$VERSION"
REPO="drarekx/terminaly"
export GITLAB_HOST="git.mrdrarek.es"
GITLAB="https://$GITLAB_HOST/drarek/terminaly"
PROJECT="projects/drarek%2Fterminaly"
PACKAGE="https://$GITLAB_HOST/api/v4/$PROJECT/packages/generic/terminaly/$VERSION"
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"

[[ -z "$(git status --porcelain)" ]] || { echo "working tree not clean"; exit 1; }
[[ "$(git branch --show-current)" == "main" ]] || { echo "release from main"; exit 1; }
git rev-parse "$TAG" >/dev/null 2>&1 && { echo "$TAG already exists"; exit 1; }

echo "$VERSION" > VERSION
git diff --quiet VERSION || git commit -m "Release $VERSION" VERSION
./scripts/bundle.sh release
BUILD="$(git rev-list --count HEAD)"

ZIP="build/Terminaly-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent build/Terminaly.app "$ZIP"
cp "$ZIP" build/Terminaly.zip   # stable name for install.sh (releases/latest/download/Terminaly.zip)
SIGNATURE="$("$SPARKLE_BIN/sign_update" "$ZIP")"   # sparkle:edSignature="…" length="…"

# The feed of each place points to its own download: copies up to 0.17.0 read the one on GitHub.
appcast() {   # <release notes> <zip>
cat <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Terminaly</title>
    <item>
      <title>$VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>$1</sparkle:releaseNotesLink>
      <enclosure url="$2"
                 type="application/octet-stream" $SIGNATURE />
    </item>
  </channel>
</rss>
XML
}
mkdir -p build/github build/gitlab
appcast "https://github.com/$REPO/releases/tag/$TAG" "https://github.com/$REPO/releases/download/$TAG/Terminaly-$VERSION.zip" > build/github/appcast.xml
appcast "$GITLAB/-/releases/$TAG" "$PACKAGE/Terminaly-$VERSION.zip" > build/gitlab/appcast.xml

git tag "$TAG"
git push origin main "$TAG"

# The files first and the release last: the release is what makes this version the latest one.
links="[]"
for file in "$ZIP" build/Terminaly.zip build/gitlab/appcast.xml; do
  name="$(basename "$file")"
  glab api -X PUT "$PROJECT/packages/generic/terminaly/$VERSION/$name" -H "Content-Type: application/octet-stream" --input "$file" >/dev/null
  links="$(jq -c --arg n "$name" --arg u "$PACKAGE/$name" '. + [{name: $n, url: $u, direct_asset_path: ("/" + $n), link_type: "package"}]' <<<"$links")"
done
jq -n --arg t "$TAG" --arg n "Terminaly $VERSION" --arg d "$NOTES" --argjson l "$links" \
  '{tag_name: $t, name: $n, description: $d, assets: {links: $l}}' > build/gitlab/release.json
glab api -X POST "$PROJECT/releases" -H "Content-Type: application/json" --input build/gitlab/release.json >/dev/null
# What a copy of the app would download: GitLab can answer 200 with a web page instead of the file.
FEED="$(/usr/libexec/PlistBuddy -c 'Print SUFeedURL' build/Terminaly.app/Contents/Info.plist)"
curl -fsSL "$FEED" | cmp - build/gitlab/appcast.xml || { echo "the feed on GitLab is not the one just published: $FEED"; exit 1; }
curl -fsSL "$PACKAGE/Terminaly-$VERSION.zip" | cmp - "$ZIP" || { echo "the zip on GitLab is not the one just published"; exit 1; }
gh release create "$TAG" "$ZIP" build/Terminaly.zip build/github/appcast.xml --repo "$REPO" --title "Terminaly $VERSION" --notes "$NOTES"
echo "Released $TAG (build $BUILD)"
