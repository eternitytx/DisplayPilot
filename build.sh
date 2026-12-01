#!/bin/sh
set -eu
cd "$(dirname "$0")"
cache="${DISPLAYPILOT_BUILD_CACHE:-${XDG_CACHE_HOME:-$HOME/Library/Caches}/DisplayPilot}"
mkdir -p "$cache/tmp"
export TMPDIR="$cache/tmp"
exec xcrun swift build --arch arm64 -c release --scratch-path "$cache/scratch-arm64" --cache-path "$cache/cache" "$@"
