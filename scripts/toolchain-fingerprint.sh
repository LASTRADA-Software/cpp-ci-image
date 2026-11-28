#!/usr/bin/env bash
# Print the toolchain fingerprint of an image: what pace-cc folds into every
# cache key for each compiler a project builds with. A seed warmed under one
# fingerprint does not hit under another, so the fingerprint is recorded on
# every seed image and compared when the seeds are assembled into an image.
#
# Usage:
#   toolchain-fingerprint.sh            inside the image
#   toolchain-fingerprint.sh IMAGE      on the host: runs the same inside IMAGE
#
# One line per compiler, then a final line `toolchain-sha256: <hash>` over them.
set -euo pipefail

if [ $# -ge 1 ]; then
    exec docker run --rm -v "$(cd "$(dirname "$0")" && pwd):/scripts:ro" "$1" bash /scripts/toolchain-fingerprint.sh
fi

lines=""
for compiler in clang++-22 clang-22 g++-14 gcc-14 g++-15 gcc-15; do
    if ! command -v "$compiler" >/dev/null 2>&1; then
        lines+="$compiler: absent"$'\n'
        continue
    fi
    lines+="$compiler: $(pace-cc --print-toolchain-fingerprint "$compiler")"$'\n'
done
printf '%s' "$lines"
printf 'toolchain-sha256: %s\n' "$(printf '%s' "$lines" | sha256sum | cut -d' ' -f1)"
