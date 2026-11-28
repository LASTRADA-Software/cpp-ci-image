#!/usr/bin/env bash
# Prepare pace's checkout before its warm-up container runs (host side).
#
# Usage: prepare.sh   with WORKSPACE set to the checkout directory.
#
# pace's configure downloads the CPM bootstrap from a GitHub release asset, and
# that endpoint returns 5xx often enough to fail whole groups. Fetch it here
# instead, into the CPM source cache inside the checkout, where pace's CI keeps
# it too (CPM_SOURCE_CACHE); CMake skips its own download when the file is
# already present with the expected hash. If the release asset stays
# unavailable, rebuild it from the git tag the way CPM's release workflow does
# (substitute the version). pace's pinned hash is checked either way.
set -euo pipefail

: "${WORKSPACE:?WORKSPACE is required}"
cpm="$WORKSPACE/cmake/CPM.cmake"
version="$(sed -n 's/^set(CPM_DOWNLOAD_VERSION \([^)]*\))/\1/p' "$cpm")"
hash="$(sed -n 's/^set(CPM_HASH_SUM "\([0-9a-f]*\)")/\1/p' "$cpm")"
test -n "$version" && test -n "$hash"
dest="$WORKSPACE/.cache/CPM/cpm/CPM_${version}.cmake"
mkdir -p "$(dirname "$dest")"
verify() { echo "${hash}  ${dest}" | sha256sum -c --status -; }
if curl -fsSL --retry 4 --retry-all-errors --retry-delay 10 --retry-max-time 180 \
     -o "$dest" \
     "https://github.com/cpm-cmake/CPM.cmake/releases/download/v${version}/CPM.cmake" \
   && verify; then
    echo "CPM ${version} bootstrap fetched from the release asset"
else
    echo "::warning::CPM release asset unavailable; rebuilding it from tag v${version}"
    src="$(mktemp -d)"
    trap 'rm -rf "$src"' EXIT
    for attempt in 1 2 3; do
        git -c advice.detachedHead=false clone --quiet --depth 1 --branch "v${version}" \
            https://github.com/cpm-cmake/CPM.cmake.git "$src/cpm" && break
        rm -rf "$src/cpm"; sleep $((attempt * 15))
    done
    sed "s/1\.0\.0-development-version/${version}/g" "$src/cpm/cmake/CPM.cmake" > "$dest"
    verify || { echo "::error::rebuilt CPM bootstrap does not match pace's hash"; exit 1; }
fi
