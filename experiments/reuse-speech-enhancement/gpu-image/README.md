# RE-USE GPU arm — DGX Spark (GB10 / sm_121) image `reuse-spike-gpu`

Packages the RE-USE speech-enhancement model as a GPU arm on the spark box
(NVIDIA GB10, compute_cap 12.1, driver 580.178.04 = CUDA 13.0). The image
runs the RE-USE repo's **unmodified** inference path (`inference.py`) with
stock `mamba-ssm` + `causal-conv1d` compiled from source for sm_121.

Status 2026-12-24: **image built and GPU inference measured.** The W2
build phase ran under the memory gate (86.8% of unified memory used by the
production `tensorfold-native` service; strict stop, build only). GPU
inference then ran under a documented orchestrator override — the model is
<1 GB against ~12-16 GB free unified memory — and produced
byte-identical outputs on rerun (deterministic). Verbatim run logs:
`docs/evidence/2026-12-24-spike-reuse-speech-enhancement-spark.txt` §3.

## Files

- `Dockerfile` — image definition (pinned below).
- `build.sh` — build on spark: `bash build.sh [tag]` (default tag `1`).
  Expects `Dockerfile` + `REUSE/` in the same directory (build context).
- `run.sh` — GPU run on spark: `bash run.sh [clip.wav] [tag]`. Bakes in the
  memory gate (abort >80% used), short-clip-only usage, `--rm` container,
  output volume `~/reuse-spike/gpu/out-<tag>/`, persistent HF cache volume.

## Build (what was done, 2026-12-23)

On spark, context staged at `~/reuse-spike/gpu/` (`REUSE/` copied from
`~/reuse-spike/inputs/REUSE`, `.cache` removed):

```bash
docker build --progress=plain -t reuse-spike-gpu:1 .
```

- Base `nvidia/cuda:13.0.2-devel-ubuntu24.04` (the brief's
  `13.0-devel-ubuntu24.04` tag does not exist; 13.0.2 is the latest 13.0.x
  patch; devel carries nvcc V13.0.88 + full CUDA libs).
- torch **2.11.0+cu130** / torchaudio **2.11.0+cu130** aarch64 wheels from
  `https://download.pytorch.org/whl/cu130` (wheel existence verified before
  build; 2.11.0 is the version chatterbox proved on this box, here as the
  cu130 build matching the host driver directly — no forward-compat needed).
- `causal-conv1d` **1.7.0** and `mamba-ssm` **2.3.2.post1** built from
  source (`--no-build-isolation`, `TORCH_CUDA_ARCH_LIST="12.1"`,
  `MAX_JOBS=4` to cap nvcc RAM on the shared box). **nvcc 13.0 accepts
  "12.1"**: `cuobjdump --list-elf` shows `sm_121` cubins in both
  `selective_scan_cuda...so` (fwd/bwd, fp32/fp16/bf16, real/complex) and
  `causal_conv1d_cuda...so` (fwd/bwd/update) — no 12.0+PTX-JIT fallback
  was needed (the wheels also carry sm_75..sm_120 from the packages' own
  default arch list; harmless).
- `torchcodec==1.0.0` added after a smoke test showed torchaudio 2.11
  routes all I/O through torchcodec (absent in build 1 → `inference.py`'s
  `torchaudio.load/save` would have failed). The devel image ships
  `libnppicc.so.13`, so torchcodec works here (the chatterbox failure was
  on a RUNTIME image). FLAC roundtrip verified in-container.

Intermediate image (build 1, missing torchcodec):
`sha256:2096e6db19ebf08626416bc70d965248dd1c7b17eaa84d96dc10c0a01d2f42b8`
— removed after the fix landed.

## Final image

```text
tag:    reuse-spike-gpu:1
id:     sha256:8aa2fb78e1be06fbf5b1267da19d5965baffbf291e0c88e656106ce0708b383b
arch:   linux/arm64
size:   13684069164 bytes (~13.7 GB)
```

## Pins (verified 2026-12-23)

| component | version |
|---|---|
| base | nvidia/cuda:13.0.2-devel-ubuntu24.04 (nvcc V13.0.88) |
| python | 3.12 (Ubuntu 24.04, venv /opt/venv) |
| torch / torchaudio | 2.11.0+cu130 (cu130 index, aarch64 wheel) |
| triton | 3.6.0 (torch dep) |
| mamba-ssm | 2.3.2.post1 (source build, sm_121) |
| causal-conv1d | 1.7.0 (source build, sm_121) |
| torchcodec | 1.0.0 |
| numpy / scipy / librosa | 2.5.5 / 1.18.1 / 1.0.1 |
| einops / pyyaml / huggingface_hub / safetensors | 0.8.2 / 6.0.5 / 2.8.0 / 0.8.0 |
| soundfile / resampy | 0.14.0 / 0.4.3 |

Upstream RE-USE ships **no** version pins (B1 F10); the table is what this
build verified, not what NVIDIA tested. mamba-ssm also pulls transformers
5.27.1, quack/kernels/tilelang (cosmetic cutlass deprecation warnings at
import; inference never touches them).

## Run (GPU inference — measured 2026-12-24)

```bash
bash run.sh noisy_10db.wav 1     # then noisy_0db.wav if clean
```

Measured (warm HF cache, whole-file path): 10.797 s clip in 9.7 s wall;
5.1 s clip in 7.5 s wall. The 59.4 s video clip through the chunked path:
41.1 s wall (~215× vs the CPU's 8826 s). GPU-vs-CPU equivalence:
correlation ≥ 0.999996, RMS delta 0.00 dB, STOI 1.000 on all four clips.

What it does, in order:

1. Memory gate: GB10 is unified memory, `nvidia-smi` reports
   memory.used/total as "Not Supported", so the gate reads system RAM via
   `free`; **aborts if >80% used** (brief W2 hard rule; it fired at 86.8%
   on 2026-12-23 — production `tensorfold-native` holds ~97 GB).
2. `nvidia-smi` before/after recording.
3. `docker run --rm --gpus all` with the synth clip mounted read-only into
   `/opt/REUSE/noisy_audio/`, outputs to host `~/reuse-spike/gpu/out-<tag>/`,
   HF cache persisted at `~/reuse-spike/gpu/hf-cache`.
4. Inside: the repo's own command, unmodified:
   `python ./inference.py --input_folder ./noisy_audio --output_folder ./enhanced_audio --config ./recipes/USEMamba_30x1_lr_00002_norm_05_vq_065_nfft_320_hop_40_NRIR_012_pha_0005_com_04_early_001.yaml`
   wrapped in `time` (repo scripts don't print elapsed).

Notes for the operator:

- `inference.py` resolves the model via
  `SEMamba.from_pretrained("nvidia/NVIDIA-NemotronLabs-RE-USE")` and
  `hf_hub_download(config.json)` **at import time** — the first run needs
  HF network access (~38 MB weights); the `HF_HOME` volume makes repeats
  cache-hit.
- If whole-file inference misbehaves on 44.1k/24k input, the brief's
  fallback is `inference_chunk.py --chunk_size_in_seconds 5
  --hop_length_portion 0.5` (chunked path, no SSM state across chunks —
  boundary differences audible; B1 §4).
- Output is `<name>.flac` at the input sample rate via `torchaudio.save`
  (torchcodec path — verified working in this image, CPU-side).

## Fallback image (NOT used)

Brief step 2c (`ghcr.io/roychao19477/gh200_semamba_py312_pt27_cuda128:latest`,
Ubuntu 24.04 arm64 / CUDA 12.8 / torch 2.7 / mamba-ssm 2.2.4 from the Jetson
SBSA community index) was **not needed** — steps 2a+2b succeeded. Its
provenance caveats (third-party index, non-commercial research license)
therefore apply to nothing here.

## Reproducing elsewhere

`build.sh` + `Dockerfile` + a pristine `REUSE/` checkout are sufficient on
any aarch64 box with an nvidia container runtime. For non-GB10 GPUs adjust
`TORCH_CUDA_ARCH_LIST` (and the torch cu-variant) accordingly.
