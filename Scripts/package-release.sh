#!/bin/bash
# Builds a release of Boro and packs it for GitHub Releases.
#
#   Scripts/package-release.sh [version]          e.g. Scripts/package-release.sh 1.1.0
#
# Output in dist/ (or $DIST_DIR):
#   Boro.zip          Boro.app (universal, ad-hoc signed). The Chrome extension is inside it.
#   Boro.zip.sha256   checksum file in shasum format, used by Scripts/install.sh
#
# Options (environment):
#   ARCH=arm64|x86_64|universal   passed to build.sh (default universal)
#   SKIP_BUILD=1                  pack the existing build/Boro.app without rebuilding
#   DIST_DIR=<dir>                where to write the files (default dist/)
#   APPCAST=<file>                appcast to add this release to (default $DIST_DIR/appcast.xml);
#                                 for a real release: APPCAST=../boro-site/public/appcast.xml
#   NOTES=<file>                  release notes for the update window (default packaging/release-notes/<version>.md)
#   SKIP_APPCAST=1                only build and zip; no Sparkle signature or appcast entry
#
# Also writes, unless SKIP_APPCAST=1:
#   appcast.xml         the Sparkle update feed with this release on top, its zip signed with the
#                       EdDSA key from this Mac's Keychain (see Scripts/make-appcast.sh)
#
# There is no paid Apple Developer account, so the app is ad-hoc signed, not notarised.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-${BORO_VERSION:-1.1.0}}"
DIST="${DIST_DIR:-$ROOT/dist}"
APP="$ROOT/build/Boro.app"
ZIP="$DIST/Boro.zip"

[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}([.-][A-Za-z0-9]+)?$ ]] || { echo "Version must look like 1.0.0" >&2; exit 1; }

if [ "${SKIP_BUILD:-0}" != "1" ]; then
  echo "==> Building Boro $VERSION"
  BORO_VERSION="$VERSION" "$ROOT/build.sh"
fi
[ -d "$APP" ] || { echo "No app at $APP. Run without SKIP_BUILD=1." >&2; exit 1; }

echo "==> Checking the app"
ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
[ "$ID" = "app.boroformac.boro" ] || { echo "Unexpected bundle id $ID" >&2; exit 1; }
# build.sh ad-hoc signs the bundle; make sure the signature is still valid before packing.
codesign --verify --deep --strict "$APP"
echo "    bundle id $ID, version $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist"), archs: $(lipo -archs "$APP/Contents/MacOS/Boro")"

echo "==> Zipping"
mkdir -p "$DIST"
rm -f "$ZIP" "$ZIP.sha256"
# ditto keeps the bundle structure, symlinks and signature intact; Boro.app is at the zip root.
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
(cd "$DIST" && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")

if [ "${SKIP_APPCAST:-0}" != "1" ]; then
  # An app without SUPublicEDKey has in-app updates switched off, so there is nothing to sign for.
  if /usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$APP/Contents/Info.plist" >/dev/null 2>&1; then
    "$ROOT/Scripts/make-appcast.sh" --zip "$ZIP" --appcast "${APPCAST:-$DIST/appcast.xml}" ${NOTES:+--notes "$NOTES"}
  else
    echo "==> In-app updates are off in this build (no SUPublicEDKey): no appcast"
  fi
fi

SHA="$(cut -d' ' -f1 "$ZIP.sha256")"
echo "==> Done"
echo "    $ZIP ($(du -h "$ZIP" | cut -f1))"
echo "    $ZIP.sha256  $SHA"
echo "    Upload both to a GitHub release tagged v$VERSION, then publish appcast.xml (see Scripts/make-appcast.sh)."
echo "    Homebrew cask: version \"$VERSION\", sha256 \"$SHA\""
