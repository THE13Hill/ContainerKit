#!/bin/bash
# Build and run the host-side checks for the built-in FTP service.
# The service only depends on Foundation, so it compiles as a macOS command line
# tool even though the shipping target is iOS; this is the only way to exercise
# the socket paths without a booted simulator.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
src="$root/Sources/ContainerKit"
out="${TMPDIR:-/tmp}/ck-ftp-concurrency-check"
mkdir -p "$out"

clang -x objective-c -fobjc-arc -fblocks \
    "$here/main.m" "$src/CKFTPService.m" -I"$src/include" -I"$src" \
    -framework Foundation -o "$out/ftp-concurrency-check"

exec "$out/ftp-concurrency-check"
