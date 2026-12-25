#!/bin/bash
# Build and run the host-side checks for the built-in FTP service.
# The service only depends on Foundation, so it compiles as a macOS command line
# tool even though the shipping target is iOS; this is the only way to exercise
# the socket paths without a booted simulator.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
src="$root/AppGroupBrowserKit/AppGroupBrowserKit"
out="${TMPDIR:-/tmp}/agb-ftp-concurrency-check"
mkdir -p "$out"

clang -x objective-c -fblocks -Wno-arc-bridge-casts-disallowed-in-nonarc \
    "$here/main.m" "$src/AGBFTPService.m" -I"$src" \
    -framework Foundation -o "$out/ftp-concurrency-check"

exec "$out/ftp-concurrency-check"
