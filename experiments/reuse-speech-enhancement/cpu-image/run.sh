#!/bin/sh
# Entrypoint: enhance every audio file under INPUT_DIR, write .flac to OUTPUT_DIR.
# Usage (container):  run.sh [INPUT_DIR] [OUTPUT_DIR]     (defaults /data/in /data/out)
set -e
IN="${1:-/data/in}"
OUT="${2:-/data/out}"
CONFIG=/opt/REUSE/recipes/USEMamba_30x1_lr_00002_norm_05_vq_065_nfft_320_hop_40_NRIR_012_pha_0005_com_04_early_001.yaml
mkdir -p "$OUT"
echo "input=$IN output=$OUT"
exec python /opt/driver_cpu.py --input_folder "$IN" --output_folder "$OUT" --config "$CONFIG"