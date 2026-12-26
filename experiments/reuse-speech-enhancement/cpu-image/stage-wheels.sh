#!/usr/bin/env bash
# Stage the aarch64 cp312 wheels for the deterministic offline CPU image
# build (W1: 49 wheels, 555 MB, zero nvidia packages). Run on ANY box with
# docker — emulation evaluates the aarch64 pip markers correctly (a bare
# x86 host evaluating them resolves x86 nvidia deps: W1 measured ~3.3 GB
# of them under the plain PyPI torch 2.16.0).
#
# The wheels/ dir is NOT committed (555 MB); this script regenerates it.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p wheels
docker run --rm --platform linux/arm64 -v "$PWD/wheels:/w" python:3.12-slim \
    sh -c 'pip download -d /w "torch==2.16.0+cpu" \
             --index-url https://download.pytorch.org/whl/cpu &&
           pip download -d /w librosa einops pyyaml huggingface_hub \
             safetensors numpy scipy soundfile triton'
echo "staged: $(ls wheels/*.whl | wc -l) wheels, $(du -sh wheels | cut -f1)"