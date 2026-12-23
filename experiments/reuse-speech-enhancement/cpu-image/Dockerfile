# RE-USE speech-enhancement — CPU-only image (linux/aarch64)
# Bakes the proven x86 CPU path (B1 report) into a reusable image:
#   - patched mamba-ssm 2.3.2.post1 (vendored sdist + selective_scan_ref dispatch)
#   - RE-USE model repo (weights included) + driver_cpu.py
# Build natively on an arm64 box: docker build -t reuse-spike-cpu:v1 .
# Context must contain: mamba_ssm/  REUSE/  driver_cpu.py  run.sh
# (see README.md for how the context is assembled on spark).

FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 \
    HF_HUB_OFFLINE=1

WORKDIR /opt

# torch==2.16.0+cpu from https://download.pytorch.org/whl/cpu — the exact
# torch version B1 validated on x86; the plain PyPI aarch64 torch 2.16.0 wheel
# drags ~3 GB of CUDA-13 aarch64 deps (measured), which a CPU-only image does
# not need. triton 3.9.0 (cp312 aarch64 wheel) satisfies mamba_ssm's
# ops.triton imports at module load, exactly as validated on x86 in B1.
# Wheels are staged in wheels/ (deterministic offline build; spark's direct
# PyPI downloads timed out — see build log). On another box you may drop
# --no-index/--find-links to fetch from PyPI instead.
COPY wheels/ /tmp/wheels/
RUN pip install --no-cache-dir --no-index --find-links /tmp/wheels \
      torch==2.16.0+cpu \
      librosa einops pyyaml huggingface_hub safetensors numpy scipy soundfile \
      triton \
 && rm -rf /tmp/wheels

# Vendored + patched mamba-ssm 2.3.2.post1 (two-site patch, see README.md).
# Installed as a plain package copy — the sdist is NOT pip-installed (its
# setup.py cannot build on a CPU-only torch; B1 F21/F22).
COPY mamba_ssm/ /usr/local/lib/python3.12/site-packages/mamba_ssm/

# RE-USE repo incl. model.safetensors + recipes/, and the CPU driver.
COPY REUSE/ /opt/REUSE/
COPY driver_cpu.py /opt/driver_cpu.py

# Documented deviation: point the model at the baked-in local copy instead of
# the HF hub id, so the image runs with no network and no HF cache layout.
RUN sed -i 's#"nvidia/NVIDIA-NemotronLabs-RE-USE"#"/opt/REUSE"#' /opt/driver_cpu.py

# driver_cpu.py imports the repo's models/ + utils/ packages (B1 ran it with
# PYTHONPATH pointing at the repo); bake that in.
ENV PYTHONPATH=/opt/REUSE

COPY run.sh /usr/local/bin/run.sh
RUN chmod +x /usr/local/bin/run.sh \
 && python -c "from mamba_ssm import Mamba; import torch; print('import-smoke torch', torch.__version__)"

ENTRYPOINT ["/usr/local/bin/run.sh"]