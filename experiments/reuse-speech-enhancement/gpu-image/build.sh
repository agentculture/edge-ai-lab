#!/usr/bin/env bash
# Build the RE-USE GPU image on spark (aarch64).
# Usage (on spark): place Dockerfile + this script + REUSE/ in one dir,
# then: bash build.sh [tag]     (default tag: 1)
# Produces image reuse-spike-gpu:<tag>.
set -euo pipefail
cd "$(dirname "$0")"
TAG="${1:-1}"
[ -f Dockerfile ] || { echo "Dockerfile missing"; exit 1; }
[ -d REUSE ] || { echo "REUSE/ missing from build context"; exit 1; }
df -h / | tail -1
docker build --progress=plain -t "reuse-spike-gpu:${TAG}" . \
    2>&1 | tee "build-$(date +%Y%m%d-%H%M%S).log"
docker image inspect "reuse-spike-gpu:${TAG}" --format 'IMAGE_ID {{.Id}}'
df -h / | tail -1