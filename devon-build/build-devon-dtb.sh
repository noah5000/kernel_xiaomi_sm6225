#!/usr/bin/env bash
# Create the merged devon DTB that gets embedded in the 5.15 kernel Image.
#
#   base:    devicetrees/out/merged/khaje-518.dtb (khaje + techpack base overlays)
#   overlay: devicetrees/out/merged/devon-<variant>.dtbo (devon board + devon
#            camera/audio/display overlays, built by devicetrees/build.sh)
#
# The result is padded with 32 KiB of free space so the kernel can install the
# bootloader's /chosen and /memory properties into the blob at boot time.
#
# Usage: ./devon-build/build-devon-dtb.sh [evt|dvt2|pvt]
# Output: devicetrees/out/merged/devon-<variant>-merged.dtb
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN=${BIN:-$HOME/bin}
VARIANT=${1:-${DEVON_VARIANT:-pvt}}

case "$VARIANT" in
	evt|dvt2|pvt) ;;
	*) echo "error: unknown devon variant '$VARIANT' (use evt, dvt2 or pvt)" >&2; exit 1 ;;
esac

BASE=$ROOT/devicetrees/out/merged/khaje-518.dtb
OVERLAY=$ROOT/devicetrees/out/merged/devon-$VARIANT.dtbo
OUT=$ROOT/devicetrees/out/merged/devon-$VARIANT-merged.dtb

[ -f "$BASE" ] || { echo "error: missing $BASE; run ./devon-build/build-dt.sh first" >&2; exit 1; }
[ -f "$OVERLAY" ] || { echo "error: missing $OVERLAY; run ./devon-build/build-dt.sh first" >&2; exit 1; }
[ -x "$BIN/ufdt_apply_overlay" ] || { echo "error: missing $BIN/ufdt_apply_overlay; run ./devon-build/setup-tools.sh" >&2; exit 1; }

"$BIN/ufdt_apply_overlay" "$BASE" "$OVERLAY" "$OUT.tmp" >/dev/null

python3 - "$OUT.tmp" "$OUT" <<'PY'
import struct
import sys

src, dst = sys.argv[1], sys.argv[2]
data = bytearray(open(src, "rb").read())
magic, total = struct.unpack_from(">II", data, 0)
if magic != 0xd00dfeed:
    raise SystemExit(f"error: bad FDT magic 0x{magic:08x}")
if total > len(data):
    raise SystemExit(f"error: truncated FDT ({total} > {len(data)})")

pad = 32 * 1024
out = data[:total] + b"\0" * pad
struct.pack_into(">I", out, 4, total + pad)
open(dst, "wb").write(out)
print(f"build-devon-dtb: {dst} ({len(out)} bytes, {pad} bytes free space)")
PY

rm -f "$OUT.tmp"
