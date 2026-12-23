#!/bin/sh
# Enhance every audio file under INPUT_DIR, writing <name>.flac to OUTPUT_DIR.
# CPU path (the B1-validated driver). Long clips (>30 s): pass the chunked
# flags via EXTRA, e.g.
#   EXTRA="--chunk_size_in_seconds 5 --hop_length_portion 0.5" \
#     sh run-enhance.sh in/ out/
#
# Env overrides: VENV, MODEL_DIR, OMP_NUM_THREADS (default 4).
set -eu
cd "$(dirname "$0")"
IN=${1:?usage: run-enhance.sh <input-dir> <output-dir>}
OUT=${2:?usage: run-enhance.sh <input-dir> <output-dir>}
VENV=${VENV:-.venv-reuse}
MODEL_DIR=${MODEL_DIR:-REUSE}
CFG=${CFG:-recipes/USEMamba_30x1_lr_00002_norm_05_vq_065_nfft_320_hop_40_NRIR_012_pha_0005_com_04_early_001.yaml}
mkdir -p "$OUT"
OMP_NUM_THREADS=${OMP_NUM_THREADS:-4} PYTHONPATH="$MODEL_DIR" \
    exec "$VENV/bin/python" driver_cpu.py \
        --input_folder "$IN" --output_folder "$OUT" --config "$CFG" ${EXTRA:-}