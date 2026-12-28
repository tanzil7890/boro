#!/bin/bash
# Installs Boro for Mac from GitHub Releases, without the App Store or a paid Apple account.
#
#   BORO_REPO=<owner>/<repo> Scripts/install.sh      the latest release of that GitHub repository
#   Scripts/install.sh --local dist/Boro.zip          a zip packed with Scripts/package-release.sh
#   Scripts/install.sh --uninstall
#
# Boro has no download location of its own yet, so a download needs BORO_REPO.
#
# Options:
#   --version <x.y.z>       install that release instead of the latest
#   --local <Boro.zip>    install from a zip on disk (needs Boro.zip.sha256 next to it)
#   --dest <folder>         install somewhere other than /Applications
#   --extension-id <id>     also allow a Chrome extension ID you loaded from another folder
#   --no-chrome             skip the Chrome (Cinema mode) setup
#   --no-open               do not open Boro after installing
#   --uninstall             remove Boro.app and its Chrome setup (your settings are kept;
#                           the Chrome setup stays if --no-chrome or if it belongs to another copy)
#
# What it does: downloads Boro.zip and its SHA-256 checksum, checks them, copies Boro.app to
# /Applications, removes the download quarantine flag from Boro.app only (the app is ad-hoc
# signed, not notarised), sets up the Chrome connection for Cinema mode and opens the app.
set -euo pipefail

REPO="${BORO_REPO:-}"
BUNDLE_ID="app.boroformac.boro"
APP_NAME="Boro.app"
DEST="/Applications"
VERSION=""
LOCAL_ZIP=""
EXTENSION_ID=""
CHROME=1
OPEN=1
MODE="install"

say()  { printf '==> %s\n' "$*"; }
info() { printf '    %s\n' "$*"; }
die()  { printf 'Error: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="${2:-}"; [ -n "$VERSION" ] || die "--version needs a value"; shift 2 ;;
    --local) LOCAL_ZIP="${2:-}"; [ -n "$LOCAL_ZIP" ] || die "--local needs a zip path"; shift 2 ;;
    --dest) DEST="${2:-}"; [ -n "$DEST" ] || die "--dest needs a folder"; shift 2 ;;
    --extension-id) EXTENSION_ID="${2:-}"; shift 2 ;;
    --no-chrome) CHROME=0; shift ;;
    --no-open) OPEN=0; shift ;;
    --uninstall) MODE="uninstall"; shift ;;
    -h|--help)
      echo "Usage: install.sh [--version x.y.z] [--local Boro.zip] [--dest folder] [--extension-id id] [--no-chrome] [--no-open] [--uninstall]"
      exit 0 ;;
    *) die "unknown option $1 (try --help)" ;;
  esac
done

[ "$(uname -s)" = "Darwin" ] || die "Boro runs on macOS only."
TARGET="$DEST/$APP_NAME"

quit_boro() {
  # Only our own app: matched by its full executable path, never by a bare process name.
  if pgrep -f "$TARGET/Contents/MacOS/Boro" >/dev/null 2>&1; then
    info "Quitting the running Boro"
    osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "$TARGET/Contents/MacOS/Boro" >/dev/null 2>&1 || break; sleep 0.3; done
    pkill -f "$TARGET/Contents/MacOS/Boro" 2>/dev/null || true
  fi
  pkill -f "$TARGET/Contents/Library/LoginItems/BoroBar.app" 2>/dev/null || true
}

is_boro() {
  [ -f "$1/Contents/Info.plist" ] &&
    [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null)" = "$BUNDLE_ID" ]
}

if [ "$MODE" = "uninstall" ]; then
  say "Uninstalling Boro from $DEST"
  if [ -e "$TARGET" ]; then
    is_boro "$TARGET" || die "$TARGET is not Boro for Mac ($BUNDLE_ID); leaving it alone."
    quit_boro
    # The Chrome setup is shared by every copy of Boro: remove it only when it belongs to this
    # copy (its host file points inside $TARGET), and never with --no-chrome.
    HOST_FILE="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts/app.boroformac.boro.json"
    if [ "$CHROME" = 1 ] && [ -x "$TARGET/Contents/Resources/install-chrome-host.sh" ] \
       && { [ ! -f "$HOST_FILE" ] || grep -qF "\"$TARGET/Contents/MacOS/" "$HOST_FILE"; }; then
      BORO_APP="$TARGET" "$TARGET/Contents/Resources/install-chrome-host.sh" --uninstall >/dev/null || true
    fi
    rm -rf "$TARGET"
    info "Removed $TARGET"
  else
    info "Boro is not installed in $DEST"
  fi
  info "Your settings were kept. To remove them too:"
  info "  defaults delete $BUNDLE_ID"
  info "  rm -rf \"\$HOME/Library/Application Support/Boro\" \"\$HOME/Library/Caches/Boro\""
  info "If you added the Claude Code hooks, remove them from ~/.claude/settings.json."
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/boro-install.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

if [ -n "$LOCAL_ZIP" ]; then
  say "Using local release $LOCAL_ZIP"
  [ -f "$LOCAL_ZIP" ] || die "no file at $LOCAL_ZIP"
  [ -f "$LOCAL_ZIP.sha256" ] || die "no checksum file at $LOCAL_ZIP.sha256"
  cp "$LOCAL_ZIP" "$WORK/Boro.zip"
  cp "$LOCAL_ZIP.sha256" "$WORK/Boro.zip.sha256"
else
  [[ "$REPO" =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] || die "Boro has no download location yet. Set BORO_REPO=<owner>/<repo> (a GitHub repository with Boro releases), or use --local Boro.zip."
  if [ -n "$VERSION" ]; then BASE="https://github.com/$REPO/releases/download/v${VERSION#v}"
  else BASE="https://github.com/$REPO/releases/latest/download"; fi
  say "Downloading Boro from $BASE"
  curl -fL --proto '=https' --tlsv1.2 --retry 2 -o "$WORK/Boro.zip" "$BASE/Boro.zip" || die "download failed: $BASE/Boro.zip"
  curl -fsSL --proto '=https' --tlsv1.2 --retry 2 -o "$WORK/Boro.zip.sha256" "$BASE/Boro.zip.sha256" || die "download failed: $BASE/Boro.zip.sha256"
fi

say "Checking the SHA-256 checksum"
EXPECTED="$(awk '{print $1; exit}' "$WORK/Boro.zip.sha256")"
[[ "$EXPECTED" =~ ^[0-9a-fA-F]{64}$ ]] || die "the checksum file is not valid"
ACTUAL="$(shasum -a 256 "$WORK/Boro.zip" | awk '{print $1}')"
[ "$(printf '%s' "$EXPECTED" | tr 'A-F' 'a-f')" = "$ACTUAL" ] || die "checksum mismatch (expected $EXPECTED, got $ACTUAL). Nothing was installed."
info "OK $ACTUAL"

say "Unpacking"
ditto -x -k "$WORK/Boro.zip" "$WORK/unzipped"
NEW="$WORK/unzipped/$APP_NAME"
is_boro "$NEW" || die "the download does not contain $APP_NAME with bundle id $BUNDLE_ID"
codesign --verify --deep --strict "$NEW" 2>/dev/null || die "the app's signature is broken"

say "Installing to $TARGET"
mkdir -p "$DEST" 2>/dev/null || true
[ -w "$DEST" ] || die "cannot write to $DEST. Run again with --dest \"\$HOME/Applications\", or fix the folder's permissions."
if [ -e "$TARGET" ]; then
  is_boro "$TARGET" || die "$TARGET exists and is not Boro for Mac; leaving it alone."
  quit_boro
  rm -rf "$TARGET"
fi
ditto "$NEW" "$TARGET"
# The app is ad-hoc signed, not notarised. Remove the download quarantine flag from Boro only,
# so macOS opens it without the "cannot be opened" warning. Nothing else is changed.
xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
info "Installed $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$TARGET/Contents/Info.plist")"

if [ "$CHROME" = "1" ]; then
  say "Setting up Cinema mode for Chrome"
  BORO_APP="$TARGET" "$TARGET/Contents/Resources/install-chrome-host.sh" ${EXTENSION_ID:+--extension-id "$EXTENSION_ID"} | sed 's/^/    /'
fi

if [ "$OPEN" = "1" ]; then
  say "Opening Boro"
  open "$TARGET"
fi
say "Done. Boro lives in the menu bar (capsule icon). Uninstall with --uninstall."
