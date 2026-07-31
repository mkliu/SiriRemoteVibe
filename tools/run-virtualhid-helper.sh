#!/bin/bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HELPER="$("$ROOT/tools/build-virtualhid-helper.sh")"

sudo "$HELPER" --allow-uid "$(id -u)"
