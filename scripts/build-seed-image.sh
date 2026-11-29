#!/usr/bin/env bash
# Build the seed image for one group's store: a single-layer image holding
# /cache.cow, labelled with the toolchain it was warmed under.
#
# Usage:
#   build-seed-image.sh --tag NAME:TAG --store FILE --base-image IMAGE \
#       [--previous FILE --previous-image NAME:TAG] [--project-ref SHA]
#
# When --previous is byte-identical to --store, the image is the previous seed
# image plus new labels, so its layer digest stays the same and nothing is
# uploaded again for it. LABEL adds no filesystem layer.
#
# Labels:
#   org.lastrada.seed.toolchain     toolchain-fingerprint.sh's hash for --base-image
#   org.lastrada.seed.base-image    the digest (else the id) of --base-image
#   org.lastrada.seed.project-ref   --project-ref, when given
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
tag="" store="" base="" previous="" previous_image="" ref=""
while [ $# -gt 0 ]; do
    case "$1" in
        --tag) tag="$2" ;;
        --store) store="$2" ;;
        --base-image) base="$2" ;;
        --previous) previous="$2" ;;
        --previous-image) previous_image="$2" ;;
        --project-ref) ref="$2" ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift 2
done
for v in tag store base; do
    [ -n "${!v}" ] || { echo "--${v//_/-} is required" >&2; exit 2; }
done

listing="$("$HERE/toolchain-fingerprint.sh" "$base")"
printf '%s\n' "$listing" >&2
fingerprint="$(sed -n 's/^toolchain-sha256: //p' <<<"$listing")"
test -n "$fingerprint"
base_id="$(docker image inspect --format '{{if .RepoDigests}}{{index .RepoDigests 0}}{{else}}{{.Id}}{{end}}' "$base")"

ctx="$(mktemp -d)"
trap 'rm -rf "$ctx"' EXIT
# The source label links a seed package to this repository the first time it is pushed, so the publish job's own
# token can read it. A seed pushed from a developer machine is otherwise linked to nothing, and that job is refused.
labels="LABEL org.opencontainers.image.source=\"https://github.com/LASTRADA-Software/cpp-ci-image\""
labels+=" org.lastrada.seed.toolchain=\"$fingerprint\" org.lastrada.seed.base-image=\"$base_id\""
if [ -n "$ref" ]; then
    labels+=" org.lastrada.seed.project-ref=\"$ref\""
fi
if [ -n "$previous" ] && [ -n "$previous_image" ] && cmp -s "$previous" "$store"; then
    echo "store unchanged; relabelling the previous seed"
    printf 'FROM %s\n%s\n' "$previous_image" "$labels" > "$ctx/Dockerfile"
else
    cp "$store" "$ctx/cache.cow"
    printf 'FROM scratch\nCOPY cache.cow /cache.cow\n%s\n' "$labels" > "$ctx/Dockerfile"
fi
docker build -t "$tag" "$ctx"
