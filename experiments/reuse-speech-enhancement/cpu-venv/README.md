# RE-USE CPU venv recipe — bare-metal path, any Linux box

The proven CPU path for RE-USE speech enhancement, as a reusable venv
recipe: pinned requirements + the mamba-ssm CPU patch + setup/run scripts.
This is the configuration validated on ori-EliteMini-Series (x86, B1
report, 2026-12-23) and re-validated inside the aarch64 CPU image (W1,
2026-12-23). For containers see `../cpu-image/` and `../gpu-image/`.

## Usage

```sh
sh setup-venv.sh                          # once per box (~2-5 min + 38 MB model)
sh run-enhance.sh <input-dir> <output-dir>
```

Every audio file under `<input-dir>` is enhanced and written as
`<name>.flac` to `<output-dir>`. Long clips (>30 s — the model was trained
on <10 s clips) want the chunked path:

```sh
EXTRA="--chunk_size_in_seconds 5 --hop_length_portion 0.5" \
  sh run-enhance.sh <input-dir> <output-dir>
```

`OMP_NUM_THREADS` (default 4) caps the CPU budget on a shared box — the
lab convention is to leave headroom for production lanes.

## Pins (all verified 2026-12-23)

| component | pin | provenance |
|---|---|---|
| python | 3.12 | B1 venv; the aarch64 image uses the same |
| torch | 2.16.0+cpu (PyTorch CPU index — the plain PyPI wheel drags ~3 GB of CUDA deps, measured by W1) | `requirements.txt` |
| triton | 3.9.0 (import-time requirement of mamba_ssm, no kernels run on CPU) | W1 F5/F14 |
| mamba-ssm | 2.3.2.post1 sdist, vendored + two-site CPU patch (below) | `patches/` |
| RE-USE model | HF revision `31f82f2efad1095034492f236e8dac9239ba713b`; `model.safetensors` 38,592,940 bytes, sha256 `06badaf4029b297f97f7fe48d62990b48d5482608210df577354e0d4e0ed70e1` | W1 F12/F13 |

The model is NOT committed (weights live in the HF cache + `REUSE/` after
`setup-venv.sh`). License: OpenMDW-1.1 (commercial use OK).

## The mamba-ssm CPU patch (two sites, nothing else)

The sdist's `setup.py` cannot build against a CPU-only torch (B1 F21/F22),
so the recipe vendors the extracted tree into site-packages instead, with
exactly two source changes (`patches/`, applied with `patch -p1`):

1. `ops/selective_scan_interface.py` — the bare `import selective_scan_cuda`
   becomes a try/except setting `_HAS_SELECTIVE_SCAN_CUDA`, and
   `SelectiveScanFn.forward` falls back to the package's own pure-PyTorch
   `selective_scan_ref` when the compiled extension is absent.
2. `__init__.py` — the `MambaLMHeadModel` import (needs `transformers`)
   becomes optional (`MambaLMHeadModel = None`).

`causal-conv1d` is not installed: mamba_simple's built-in pure-torch conv
fallback covers it (B1 F28).

## driver_cpu.py provenance

Derived from the RE-USE repo's `inference.py` + `inference_chunk.py`
(NVIDIA, OpenMDW-1.1) with three documented deviations (the file header
lists them): CPU device instead of the repo's hard CUDA guard, soundfile
instead of torchaudio I/O (torchaudio 2.11 needs torchcodec/CUDA libs),
and `os.path.join` for output paths. All STFT/compression/chunking math is
verbatim from the repo.

## Measured scale (transcripts alongside per the UNVALIDATED rule)

- x86, whole-file: ~61 s wall per second of audio at 24 kHz
  (`docs/evidence/2026-12-23-spike-reuse-speech-enhancement-ori-elite.txt` §4).
- x86, chunked 44.1 kHz: ~148 s per second of audio (same transcript).
- aarch64 CPU image: ~91 s per second at 10 threads on a shared 20-core box
  (`docs/evidence/2026-12-24-spike-reuse-speech-enhancement-spark.txt` §1).

CPU inference is viable for offline batches; it is not realtime.
