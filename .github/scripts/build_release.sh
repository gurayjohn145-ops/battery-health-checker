#!/usr/bin/env bash
# Builds the flashable module zip + update.json + release notes from module.prop / CHANGELOG.md.
# Used by .github/workflows/release.yml, but you can also run it by hand:  bash .github/scripts/build_release.sh
set -euo pipefail

REPO="${GITHUB_REPOSITORY:-YOUR_USERNAME/YOUR_REPO}"
BRANCH="${UPDATE_BRANCH:-main}"

prop() { grep -m1 "^$1=" module.prop | cut -d= -f2- | tr -d '\r'; }

[ -f module.prop ] || { echo "::error::module.prop not found in repo root"; exit 1; }
ID="$(prop id)"; VERSION="$(prop version)"; VERCODE="$(prop versionCode)"
[ -n "$ID" ] && [ -n "$VERSION" ] || { echo "::error::module.prop needs id= and version="; exit 1; }
case "$VERCODE" in ''|*[!0-9]*) echo "::error::versionCode must be a whole number (got '$VERCODE')"; exit 1 ;; esac

TAG="${VERSION%%-*}"                     # v4.5.5-KSU-NEXT -> v4.5.5
ZIP="BATTERY_HEALTH_CHECKER_${TAG//./_}.zip"   # BATTERY_HEALTH_CHECKER_v4_5_5.zip
rm -rf dist stage; mkdir -p dist stage

# stage the module files only (no repo clutter), and point the module at update.json
tar --exclude='./.git' --exclude='./.github' --exclude='./dist' --exclude='./stage' \
    --exclude='./README.md' --exclude='./CHANGELOG.md' --exclude='./LICENSE' \
    --exclude='./update.json' --exclude='./.gitignore' -cf - . | tar -xf - -C stage
sed -i 's/\r$//' stage/module.prop
sed -i '/^updateJson=/d' stage/module.prop
[ -n "$(tail -c1 stage/module.prop)" ] && echo >> stage/module.prop
echo "updateJson=https://raw.githubusercontent.com/${REPO}/${BRANCH}/update.json" >> stage/module.prop
(cd stage && zip -r -X -q "../dist/$ZIP" .)
unzip -p "dist/$ZIP" module.prop >/dev/null   # module.prop must sit at the zip root

# release notes = the newest section of CHANGELOG.md
if [ -f CHANGELOG.md ]; then
  awk '/^## /{n++} n==1' CHANGELOG.md | sed '1d' > dist/notes.md
fi
[ -s dist/notes.md ] || echo "Release $TAG" > dist/notes.md

# what KernelSU reads to detect a new version
cat > update.json <<JSON
{
  "version": "${VERSION}",
  "versionCode": ${VERCODE},
  "zipUrl": "https://github.com/${REPO}/releases/download/${TAG}/${ZIP}",
  "changelog": "https://raw.githubusercontent.com/${REPO}/${BRANCH}/CHANGELOG.md"
}
JSON

echo "id=$ID  version=$VERSION  versionCode=$VERCODE  tag=$TAG  zip=$ZIP"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  { echo "tag=$TAG"; echo "zip=$ZIP"; echo "version=$VERSION"; echo "versioncode=$VERCODE"; } >> "$GITHUB_OUTPUT"
fi
