#!/bin/sh
#
#  check-license-headers.sh
#  ContainerKit
#
#  Purpose: fail the build when a source file is missing its SPDX licence line or its
#  one-line purpose note, so a newly added file cannot quietly break the convention
#  the rest of the tree follows.
#
#  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
#  SPDX-License-Identifier: MIT
#
#  Usage: scripts/check-license-headers.sh [-v]
#
#  Every tracked .m .mm .h .swift and .sh file must carry, within its first 20 lines:
#
#      SPDX-License-Identifier: MIT
#
#  and every .m .mm .h .swift file must also carry a "Purpose:" line in the same window.
#  Package.swift is checked separately: the SPDX line must be there and the tools
#  version comment must still be the very first line, because SwiftPM reads that one.

set -eu

cd "$(dirname "$0")/.."

verbose=0
[ "${1:-}" = "-v" ] && verbose=1

window=20
failures=0
checked=0

# git ls-files keeps untracked scratch files out of the check; fall back to find when
# the tree was exported as a tarball without a .git directory.
list_files() {
    if git rev-parse --git-dir >/dev/null 2>&1; then
        git ls-files
    else
        find . -type f ! -path "./.git/*" | sed 's|^\./||'
    fi
}

report() {
    printf '  %-58s %s\n' "$1" "$2"
    failures=$((failures + 1))
}

for file in $(list_files); do
    case "$file" in
        *.m|*.mm|*.h|*.swift|*.sh) ;;
        *) continue ;;
    esac

    [ -f "$file" ] || continue
    checked=$((checked + 1))

    head -n "$window" "$file" | grep -q 'SPDX-License-Identifier: MIT' \
        || report "$file" "missing SPDX-License-Identifier"

    case "$file" in
        *.sh) ;;
        *)
            head -n "$window" "$file" | grep -q 'Purpose:' \
                || report "$file" "missing Purpose: line"
            ;;
    esac
done

# Package.swift: SwiftPM only reads the tools version from line 1.
if [ -f Package.swift ]; then
    checked=$((checked + 1))
    head -n "$window" Package.swift | grep -q 'SPDX-License-Identifier: MIT' \
        || report "Package.swift" "missing SPDX-License-Identifier"
    first_line=$(head -n 1 Package.swift)
    case "$first_line" in
        //\ swift-tools-version:*) ;;
        *) report "Package.swift" "first line is not the swift-tools-version comment" ;;
    esac
fi

if [ "$failures" -gt 0 ]; then
    printf '\n%d problem(s) in %d file(s).\n' "$failures" "$checked"
    exit 1
fi

[ "$verbose" -eq 1 ] && printf 'checked %d file(s): all headers present.\n' "$checked"
exit 0
