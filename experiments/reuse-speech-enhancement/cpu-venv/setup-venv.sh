#!/bin/sh
# RE-USE CPU venv recipe — reproduces the B1-validated x86 CPU path (and
# the W1 aarch64 image path) on any Linux box with python3.12.
#
# Steps: venv -> pinned deps (torch from the CPU index) -> vendor the
# mamba-ssm sdist + apply the two-site CPU patch -> download the RE-USE
# model (warms the HF cache the driver reads, and lays out the repo tree
# for PYTHONPATH) -> import smoke.
#
# Env overrides: PY (python binary, default python3.12), VENV (default
# .venv-reuse), MODEL_DIR (default REUSE).
set -eu
cd "$(dirname "$0")"
PY=${PY:-python3.12}
VENV=${VENV:-.venv-reuse}
MODEL_DIR=${MODEL_DIR:-REUSE}

command -v "$PY" >/dev/null 2>&1 || { echo "ERROR: $PY not found"; exit 1; }

echo "== venv =="
[ -x "$VENV/bin/python" ] || "$PY" -m venv "$VENV"
"$VENV/bin/pip" install --upgrade pip >/dev/null

echo "== pinned deps (torch from the CPU index) =="
"$VENV/bin/pip" install -r requirements.txt

echo "== mamba-ssm sdist: vendor + two-site CPU patch =="
mkdir -p src
if [ ! -f src/mamba_ssm-2.3.2.post1.tar.gz ]; then
    "$VENV/bin/pip" download --no-deps mamba-ssm==2.3.2.post1 -d src/
fi
rm -rf src/mamba_ssm-2.3.2.post1
tar -xzf src/mamba_ssm-2.3.2.post1.tar.gz -C src/
cd src/mamba_ssm-2.3.2.post1
patch -p1 < "$OLDPWD/patches/mamba_ssm-selective_scan_interface.patch"
patch -p1 < "$OLDPWD/patches/mamba_ssm-init.patch"
cd "$OLDPWD"
grep -q "_HAS_SELECTIVE_SCAN_CUDA" src/mamba_ssm-2.3.2.post1/mamba_ssm/ops/selective_scan_interface.py \
    || { echo "ERROR: patch did not apply"; exit 1; }
SP=$("$VENV/bin/python" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')
rm -rf "$SP/mamba_ssm"
cp -r src/mamba_ssm-2.3.2.post1/mamba_ssm "$SP/mamba_ssm"

echo "== RE-USE model (HF cache + repo tree) =="
"$VENV/bin/huggingface-cli" download nvidia/NVIDIA-NemotronLabs-RE-USE >/dev/null
"$VENV/bin/huggingface-cli" download nvidia/NVIDIA-NemotronLabs-RE-USE --local-dir "$MODEL_DIR" >/dev/null

echo "== import smoke =="
PYTHONPATH="$MODEL_DIR" "$VENV/bin/python" -c "from mamba_ssm import Mamba; import torch; print('import-smoke torch', torch.__version__)"

echo "done. run: sh run-enhance.sh <input-dir> <output-dir>"