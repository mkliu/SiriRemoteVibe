#!/bin/bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="${SIRIREMOTE_VHID_SOURCE:-$ROOT/.build/vendor/Karabiner-DriverKit-VirtualHIDDevice}"
OUT="${TMPDIR:-/tmp}/siriremote-virtualhid-helper"
COMMIT="c946e1458e8c1692a39511e62b8c0408928a0aa8"
if [[ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ]]; then
    ARCH="arm64"
else
    ARCH="x86_64"
fi

if [[ ! -f "$SOURCE/include/pqrs/karabiner/driverkit/virtual_hid_device_service.hpp" ]]; then
    /bin/mkdir -p "$(dirname "$SOURCE")"
    /usr/bin/git clone --quiet \
        https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice.git \
        "$SOURCE"
    /usr/bin/git -C "$SOURCE" checkout --quiet "$COMMIT"
fi

[[ "$(/usr/bin/git -C "$SOURCE" rev-parse HEAD)" = "$COMMIT" ]] || {
    echo "VirtualHIDDevice source is not the pinned v6.8.0 commit: $SOURCE" >&2
    exit 1
}

xcrun clang++ -std=gnu++20 -O2 -w -arch "$ARCH" \
    -I"$SOURCE/include" \
    -I"$SOURCE/vendor/vendor/include" \
    "$ROOT/tools/virtualhid_helper.cpp" \
    -pthread \
    -o "$OUT"

echo "$OUT"
