#!/bin/bash
# Development mode: runs Boro straight from this folder, without installing it.
#
#   ./dev.sh          build what changed (debug, this Mac's chip only), then run that copy in
#                     place of the installed Boro. Run it again after every change.
#   ./dev.sh stop     quit the development copy and open /Applications/Boro.app again
#   ./dev.sh quit     quit Boro altogether (both copies) and open nothing
#   ./dev.sh status   say which copy is running
#
# Boro is opened with --no-settings here, so the Settings window does not come up each time.
#
# The bots' server (Server/) is started by the development copy and keeps running from one
# ./dev.sh to the next, so a rebuild of Boro does not wait for it. Its own files reload by
# themselves when saved. To restart it: ./dev.sh quit, then ./dev.sh.
#
# The development copy is build/dev/Boro.app. It is the same app as the installed one (same
# bundle identifier), so it shows your own settings and data, keeps the permissions you have
# already given, and Claude Code's hooks reach it. It is marked as a test build (BoroTestBuild
# in its Info.plist), so it never registers itself to open at login or as the Touch Bar helper:
# the installed Boro keeps both. /Applications/Boro.app is never changed here; when the work is
# done, ./build.sh install does that.
set -euo pipefail
cd "$(dirname "$0")"
# The real folder, not a link to it: macOS runs the app under its real path, and that is the
# path this script looks for when it checks, quits or restarts the development copy.
ROOT="$(pwd -P)"
DEV="$ROOT/build/dev"
APP="$DEV/Boro.app"
INSTALLED="/Applications/Boro.app"
MRA_SRC="$ROOT/Vendor/mediaremote-adapter"
BUNDLE_ID="app.boroformac.boro"
VERSION="${BORO_VERSION:-1.1.0}"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

# A path as a regular expression (for pgrep).
re() { printf '%s' "$1" | sed 's/[][\\.^$*+?(){}|]/\\&/g'; }
# Process ids of one copy of Boro, by the path it runs from. Isolated test instances run from
# other folders, so they are never matched.
pids_of() { pgrep -f "^$(re "$1")/Contents/MacOS/Boro( |\$)" || true; }

# Quit the installed copy and the development copy (a normal quit first, so Boro can tidy up).
quit_boro() {
  local pids
  pids="$(pids_of "$INSTALLED"; pids_of "$APP")"
  [ -n "$pids" ] || return 0
  # shellcheck disable=SC2086
  kill $pids 2>/dev/null || true
  for _ in $(seq 1 20); do
    [ -z "$(pids_of "$INSTALLED"; pids_of "$APP")" ] && return 0
    sleep 0.15
  done
  pids="$(pids_of "$INSTALLED"; pids_of "$APP")"
  # shellcheck disable=SC2086
  [ -z "$pids" ] || kill -9 $pids 2>/dev/null || true
}

status() {
  if [ -n "$(pids_of "$APP")" ]; then echo "Boro is running from the development copy: $APP"
  elif [ -n "$(pids_of "$INSTALLED")" ]; then echo "Boro is running from the installed copy: $INSTALLED"
  else echo "Boro is not running."; fi
}

case "${1:-run}" in
  status) status; exit 0 ;;
  stop|quit)
    quit_boro
    # Forget the development copy, so links and helpers only ever open the installed Boro.
    [ ! -d "$APP" ] || "$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true
    if [ "$1" = quit ]; then
      echo "==> Boro is not running now (./dev.sh runs the development copy, ./dev.sh stop the installed Boro)"
    elif [ -d "$INSTALLED" ]; then
      open "$INSTALLED" --args --no-settings
      echo "==> development copy stopped; the installed Boro is running again"
    else
      echo "==> development copy stopped (there is no $INSTALLED to open; ./build.sh install makes one)"
    fi
    exit 0 ;;
  run) ;;
  *) echo "usage: ./dev.sh [stop|quit|status]" >&2; exit 1 ;;
esac

mkdir -p "$DEV"
echo "==> swift build (debug)"
if ! swift build > "$DEV/build.log" 2>&1; then
  grep -E "error" "$DEV/build.log" | head -20 || true
  echo "Build failed (full log: $DEV/build.log). The Boro that is running was left alone." >&2
  exit 1
fi
BIN="$(swift build --show-bin-path)"

echo "==> updating $APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/mediaremote" "$APP/Contents/Frameworks"
cp -f "$BIN/Boro" "$BIN/boro-hook" "$BIN/boro-chrome-host" "$APP/Contents/MacOS/"
cp -f "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
# A test build: Boro then leaves the login item and the Touch Bar helper to the installed copy.
/usr/libexec/PlistBuddy -c "Add :BoroTestBuild bool true" "$APP/Contents/Info.plist"

# Resources, as build.sh lays them out. Copied on every run, so changed art and translations show up.
cp -f "$ROOT/Resources/Boro.icns" "$APP/Contents/Resources/Boro.icns"
rsync -a --delete "$ROOT/Resources/Characters/" "$APP/Contents/Resources/Characters/"
for L in "$ROOT"/Resources/*.lproj; do rsync -a --delete "$L/" "$APP/Contents/Resources/$(basename "$L")/"; done
rsync -a --delete --exclude key.pem "$ROOT/chrome-extension/" "$APP/Contents/Resources/chrome-extension/"
cp -f "$ROOT/Scripts/install-chrome-host.sh" "$APP/Contents/Resources/install-chrome-host.sh"
chmod +x "$APP/Contents/Resources/install-chrome-host.sh"
cp -f "$ROOT/THIRD-PARTY-NOTICES.md" "$ROOT/INSTALL-HOOKS.md" "$APP/Contents/Resources/"
[ ! -f "$ROOT/LICENSE" ] || cp -f "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE.txt"

# Sparkle.framework and the now-playing adapter change rarely: made once, then reused.
SPK="$APP/Contents/Frameworks/Sparkle.framework"
if [ ! -d "$SPK" ]; then
  echo "==> Sparkle.framework (first run)"
  SPARKLE_FW="$ROOT/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
  [ -d "$SPARKLE_FW" ] || { echo "Sparkle.framework not found; run: swift package resolve" >&2; exit 1; }
  ditto "$SPARKLE_FW" "$SPK"
  rm -rf "$SPK/Versions/B/XPCServices" "$SPK/XPCServices"
  cp -f "$ROOT/.build/artifacts/sparkle/Sparkle/LICENSE" "$APP/Contents/Resources/LICENSE-Sparkle.txt"
  codesign --force --sign - "$SPK/Versions/B/Autoupdate" 2>/dev/null
  codesign --force --sign - "$SPK/Versions/B/Updater.app" 2>/dev/null
  codesign --force --sign - "$SPK" 2>/dev/null
fi
FW="$APP/Contents/Resources/mediaremote/MediaRemoteAdapter.framework"
if [ ! -f "$FW/Versions/A/MediaRemoteAdapter" ] || [ -n "$(find "$MRA_SRC/src" "$MRA_SRC/include" -newer "$FW/Versions/A/MediaRemoteAdapter" -print -quit)" ]; then
  echo "==> MediaRemoteAdapter.framework (first run, or its source changed)"
  rm -rf "$FW"
  mkdir -p "$FW/Versions/A/Resources"
  clang -dynamiclib -O2 -fobjc-arc -fvisibility=default \
    -I"$MRA_SRC/include" -I"$MRA_SRC/src" \
    "$MRA_SRC"/src/adapter/*.m "$MRA_SRC/src/private/MediaRemote.m" "$MRA_SRC"/src/utility/*.m \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
    -o "$FW/Versions/A/MediaRemoteAdapter" 2> "$DEV/mra-warnings.txt" || { cat "$DEV/mra-warnings.txt"; exit 1; }
  ln -sfn A "$FW/Versions/Current"
  ln -sfn Versions/Current/MediaRemoteAdapter "$FW/MediaRemoteAdapter"
  ln -sfn Versions/Current/Resources "$FW/Resources"
  cat > "$FW/Versions/A/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
<key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
<key>CFBundleName</key><string>MediaRemoteAdapter</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>0.1.0</string>
</dict></plist>
PLIST
  codesign --force --sign - "$FW" 2>/dev/null
fi
cp -f "$MRA_SRC/bin/mediaremote-adapter.pl" "$APP/Contents/Resources/mediaremote/"
cp -f "$MRA_SRC/LICENSE" "$APP/Contents/Resources/mediaremote/LICENSE-mediaremote-adapter.txt"

# Signed like build.sh does it: the requirement is the bundle identifier, not this build's hash,
# so macOS keeps the Calendar, Location and Automation permissions from one build to the next.
sign() { codesign --force --sign - --identifier "$1" --requirements "=designated => identifier \"$1\"" "$2"; }
sign "$BUNDLE_ID.chromehost" "$APP/Contents/MacOS/boro-chrome-host" 2>/dev/null
sign "$BUNDLE_ID.hook" "$APP/Contents/MacOS/boro-hook" 2>/dev/null
sign "$BUNDLE_ID" "$APP" 2>/dev/null
codesign --verify --deep --strict "$APP" || { echo "The development copy's signature does not verify." >&2; exit 1; }

echo "==> running it in place of the installed Boro"
# The bots' server outlives this restart: the copy that quits leaves it running when it finds this
# mark, and the new copy takes it over. ./dev.sh stop and ./dev.sh quit stop the server as before.
mkdir -p "$HOME/Library/Caches/Boro" && touch "$HOME/Library/Caches/Boro/server.keep"
quit_boro
open "$APP" --args --no-settings
for _ in $(seq 1 30); do [ -n "$(pids_of "$APP")" ] && break; sleep 0.15; done
status
echo "    ./dev.sh again after each change  ·  ./dev.sh stop goes back to the installed Boro  ·  ./dev.sh quit closes Boro"
