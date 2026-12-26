# syntax=docker/dockerfile:1
# RE-USE GPU arm — DGX Spark (NVIDIA GB10, compute_cap 12.1 / sm_121,
# driver 580.178.04 = CUDA 13.0). Runs the RE-USE repo's UNMODIFIED
# inference path (inference.py) with stock mamba-ssm + causal-conv1d
# compiled from source for sm_121.
#
# Brief W2 said base "nvidia/cuda:13.0-devel-ubuntu24.04" — that exact tag
# does not exist on Docker Hub ("no such manifest"); the 13.0.x devel tags
# do. 13.0.2-devel-ubuntu24.04 chosen (latest 13.0.x patch; devel carries
# nvcc + full CUDA libs, which torchcodec/torchaudio I/O needs — the
# chatterbox runtime-image failure was missing libnppicc).
FROM nvidia/cuda:13.0.2-devel-ubuntu24.04

ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    python3.12 python3.12-venv python3.12-dev \
    build-essential git curl ca-certificates ffmpeg \
    && rm -rf /var/lib/apt/lists/*

# Ubuntu 24.04 marks system pip PEP-668 EXTERNALLY-MANAGED; use a venv.
RUN python3.12 -m venv /opt/venv
ENV PATH="/opt/venv/bin:${PATH}"

# torch 2.11.0+cu130 aarch64 wheel exists on the cu130 index (verified
# 2026-12-23 against https://download.pytorch.org/whl/cu130). 2.11.0 is
# the version chatterbox proved on this box (as +cu128; +cu130 matches
# the host driver's CUDA directly).
RUN pip install --no-cache-dir \
    torch==2.11.0+cu130 torchaudio==2.11.0+cu130 \
    --index-url https://download.pytorch.org/whl/cu130

# RE-USE python deps. Upstream ships NO version pins (B1 F10); these are
# unpinned-latest at build time. resampy is what the repo README asks for.
RUN pip install --no-cache-dir \
    numpy scipy librosa einops pyyaml huggingface_hub safetensors \
    soundfile resampy

# Build tooling for the --no-build-isolation sdists below: their setup.py
# imports torch AND packaging at build time (B1 F21/F22); ninja honors
# MAX_JOBS. packaging/setuptools/wheel are not guaranteed in a fresh venv.
RUN pip install --no-cache-dir packaging setuptools wheel ninja

# mamba-ssm + causal-conv1d compiled from source (sdist) for sm_121.
# --no-build-isolation: their setup.py imports torch at build time (B1
# F21); with cu130 torch, torch.version.cuda parses fine (B1 F22 was a
# CPU-torch-only failure). MAX_JOBS=4 caps nvcc RAM on this shared box
# (~15 GB available at brief time; 20 jobs could OOM production).
ENV TORCH_CUDA_ARCH_LIST="12.1"
ENV MAX_JOBS=4
RUN pip install --no-cache-dir --no-build-isolation causal-conv1d \
    && pip install --no-cache-dir --no-build-isolation mamba-ssm

# torchaudio 2.11 routes ALL load/save through torchcodec (inference.py
# uses torchaudio.load/save), and torchcodec needs libnppicc — present in
# this devel image (verified; the chatterbox failure was on a RUNTIME
# image). aarch64 wheel exists; FLAC roundtrip verified in-container.
# Placed after the mamba layer so the (expensive) sdist builds stay cached.
RUN pip install --no-cache-dir torchcodec==1.0.0

# RE-USE repo, unmodified (inference.py, inference_chunk.py, models/,
# utils/, recipes/ + model.safetensors). inference.py resolves the model
# via SEMamba.from_pretrained("nvidia/NVIDIA-NemotronLabs-RE-USE") and
# hf_hub_download(config.json) at import — first run needs HF network
# access; run.sh persists an HF cache volume.
COPY REUSE/ /opt/REUSE/
WORKDIR /opt/REUSE

CMD ["/bin/bash"]