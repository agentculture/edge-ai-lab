# reuse-spike-cpu — RE-USE speech enhancement, CPU-only aarch64 image

Packages the proven RE-USE CPU inference path (validated on x86 in the B1
report, 2026-12-23) as a reusable `linux/arm64` Docker image: SEMamba speech
enhancement on CPU via a pure-PyTorch mamba-ssm dispatch patch.

## What the image contains

- Base: `python:3.12-slim` (arm64), pulled on spark as
  `sha256:cdb18f199a08339bec8793e16f9c38251d7b91fd1dcf76461279f78aaf069cad`.
- `torch==2.16.0+cpu` from `https://download.pytorch.org/whl/cpu` — the exact
  torch version B1 validated. NOTE: the plain PyPI aarch64 torch 2.16.0 wheel
  is NOT a CPU build; it drags ~3 GB of CUDA-13 aarch64 dependencies
  (measured during wheel staging, 2026-12-23).
- `mamba-ssm 2.3.2.post1`, vendored from the PyPI sdist and patched at two
  sites (see below). Installed as a plain package copy — the sdist is never
  pip-installed (its setup.py cannot build against a CPU-only torch).
- `triton 3.9.0` (cp312 aarch64 wheel): only to satisfy mamba_ssm's
  `ops.triton` imports at module load; no kernels are compiled or run.
- RE-USE model repo at `/opt/REUSE`, incl. `model.safetensors`
  (38,592,940 bytes, sha256
  `06badaf4029b297f97f7fe48d62990b48d5482608210df577354e0d4e0ed70e1`),
  HF revision `31f82f2efad1095034492f236e8dac9239ba713b`
  (hf-downloaded 2026-12-23; revision read from
  `.cache/huggingface/download/*.metadata`).
- `driver_cpu.py` (B1's driver: repo inference logic with CPU device,
  soundfile I/O, `os.path.join` output paths) at `/opt/driver_cpu.py`.
- Entrypoint `run.sh`.

## Known deviations from the stock repo path

1. **CPU mamba dispatch** — the vendored mamba_ssm carries B1's two-site
   patch: (a) `ops/selective_scan_interface.py`: `import selective_scan_cuda`
   wrapped in try/except, and `SelectiveScanFn.forward` falls back to the
   package's own pure-PyTorch `selective_scan_ref` when the extension is
   absent; (b) `__init__.py`: the `MambaLMHeadModel` import (needs
   `transformers`) made optional. `causal-conv1d` is not installed —
   mamba_simple's built-in pure-torch conv fallback covers it.
2. **soundfile instead of torchaudio I/O** in the driver (torchaudio 2.11
   routes through torchcodec, which needs CUDA libs). torchaudio is not
   installed in the image.
3. **Model path**: `driver_cpu.py`'s hardcoded HF hub id is sed-replaced at
   build time with the baked-in local dir `/opt/REUSE`, so the container runs
   with no network (`HF_HUB_OFFLINE=1` is also set).
4. **`PYTHONPATH=/opt/REUSE`** so the driver's `models/`+`utils/` imports
   resolve (B1 ran the driver the same way from the repo dir).

## Build (on an aarch64 box; developed/tested on spark, user `spark`)

```sh
# context layout in ~/reuse-spike/cpu/:
#   Dockerfile build.sh run.sh wheels/ REUSE/ driver_cpu.py mamba_ssm/
# wheels/ = aarch64 cp312 wheels staged with:
#   docker run --rm --platform linux/arm64 -v $PWD/wheels:/w python:3.12-slim \
#     sh -c 'pip download -d /w "torch==2.16.0+cpu" \
#              --index-url https://download.pytorch.org/whl/cpu &&
#            pip download -d /w librosa einops pyyaml huggingface_hub \
#              safetensors numpy scipy soundfile triton'
# mamba_ssm/ = the patched tree (scp from the machine that owns it; it is the
# .venv-reuse site-packages copy minus __pycache__). REUSE/ + driver_cpu.py are
# copied in automatically from ../inputs on spark.
sh build.sh   # = docker build --platform linux/arm64 -t reuse-spike-cpu:v1 .
```

The Dockerfile builds with `--no-index --find-links /tmp/wheels` for a
deterministic offline build (spark's direct PyPI downloads timed out). On
another box with reliable PyPI access you may drop those flags.

## Run (any aarch64 box)

```sh
docker run --rm \
  -e OMP_NUM_THREADS=<cores-you-may-use> \
  -v /path/to/input_wavs:/data/in \
  -v /path/to/output_dir:/data/out \
  reuse-spike-cpu:v1
# optional args: run.sh [INPUT_DIR] [OUTPUT_DIR]
```

Every audio file under `/data/in` is enhanced and written as `<name>.flac`
to `/data/out`. The whole-file (non-chunked) path runs by default; expected
scale on a shared 20-core box: ~10 min for a 10.8 s clip at 10 threads.

## Equivalence check

`compare_equiv.py <container.flac> <reference.flac>` prints sample rate,
duration, RMS delta (dB) and waveform correlation vs an x86 reference run of
the same input. Exact equality is not expected (different BLAS kernels).
