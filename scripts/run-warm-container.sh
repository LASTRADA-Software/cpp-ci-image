#!/usr/bin/env bash
# Run scripts/warm-project.sh for one group of one project, inside the cpp-ci
# image. The publish workflow's warm jobs and scripts/warm-local.sh both go
# through here, so a warm-up on a developer machine and one on a runner use the
# same mounts, environment and preset list.
#
# The checkout is mounted at the project's ci_workspace (warm-targets.json), the
# path the project's own CI builds at: cache keys see that layout, and a few
# compiles embed it. On a runner the checkout already sits there.
#
# Usage:
#   run-warm-container.sh --image IMAGE --project NAME --group GROUP \
#       --src DIR --work DIR [--seed FILE] [--jobs N] [--user UID:GID] \
#       [--manifest FILE]
#
#   --src    host checkout of the project (mounted at its ci_workspace)
#   --work   host scratch directory: presets.tsv and the previous seed are put
#            here, and the finished store comes out as <work>/out/cache.cow
#   --seed   previous store to start from (copied into --work)
#   --user   run the container as this user instead of root, so files it leaves
#            in --src and --work belong to the caller
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
manifest="$HERE/../warm-targets.json"
image="" project="" group="" src="" work="" seed="" jobs="" user=""
while [ $# -gt 0 ]; do
    case "$1" in
        --image) image="$2" ;;
        --project) project="$2" ;;
        --group) group="$2" ;;
        --src) src="$2" ;;
        --work) work="$2" ;;
        --seed) seed="$2" ;;
        --jobs) jobs="$2" ;;
        --user) user="$2" ;;
        --manifest) manifest="$2" ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift 2
done
for v in image project group src work; do
    [ -n "${!v}" ] || { echo "--${v//_/-} is required" >&2; exit 2; }
done
case "$src$work" in /*/*) ;; *) echo "--src and --work must be absolute" >&2; exit 2 ;; esac

project_field() {
    jq -r --arg p "$project" ".projects[] | select(.name==\$p) | $1" "$manifest"
}
ci_workspace="$(project_field '.ci_workspace')"
cpm_cache="$(project_field '.cpm_source_cache // ""')"
forbid="$(project_field '.forbid_configure_pattern // ""')"
[ -n "$ci_workspace" ] || { echo "project $project has no ci_workspace in $manifest" >&2; exit 1; }

mkdir -p "$work/out"
rm -f "$work/out/cache.cow"
jq -r --arg p "$project" --arg g "$group" '.projects[] | select(.name==$p) | .groups[] | select(.name==$g)
    | .presets[] | [.name, (.configure_args | join(" "))] | @tsv' "$manifest" > "$work/presets.tsv"
test -s "$work/presets.tsv" || { echo "no presets for $project/$group in $manifest" >&2; exit 1; }
cat "$work/presets.tsv"

env_args=()
if [ -n "$cpm_cache" ]; then
    env_args+=(-e "CPM_SOURCE_CACHE=$ci_workspace/$cpm_cache")
fi
if [ -n "$forbid" ]; then
    env_args+=(-e "WARM_FORBID_CONFIGURE_PATTERN=$forbid")
fi
if [ -n "$jobs" ]; then
    env_args+=(-e "WARM_JOBS=$jobs")
fi
if [ -n "$user" ]; then
    # No passwd entry or writable home for the mapped user in the image.
    env_args+=(--user "$user" -e HOME=/warm/home)
    mkdir -p "$work/home"
fi
if [ -n "$seed" ]; then
    cp "$seed" "$work/seed-in.cow"
    env_args+=(-e SEED_STORE=/warm/seed-in.cow)
fi

docker run --rm \
    -v "$src:$ci_workspace" \
    -v "$work:/warm" \
    -v "$HERE:/scripts:ro" \
    -e WORKSPACE="$ci_workspace" \
    -e GIT_CONFIG_COUNT=1 \
    -e GIT_CONFIG_KEY_0=safe.directory \
    -e GIT_CONFIG_VALUE_0="$ci_workspace" \
    -e STORE=/warm/out/cache.cow \
    -e PRESETS_FILE=/warm/presets.tsv \
    -e WARM_MAX_DISK="${WARM_MAX_DISK:-4g}" \
    "${env_args[@]}" \
    -w "$ci_workspace" \
    "$image" \
    bash /scripts/warm-project.sh
ls -l "$work/out/cache.cow"
