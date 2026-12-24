#!/usr/bin/env bash
# Build devon 5.15 device trees: devicetrees/out/dtb.img + dtbo.img.
# Requires the tools from setup-tools.sh in ~/bin (or BIN=...).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN=${BIN:-$HOME/bin}
export PATH="$BIN:$PATH"

cd "$ROOT/devicetrees"

KERNEL_DIR="$ROOT" \
CAMERA_KERNEL_DIR="$ROOT/modules/qcom/opensource/camera-kernel" \
QDTC="$BIN" \
UFDT_APPLY_OVERLAY="$BIN/ufdt_apply_overlay" \
MKDTBOIMG="$BIN/mkdtboimg.py" \
CPP="gcc -E" \
FDTOVERLAYMERGE="$BIN/fdtoverlaymerge" \
FDTOVERLAY="$BIN/fdtoverlay" \
FDTGET="$BIN/fdtget" \
FDTPUT="$BIN/fdtput" \
./build.sh

ls -lh "$ROOT/devicetrees/out/dtb.img" "$ROOT/devicetrees/out/dtbo.img"