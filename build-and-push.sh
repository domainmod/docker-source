#!/bin/bash
set -euo pipefail

## DomainMOD Docker Image Build
# Usage: ./build-and-push.sh [--refresh] vX.Y.Z
#
# The builder's cache is kept between runs, so a release normally rebuilds only the DomainMOD copy and later steps.
# Everything is rebuilt when Docker republishes the PHP base image (--pull), on the first build of each calendar month
# (UTC), or with --refresh, which bumps base-refresh-count so every later build keeps the fresh layers.
# (buildx setup notes: https://medium.com/@artur.klauser/building-multi-architecture-docker-images-with-buildx-27d80f7e2408)

USAGE="Usage: ./build-and-push.sh [--refresh] vX.Y.Z (the release tag, such as v4.23.01)"
REFRESH=0
if [ "${1:-}" = "--refresh" ]; then
    REFRESH=1
    shift
fi
if [ "$#" -ne 1 ]; then
    echo "$USAGE" >&2
    exit 1
fi
TAG="$1"
if [[ ! "$TAG" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    echo "$USAGE" >&2
    exit 1
fi
VERSION_MAJOR="${BASH_REMATCH[1]}"
VERSION_MINOR="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
VERSION_FULL="${TAG#v}"
PLATFORMS="linux/amd64,linux/arm64,linux/arm/v7"

# Work in the script's own folder (the Dockerfile's build context). One build at a time: the lock is held until
# the script exits, so a second run can't replace source/ under the first. Always remove the clone and its export on
# exit.
cd "$(dirname "$0")"
exec 9>/tmp/domainmod-build-and-push.lock  # outside ~/build, so the nightly git backup never picks it up
flock -n 9 || { echo "Another build is running; stopped." >&2; exit 1; }
trap 'rm -Rf source source-export base-refresh-count.tmp' EXIT

# The refresh counter is never recreated: falling back to 0 could reuse layers cached before a --refresh. If it's lost,
# write a value higher than any used before (the current Unix time always is): date +%s > base-refresh-count
COUNT="$(cat base-refresh-count 2>/dev/null || true)"
if [[ ! "$COUNT" =~ ^[0-9]+$ ]]; then
    echo "base-refresh-count is missing or doesn't hold a whole number; stopped. To recover: date +%s > base-refresh-count" >&2
    exit 1
fi
COUNT=$((10#$COUNT + REFRESH))
BASE_REFRESH="$(date -u +%Y-%m).$COUNT"

# Get the DomainMOD source at the tag
rm -Rf source
git clone --quiet https://github.com/domainmod/domainmod.git source
if [ "$(git -C source cat-file -t "refs/tags/$TAG" 2>/dev/null)" != "tag" ]; then
    echo "$TAG isn't an annotated tag on GitHub" >&2
    exit 1
fi
VERSION_COMMIT_ID="$(git -C source rev-parse "$TAG^{commit}")"
git -C source checkout --quiet "$VERSION_COMMIT_ID"
if [ "$(tr -d '[:space:]' < source/version.txt)" != "$VERSION_FULL" ]; then
    echo "version.txt at $TAG doesn't say $VERSION_FULL" >&2
    exit 1
fi

# Only move :latest (and the minor and major tags) when this is the newest release
NEWEST="$(git -C source tag -l 'v*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1)"  # release tags only
TAGS=(-t "domainmod/domainmod:$VERSION_FULL")
if [ "$TAG" = "$NEWEST" ]; then
    TAGS+=(-t domainmod/domainmod:latest -t "domainmod/domainmod:$VERSION_MINOR" -t "domainmod/domainmod:$VERSION_MAJOR")
else
    echo "Note: $TAG isn't the newest tag ($NEWEST), so only :$VERSION_FULL is pushed"
fi

# Build from an export of the tag, not the clone's working tree, so the image holds exactly the release zip's files:
# git archive honours DomainMOD's export-ignore rules (such as /tests), which a clone doesn't
rm -Rf source-export
mkdir source-export
git -C source archive "$VERSION_COMMIT_ID" | tar -x -C source-export
if [ -e source-export/tests ] || [ ! -f source-export/version.txt ]; then
    echo "The export of $TAG still has tests/ or has no version.txt. Stopped." >&2
    exit 1
fi
rm -Rf source
mv source-export source

echo "Commit:    $VERSION_COMMIT_ID"
echo "Tags:      ${TAGS[*]}"
echo "Platforms: $PLATFORMS"
if [ "$REFRESH" = 1 ]; then
    echo "Refresh:   $BASE_REFRESH (--refresh: full rebuild)"
else
    echo "Refresh:   $BASE_REFRESH"
fi
read -r -p "Build and push? [y/N] " ANSWER
[ "$ANSWER" = "y" ] || { echo "Stopped; nothing built."; exit 1; }

if [ "$REFRESH" = 1 ]; then
    echo "$COUNT" > base-refresh-count.tmp && mv base-refresh-count.tmp base-refresh-count
fi

docker login -u domainmod
# Reuse the builder (it holds the cache); create it only when it's missing
docker buildx inspect domainmod >/dev/null 2>&1 || docker buildx create --name domainmod
docker buildx use domainmod
docker buildx inspect --bootstrap

docker buildx build \
    "${TAGS[@]}" \
    --platform "$PLATFORMS" \
    --build-arg BASE_REFRESH="$BASE_REFRESH" \
    --build-arg BUILD_DATE="$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    --build-arg COMMIT_ID="$VERSION_COMMIT_ID" \
    --build-arg SOFTWARE_VERSION="$VERSION_FULL" \
    --pull \
    --push .

echo ""
echo "Built and pushed to Docker Hub"
