# RE-USE speech enhancement — experiment packaging

Packaging and evidence for running NVIDIA NemotronLabs RE-USE — a 9.6M
parameter multilingual universal speech-enhancement model (conv encoder /
decoder + 30-layer bidirectional Mamba) — on lab hardware.

This tree is **not** an `arm` under `setup/`: the arm vocabulary
(`device_class`, `engine`) is closed to LLM serving workloads, and RE-USE
is not one. Extending the vocabulary for non-LLM workloads is tracked in
[edge-ai-lab#6](https://github.com/agentculture/edge-ai-lab/issues/6).
Until that lands, the proven configurations live here.

## What is in here

| directory | what it is | status |
|---|---|---|
| `cpu-venv/` | bare-venv CPU recipe: pinned requirements, the mamba-ssm CPU patch, setup + run scripts | measured on ori-EliteMini-Series (x86, 2026-12-23) |
| `cpu-image/` | aarch64 CPU Docker image (python:3.12-slim + torch-cpu + patched mamba-ssm) | built + measured on spark (2026-12-23) |
| `gpu-image/` | aarch64 GPU image for DGX Spark (CUDA 13 devel + mamba-ssm compiled for sm_121) | built + measured on spark (2026-12-23/24) |

## Evidence

- `docs/experiments/reuse-speech-enhancement.md` — the experiment record:
  what it is, why we wanted it, results, statistics.
- `docs/evidence/2026-12-23-spike-reuse-speech-enhancement-ori-elite.txt`
  — the CPU spike transcript (synthetic + real video).
- `docs/evidence/2026-12-24-spike-reuse-speech-enhancement-spark.txt`
  — the spark packaging + GPU transcript.

## Quick start (CPU, any Linux box with python3.12)

```sh
cd cpu-venv
sh setup-venv.sh                      # venv + pinned deps + patched mamba-ssm + model
sh run-enhance.sh <input-dir> <output-dir>
```

Long clips (>30 s) use the chunked path:

```sh
EXTRA="--chunk_size_in_seconds 5 --hop_length_portion 0.5" \
  sh run-enhance.sh <input-dir> <output-dir>
```

## Notes

- Model license: OpenMDW-1.1 (ready for commercial use). Weights are NOT
  committed — `setup-venv.sh` downloads them (HF revision
  `31f82f2efad1095034492f236e8dac9239ba713b`, pinned in `cpu-venv/README.md`).
- The lab never serves (conventions §11): everything here is a batch tool.
  Nothing in this tree binds a fleet port or touches a fleet service.
- Every number quoted anywhere near this tree carries a transcript path
  next to it (the UNVALIDATED rule, `docs/lab-conventions.md` §3).
