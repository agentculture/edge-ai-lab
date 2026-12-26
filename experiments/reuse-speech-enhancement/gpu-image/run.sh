#!/usr/bin/env bash
# GPU run of the RE-USE repo's UNMODIFIED inference path inside
# reuse-spike-gpu:<tag> on spark (NVIDIA GB10).
#
# HARD RULES (brief W2) baked into this script:
#  - shared production box: touches only ~/reuse-spike/gpu/ and
#    reuse-spike-gpu:* images; never the lobes fleet.
#  - memory gate: GB10 uses unified memory, nvidia-smi reports
#    memory.used/total as "Not Supported", so the gate is evaluated on
#    system RAM via `free`. Above 80% used -> abort, do not run.
#  - short clips only; container is removed after (--rm).
#
# Usage (on spark): bash run.sh [clip.wav] [tag]
#   clip defaults to noisy_10db.wav (must exist in
#   ~/reuse-spike/inputs/audio_synth_in/); tag defaults to 1.
set -euo pipefail
CLIP="${1:-noisy_10db.wav}"
TAG="${2:-1}"
HOME_DIR="$HOME/reuse-spike"
IN="$HOME_DIR/inputs/audio_synth_in"
OUT="$HOME_DIR/gpu/out-$TAG"
HF="$HOME_DIR/gpu/hf-cache"

[ -f "$IN/$CLIP" ] || { echo "missing input: $IN/$CLIP"; exit 1; }
docker image inspect "reuse-spike-gpu:$TAG" >/dev/null || {
    echo "image reuse-spike-gpu:$TAG not found; build first"; exit 1; }

echo "== memory gate (unified memory: nvidia-smi reports N/A on GB10) =="
nvidia-smi || true
free | awk '/^Mem:/ {printf "used %d/%d GB = %.1f%%\n", $3, $2, ($3/$2)*100}'
USED_PCT=$(free | awk '/^Mem:/ {printf "%d", ($3/$2)*100}')
if [ "$USED_PCT" -gt 80 ]; then
    echo "ABORT: memory used ${USED_PCT}% > 80% gate (brief W2 hard rule). Not running."
    exit 1
fi

mkdir -p "$OUT" "$HF"
echo "== run: $CLIP through the repo's inference.py (unmodified) =="
# --gpus all: single GB10; the repo guard needs torch.cuda.is_available().
# inference.py loads config.json + weights from the HF hub on first use;
# HF_HOME volume makes repeat runs cache-hit. Output lands in $OUT on the
# host (mounted), so --rm loses nothing. torchaudio.save writes .flac via
# torchcodec (devel image ships the CUDA libs; ffmpeg installed) — that
# I/O path was NOT exercised until a real run (see report, Open items).
time docker run --rm --gpus all \
    -v "$IN/$CLIP:/opt/REUSE/noisy_audio/$CLIP:ro" \
    -v "$OUT:/opt/REUSE/enhanced_audio" \
    -v "$HF:/hf-cache" \
    -e HF_HOME=/hf-cache \
    "reuse-spike-gpu:$TAG" \
    bash -lc "python ./inference.py \
        --input_folder ./noisy_audio \
        --output_folder ./enhanced_audio \
        --config ./recipes/USEMamba_30x1_lr_00002_norm_05_vq_065_nfft_320_hop_40_NRIR_012_pha_0005_com_04_early_001.yaml"

echo "== post-run memory =="
free | awk '/^Mem:/ {printf "used %d/%d GB = %.1f%%\n", $3, $2, ($3/$2)*100}'
ls -la "$OUT"
echo "Done. Outputs in $OUT (scp back per brief). Container auto-removed (--rm)."