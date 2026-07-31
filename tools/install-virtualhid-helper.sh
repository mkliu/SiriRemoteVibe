#!/bin/bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HELPER="${SIRIREMOTE_VHID_HELPER_BINARY:-}"
if [[ -z "$HELPER" ]]; then
    HELPER="$("$ROOT/tools/build-virtualhid-helper.sh")"
fi
[[ -x "$HELPER" ]] || { echo "VirtualHID helper binary not found: $HELPER" >&2; exit 1; }
UID_VALUE="$(id -u)"
if [[ "$UID_VALUE" -eq 0 ]]; then
    UID_VALUE="$(/usr/bin/stat -f %u /dev/console)"
fi
WORK="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/siriremote-vhid-install.XXXXXX")"
trap '/bin/rm -rf "$WORK"' EXIT

/bin/cp "$HELPER" "$WORK/virtualhid_helper"
/bin/cat >"$WORK/com.mkliu.siriremotevibe.virtualhid.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.mkliu.siriremotevibe.virtualhid</string>
  <key>ProgramArguments</key>
  <array>
    <string>/Library/Application Support/SiriRemoteVibe/virtualhid_helper</string>
    <string>--allow-uid</string>
    <string>$UID_VALUE</string>
  </array>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>10</integer>
  <key>StandardOutPath</key>
  <string>/var/log/siriremote-virtualhid.log</string>
  <key>StandardErrorPath</key>
  <string>/var/log/siriremote-virtualhid.log</string>
</dict>
</plist>
PLIST

/usr/bin/plutil -lint "$WORK/com.mkliu.siriremotevibe.virtualhid.plist" >/dev/null

echo "Installing the optional Universal Control helper (one administrator approval)."
/usr/bin/sudo /bin/bash -c '
set -e
support="/Library/Application Support/SiriRemoteVibe"
plist="/Library/LaunchDaemons/com.mkliu.siriremotevibe.virtualhid.plist"
mkdir -p "$support"
cp "$1/virtualhid_helper" "$support/virtualhid_helper"
cp "$1/com.mkliu.siriremotevibe.virtualhid.plist" "$plist"
chown root:wheel "$support/virtualhid_helper" "$plist"
chmod 755 "$support/virtualhid_helper"
chmod 644 "$plist"
launchctl bootout system "$plist" 2>/dev/null || true
launchctl bootstrap system "$plist"
' _ "$WORK"

echo "VirtualHID helper installed."
