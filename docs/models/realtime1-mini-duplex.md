# realtime1-mini full-duplex on spark2 — experiment record

Status: **NOT RUNNING** (experiment paused 2026-12-25 by operator stop order).
The single-stage thinker (`thinker-default`, :8092) remains the primary
talk path. This file records what was attempted, what was measured, and
what a future operator should try first. Written under the lab's
cite-don't-delete convention: the record stays even though the
configuration does not run.

## What this is

An attempt to serve `fishaudio/realtime1-mini` as a **full-duplex** pipeline
on spark2 (1x GB10, 121 GiB unified RAM, driver 595.112.07 / CUDA 13.2)
using the vllm-omni nightly image (`vllm/vllm-omni:nightly`), deploy config
`fish_realtime_duplex_s2_pro.yaml`. The duplex pipeline is four stages on
one GPU:

| Stage | Role | Model | Weights (measured) |
| --- | --- | --- | --- |
| 0 | Streaming resident thinker | `fishaudio/realtime1-mini-thinker` | 67.98 GiB (doc said 66.1) |
| 1 | Control-plane ATD sidecar (320 ms cadence) | `fishaudio/realtime1-mini-atd` | 9.15 GiB (doc said 9.1) |
| 2 | Fish Speech S2-Pro Dual-AR TTS talker | `fishaudio/s2-pro` | **10.86 GiB (doc said ~8.5)** |
| 3 | Stateful streaming DAC vocoder (44.1 kHz) | `fishaudio/s2-pro` (codec.pth) | 1.74 GiB on disk (doc said ~1) |

Why: the single-stage thinker answers in text and a CPU TTS (s2-pro on
Core) voices it at ~25x realtime — a 2-4 minute wait per reply. The duplex
pipeline voices on the GPU (S2-Pro talker + DAC), targeting seconds-level
round-trips and true conversation.

## Why it is not running

Six launch attempts (2026-12-24 21:40Z - 2026-12-25 00:15Z), all blocked by
per-stage GPU memory budgeting. The failure signature is identical each
time, and the engine states the cause verbatim:

```text
ValueError: No available memory for the cache blocks. The KV cache gets
what is left after the model and its activations within
`gpu_memory_utilization`=X; increase it ... or decrease `max_model_len`
or `max_num_seqs`.
```

The shipped yaml's per-stage `gpu_memory_utilization` values (0.88 / 0.22
/ 0.50 / 0.12) assume a **2-GPU 96 GiB** layout. Collapsing four stages
onto one 121 GiB device with a sum <= ~0.94 budget (earlyoom is active on
the host) left each stage too little room for activations + KV cache after
weights.

## Attempts

| # | gmu sum (0/1/2/3) | Other changes | Outcome |
| --- | --- | --- | --- |
| 0 | 0.58/0.09/0.08/0.05 | port 8093 | **Port collision** — 8093 on the tailnet IP is owned by another agent's service, `culture-fixer` (uid 1001, answers HTTP 401). Container never started. Re-ported to 8094. |
| 1 | 0.61/0.09/0.09/0.02 (0.81) | stage 0 raised after KV shortfall | Stage 0 passed; **stage 1 KV = 0.0 GiB** |
| 2 | 0.61/0.12/0.10/0.03 (0.86) | stage 1 raised | Stage 1 **still KV = 0.0** — encoder cache "profiled with 256 audio items of the maximum feature size", taken from the KV cache |
| 3 | 0.61/0.16/0.10/0.03 (0.90) | stage 1 gmu 0.16 + `max_num_seqs` 64->16 (the engine's own remediation hint) | **Stage 1 passed**; stage 2 **KV = 0.0** — model measured 10.86 GiB, not the documented ~8.5 |
| 4 | 0.61/0.16/0.14/0.03 (0.94) | stage 2 gmu 0.14 + `max_num_seqs` 16->4; stage-2 invariants (chunked-prefill off, async off, batched==max_model_len==16384) verified intact | **Torn down by operator stop order mid-load — outcome UNTESTED** |

Attempt history detail: attempt 0's first run also demonstrated that a
`docker run` port-bind failure leaves the container in `Created` state
(needs `docker rm -f` before relaunch). Attempt 4 (row 4 above) was killed
at ~105 s by the stop order; its stage-2 configuration was never exercised.

What was proven along the way:

- Stage 0 loads and reaches KV allocation at gmu 0.61 with
  `max_model_len` 65536 + MTP + FULL_AND_PIECEWISE cudagraphs
  (weights+non-torch 67.98 GiB, activations 1.15, graphs 0.34).
- Stage 1 (ATD) loads and reaches READY at gmu 0.16 with
  `max_num_seqs` 16.
- The single-GPU edit itself is sound: `devices: "0"` on all stages,
  local bind-mounted weight dirs (`/models/thinker`, `/models/atd`,
  `/models/s2pro`), no hub fetch needed.
- Weights integrity (independently re-verified by the handler):
  atd 25/25 hub files, `sha256sum -c` OK including both safetensors
  shards, safetensors index 951/951 tensors; s2-pro 13/13 files, every
  on-disk size equals the hub tree-API size, index 358/358 tensors.

## Recovery ladder for the next operator

The yaml on spark2 already carries the attempt-4 configuration
(gmu 0.61/0.16/0.14/0.03, `max_num_seqs` 32/16/4/16). To resume:

1. Relaunch: `ssh spark2 'bash /home/spark2/realtime1/launch-duplex.sh'`
   (idempotent: removes any stale `thinker-duplex`, stops
   `thinker-default`, polls :8094/health for 12 min, dumps logs on
   death).
2. If stage 2 reports KV = 0 again: decrease `max_model_len`
   16384 -> 8192 **together with** `max_num_batched_tokens` (the
   batched==len invariant must hold), or raise its gmu to 0.16.
3. If stage 3 (DAC) blocks: raise its gmu 0.03 -> 0.05; it runs
   `enforce_eager` (no graph memory) and its weights are only 1.74 GiB.
4. Keep the gmu sum <= ~0.94; earlyoom is active. Watch
   `free -g` during load — abort and restore `thinker-default` if
   available RAM drops below ~8 GiB.
5. Untried alternatives from the yaml header: the FP8 thinker layout
   roughly halves stage-0 weights; dropping the MTP
   `speculative_config` frees stage-0 memory.
6. Smoke test once READY: `docker cp` the smoke script in and run it
   inside the container (it sends `test_16k.wav` over
   `ws://localhost:8094/v1/realtime?duplex=1` and expects real
   `audio.delta` bytes).

## Artifacts

On spark2 (`/home/spark2/realtime1/`):

- `models/realtime1-mini-atd` (9.1G) and `models/s2-pro` (11G) —
  verified-complete weights
- `fish_realtime_duplex_s2_pro_single_gpu.yaml` — the single-GPU edit
  (attempt-4 config)
- `launch-duplex.sh` — idempotent launch + health-poll script
- `smoke_duplex.py` — in-container WebSocket smoke test (port 8094)

On Core (`/tmp/opencode/`):

- `briefs/duplex/launch-spec/report.md` — launch recipe + client
  protocol contract (63 facts, check_facts all_found, grade matches)
- `briefs/duplex/weights/report.md` — download + integrity evidence
  (31 facts)
- `briefs/duplex/client/report.md` — client build report (15 facts);
  `reuse-test/duplex_client.py` — the Core-side client (push-to-talk v1:
  mic/file -> WS -> GPU audio -> speaker with `playback.ack`
  backpressure). **Locally validated only** (compile, wav load, mic
  byte-rate, retry path); never tested against a live duplex server
  because none became healthy. Barge-in / continuous mode is future
  work.
- `briefs/duplex/wave2/` — staged yaml / launch / smoke copies

Port note: duplex uses **8094** (bridge `-p 8094:8094`). Port 8093 on
spark2's tailnet IP belongs to `culture-fixer` (uid 1001) — do not
rebind it.

## Related state

- `thinker-default` (:8092, default attention path on driver 595) is
  the restored primary talk path; `thinker-d` (ladder flags) stays
  stopped as the documented fallback.
- `model-gear-stt` (:9002) remained down throughout this experiment —
  a separate, deterministic NeMo `ASRModel` abstract-class incident,
  untouched per the hard rule (see memory record
  `spark2-stt-down-post-reboot`).
- Driver / root-fix state: memory record
  `realtime1-driver-595-rootfix-verified`.

## Honest gaps

- Attempt 4's stage-2 fix (gmu 0.14 + seqs 4) is untested — the
  container was torn down mid-load by the stop order.
- The documented weight sizes in the shipped yaml are wrong for stage 2
  (10.86 GiB measured vs ~8.5 documented); any future budget arithmetic
  should use measured values.
- Whether the server resamples DAC 44.1 kHz to a client-declared 24 kHz
  output rate was never verified (the client declares 44100 to match
  native).
- No duplex session ever ran; every latency claim about duplex output is
  unmeasured.
