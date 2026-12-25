#!/usr/bin/env bash
# Build the devon 5.15 kernel (Image + in-tree modules) out of tree.
# Usage: ./devon-build/build-kernel.sh [extra make args...]
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

export ARCH=arm64
O=${O:-$ROOT/out/kernel}
JOBS=${JOBS:-$(nproc)}

mkdir -p "$O"

# Without LLVM=1 in the environment, use clang/LLVM.
MAKE_FLAGS=(LLVM=1)
if [ -n "${CC:-}" ]; then
	MAKE_FLAGS+=(CC="$CC")
fi

echo "=== configuring (vendor/devon_defconfig) -> $O/.config"
make -C "$ROOT" O="$O" "${MAKE_FLAGS[@]}" "$@" vendor/devon_defconfig

# The embedded-DTB option links $O/arch/arm64/kernel/devon.dtb into the Image.
# Prepare it from the merged devon DTB (variant defaults to pvt; override with
# DEVON_VARIANT=evt|dvt2|pvt).
if grep -q '^CONFIG_ARM64_EMBEDDED_DEVON_DTB=y' "$O/.config"; then
	VARIANT=${DEVON_VARIANT:-pvt}
	"$ROOT/devon-build/build-devon-dtb.sh" "$VARIANT"
	EMBED=$ROOT/devicetrees/out/merged/devon-$VARIANT-merged.dtb
	mkdir -p "$O/arch/arm64/kernel"
	if ! cmp -s "$EMBED" "$O/arch/arm64/kernel/devon.dtb" 2>/dev/null; then
		cp -f "$EMBED" "$O/arch/arm64/kernel/devon.dtb"
	fi
	echo "=== embedded DTB ($VARIANT) -> $O/arch/arm64/kernel/devon.dtb"
fi

echo "=== building Image + modules (-j$JOBS)"
make -C "$ROOT" O="$O" "${MAKE_FLAGS[@]}" -j"$JOBS" "$@" Image modules

echo "=== config sanity check"
grep -E 'CONFIG_QCOM_PANEL_EVENT_NOTIFIER|CONFIG_DRM=|CONFIG_DRM_PANEL' "$O/.config" || true
if grep -qw 'CONFIG_DRM_PANEL' "$O/include/generated/autoconf.h"; then
	echo "OK: CONFIG_DRM_PANEL present in autoconf.h"
else
	echo "WARNING: CONFIG_DRM_PANEL missing in autoconf.h (check select DRM_PANEL in drivers/soc/qcom/Kconfig)" >&2
fi
if grep -Eq '\b(of_drm_find_panel|panel_event_notifier_register)\b' "$O/Module.symvers"; then
	echo "OK: panel notifier symbols exported in Module.symvers"
else
	echo "WARNING: panel notifier symbols missing from Module.symvers" >&2
fi

echo "=== done: Image -> $O/arch/arm64/boot/Image"
