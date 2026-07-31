#!/bin/bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${TMPDIR:-/tmp}/siriremote-universal-control-probe"

xcrun clang -O2 -Wall -Wextra -Werror -Wno-deprecated-declarations \
    "$ROOT/tools/universal_control_relative_probe.c" \
    -framework ApplicationServices \
    -framework IOKit \
    -o "$OUT"

echo "$OUT"
