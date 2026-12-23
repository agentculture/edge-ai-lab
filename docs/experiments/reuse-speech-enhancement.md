# RE-USE universal speech enhancement — experiment record

**Status: SPIKE COMPLETE — CPU and GPU paths measured, packaging landed**
(2026-12-23/24). This is not an `arm` under `setup/`: the arm vocabulary
(`device_class`, `engine`) is closed to LLM serving workloads and RE-USE is
not one; extending it for non-LLM workloads is tracked in
[edge-ai-lab#6](https://github.com/agentculture/edge-ai-lab/issues/6).
Until that lands, the proven configurations live under
[`experiments/reuse-speech-enhancement/`](../../experiments/reuse-speech-enhancement/README.md).

## What it is

[NVIDIA-NemotronLabs-RE-USE](https://huggingface.co/nvidia/NVIDIA-NemotronLabs-RE-USE):
a 9.6M-parameter multilingual universal speech-enhancement model (SEMamba:
conv encoder/decoder + 30 bi-directional Mamba layers), OpenMDW-1.1 licensed,
accepting mono wav 8–48 kHz. Designed to restore speech across additive
noise, reverberation, clipping, bandwidth limitation, codec artifacts, packet
loss.

## Why we wanted it

The mesh's audio pipeline records real-world speech (community events,
realtime calls) that arrives degraded. An enhancement stage between capture
and STT could raise ASR accuracy and human listenability without adding a
served lane — a batch/offline tool, not a gateway role. RE-USE is the
current best small model for this (9.6M params, beats 250M–500M rivals on
the URGENT 2025 subset per its card).

First real application: Hebrew speech from a real recording
(IMG_4302.MOV, 59 s, community-event toast) + a controlled synthetic phase
(TTS clean reference + pink-noise degradation) to have ground truth.

## What was measured

### Synthetic phase (clean reference available)

Box: the operator's own x86 box (12 cores) — CPU inference. Not a fleet-box
token; the deviation from the evidence box vocabulary is noted in the
transcript. Synthetic material: mesh TTS Hebrew sentence (10.797 s, 24 kHz)
degraded with pink noise at measured SNR 10.1 dB and 0.0 dB.

| clip | PESQ_wb | STOI | ASR char acc |
|---|---|---|---|
| noisy 10 dB | 1.112 | 0.896 | 1.000 |
| enhanced 10 dB | 2.682 | 0.947 | 1.000 |
| noisy 0 dB | 1.028 | 0.747 | 0.907 |
| enhanced 0 dB | 1.701 | 0.877 | 0.911 |

Reading: large objective gains at both degradation levels; ASR accuracy is
perfectly preserved at 10 dB and statistically unchanged at 0 dB (residual
errors survive enhancement). Runtime ~61 s wall per second of audio on CPU —
viable for offline batches, not realtime.

### Video phase (real recording, no ground truth)

59.42 s Hebrew community-event toast (44.1 kHz): chunked-path enhancement ran
clean (exact duration match, no clipping/NaN). RE-USE suppressed the loud
background components (peak −1.6 → −17.4 dB, RMS −32.3 → −37.8 dB). STT
before/after is neutral-to-slightly-positive (descriptive only). Deliverables
remuxed to `.mp4` (pure + RMS-matched loud variant). Runtime: 8826 s wall
(~148 s/s at 44.1 kHz chunked).

### Packaging phase (2026-12-23/24)

- **CPU venv recipe** (x86): pinned requirements + the two-site mamba-ssm CPU
  patch; the configuration the spike itself ran on.
- **CPU image** (aarch64, built natively on the DGX Spark):
  `reuse-spike-cpu:v1`, image
  `sha256:afda715e32e0929293ffa4cb29ebf39ac5c4cfa53070e5e6e8077588145f4a88`,
  3.08 GB. Container run on spark: exit 0, 10.797 s clip in 979.35 s wall.
  Output vs the x86 reference: same rate/duration, RMS −1.48 dB, waveform
  correlation 0.991573, STOI 0.996.
- **GPU image** (DGX Spark, GB10 / sm_121, CUDA 13):
  `reuse-spike-gpu:1`, image
  `sha256:8aa2fb78e1be06fbf5b1267da19d5965baffbf291e0c88e656106ce0708b383b`,
  13.7 GB, torch 2.11.0+cu130, mamba-ssm 2.3.2.post1 + causal-conv1d 1.7.0
  compiled from source with native sm_121 cubins (cuobjdump-verified),
  torchcodec 1.0.0 fixing the torchaudio I/O path.
- **GPU inference** (spark, repo's unmodified `inference.py`): short clips
  9.7 s / 9.6 s / 7.5 s wall (24 kHz 10.8 s clips and a 5.1 s 44.1 kHz
  clip, warm HF cache); the 59.4 s video clip through the chunked path in
  41.1 s wall. GPU outputs are byte-identical to the earlier session's runs
  (sha256 match on all four clips — deterministic).
- **GPU-vs-CPU equivalence**: correlation ≥ 0.999996, RMS delta 0.00 dB,
  STOI 1.000 on all four clips (whole-file and chunked paths).

Speedup measured on the video clip: 8826 s (CPU) → 41.1 s (GPU) ≈ 215×.

### Published benchmarks (the model card, cited not measured)

URGENT 2025 non-blind test set (model card, fetched 2026-12-23):

| subset | PESQ | STOI | CAcc | rival |
|---|---|---|---|---|
| full set | 2.57 | 0.78 | 89.17 | UniPASE 500M: 2.17 / 0.76 / 87.28 |
| 16 kHz | 2.47 | 0.82 | 87.09 | UniSE: 1.46 / 0.62 / 54.82 |
| 44.1 kHz | 2.47 | 0.80 | 91.54 | Resemble Enhance: 1.33 / 0.41 / 47.22 |
| 48 kHz | 2.59 | 0.77 | 91.05 | ClearVoice: 2.09 / 0.70 / 89.92 |

These are the card's numbers on NVIDIA's evaluation set; our own measurements
above are on our material and are not comparable to them.

## Why it is not running (yet)

- It is a batch tool, not a served lane — nothing to hand to lobes as a
  profile/shape. Adoption would be as a lab-side preprocessing step (or a
  media-cli utility), which is outside this spike's scope.
- The 0 dB ASR result says enhancement alone does not rescue heavily
  degraded input for streaming ASR; an adoption case needs a real-corpus
  evaluation (before/after ASR on recorded mesh audio), not just synthetic.
- GPU path now measured on spark; a Thor/Orin replication would need
  mamba-ssm builds for sm_110/sm_87 — follow-up, not a blocker.

## Evidence

- CPU transcript:
  `docs/evidence/2026-12-23-spike-reuse-speech-enhancement-ori-elite.txt`
  (raw run logs, metrics output, STT transcripts, environment facts).
- Spark transcript (packaging + GPU):
  `docs/evidence/2026-12-24-spike-reuse-speech-enhancement-spark.txt`.
- Numbers above come only from those transcripts and the cited model card;
  nothing back-filled.
