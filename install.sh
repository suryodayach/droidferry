#!/bin/bash
# Installs the newest Droidferry release into Applications and opens it.
#
#   curl -fsSL https://raw.githubusercontent.com/suryodayach/droidferry/main/install.sh | bash
#
# Set DROIDFERRY_DIR to install somewhere else.
set -euo pipefail

url="https://github.com/suryodayach/droidferry/releases/latest/download/Droidferry.zip"

[ "$(uname)" = Darwin ] || { echo "Droidferry is a Mac app, and this is not a Mac."; exit 1; }
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 14 ] || { echo "Droidferry needs macOS 14 or later. This Mac has $(sw_vers -productVersion)."; exit 1; }

dest="${DROIDFERRY_DIR:-/Applications}"
if [ -z "${DROIDFERRY_DIR:-}" ] && [ ! -w "$dest" ]; then dest="$HOME/Applications"; fi
mkdir -p "$dest"
app="$dest/Droidferry.app"

# Replacing an app while it runs leaves it half old and half new.
if pgrep -f "$app/Contents/MacOS/Droidferry" >/dev/null; then
  echo "Droidferry is running. Quit it, then run this again."
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "Downloading Droidferry..."
curl -fL --progress-bar -o "$tmp/Droidferry.zip" "$url"
ditto -xk "$tmp/Droidferry.zip" "$tmp/unpacked"
new="$tmp/unpacked/Droidferry.app"

id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$new/Contents/Info.plist" 2>/dev/null || true)
[ "$id" = org.droidferry.Droidferry ] || { echo "The download is not Droidferry, so nothing was installed."; exit 1; }
codesign --verify --strict "$new" 2>/dev/null || { echo "The download is damaged, so nothing was installed."; exit 1; }
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$new/Contents/Info.plist")

rm -rf "$app"
ditto "$new" "$app"
# macOS blocks apps that are marked as downloaded and that Apple has not checked.
# curl does not add that mark. This clears it in case something else did.
xattr -dr com.apple.quarantine "$app" 2>/dev/null || true

echo "Installed Droidferry $version in $dest."
open "$app"
