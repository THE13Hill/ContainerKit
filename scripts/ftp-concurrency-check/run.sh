#!/bin/bash
#
#  run.sh
#  ContainerKit
#
#  Purpose: build the FTP service as a macOS command line tool and run the protocol
#  self-test against it. The service depends on Foundation alone, so the socket paths
#  can be exercised without a booted simulator, which XCTest cannot do here.
#
#  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
#  SPDX-License-Identifier: MIT
#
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
