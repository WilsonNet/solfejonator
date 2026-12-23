#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:-debug}
flags="-debug -o:minimal"
[ "$mode" = release ] && flags="-o:speed"
VINLAND_DIR="${VINLAND_DIR:-../vinland-ui}"
mkdir -p build

odin build src -collection:vinland="$VINLAND_DIR" -out:build/solfejonator $flags
echo "built: build/solfejonator ($mode)"
