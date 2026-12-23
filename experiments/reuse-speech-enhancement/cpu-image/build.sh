#!/bin/sh
# Build reuse-spike-cpu:v1 on an aarch64 box (developed/tested on spark).
# Run from the directory holding this script + Dockerfile + run.sh.
# Expects the build context to contain REUSE/, driver_cpu.py, mamba_ssm/
# (patched tree). If REUSE/ and driver_cpu.py are missing but the staged
# inputs exist at ../inputs (spark layout), they are copied in automatically;
# mamba_ssm/ must be scp'd from the machine that owns the patched tree.
set -e
cd "$(dirname "$0")"

if [ ! -d REUSE ] && [ -d ../inputs/REUSE ]; then
    cp -r ../inputs/REUSE ./REUSE
fi
if [ ! -f driver_cpu.py ] && [ -f ../inputs/driver_cpu.py ]; then
    cp ../inputs/driver_cpu.py ./driver_cpu.py
fi
[ -d mamba_ssm ] || { echo "ERROR: patched mamba_ssm/ tree missing from context (scp it here first)"; exit 1; }
[ -f REUSE/model.safetensors ] || { echo "ERROR: REUSE/model.safetensors missing"; exit 1; }

echo "== base image =="
docker pull --platform linux/arm64 python:3.12-slim
docker image inspect python:3.12-slim --format 'base {{.Id}}'

echo "== build =="
docker build --platform linux/arm64 -t reuse-spike-cpu:v1 .

echo "== result =="
docker image inspect reuse-spike-cpu:v1 --format 'image {{.Id}}'
docker history reuse-spike-cpu:v1 --no-trunc --format '{{.Size}} {{.CreatedBy}}' | head -20