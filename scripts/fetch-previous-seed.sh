#!/usr/bin/env bash
# Extract the store from a published seed image.
#
# Usage: fetch-previous-seed.sh [--strict] SEED_IMAGE DEST
#
# Exit status 0 with DEST written: found. Exit status 1 with nothing written: no
# such image, so the warm-up starts empty. By default any pull failure counts as
# "no such image". With --strict only a registry answer that says the image does
# not exist does; an authentication or network failure fails the script (exit
# 2), so a warm-up that would silently start from nothing stops instead.
set -euo pipefail

strict=""
if [ "${1:-}" = "--strict" ]; then strict=1; shift; fi
image="$1" dest="$2"

if ! err="$(docker pull "$image" 2>&1 >/dev/null)"; then
    if [ -n "$strict" ] && ! grep -qiE 'manifest unknown|not found|name unknown' <<<"$err"; then
        echo "cannot pull $image: $err" >&2
        exit 2
    fi
    exit 1
fi
cid="$(docker create "$image" /cache-copy)"
docker cp "$cid:/cache.cow" "$dest"
docker rm "$cid" >/dev/null
echo "found previous seed $image: $(stat -c %s "$dest") bytes"
