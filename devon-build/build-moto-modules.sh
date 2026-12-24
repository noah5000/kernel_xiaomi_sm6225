#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Build all Moto G32 (devon) external modules against a prepared 5.15 kernel.
#
# Usage:
#   scripts/build-moto-modules.sh <kernel-src> <kernel-out> <modules-root> [make args...]
#
# Example (out-of-tree kernel build with AOSP/Lineage clang on PATH):
#   scripts/build-moto-modules.sh src-5.15-real out/kernel src-5.15-modules \
#       ARCH=arm64 LLVM=1 CC=clang -j"$(nproc)"
#
# If the kernel was built in-tree (no O=), pass the same directory twice:
#   scripts/build-moto-modules.sh src-5.15-real src-5.15-real src-5.15-modules ...
#
# Prerequisites:
#   - kernel configured and built first (make vendor/devon_defconfig Image modules)
#     so that <kernel-out>/Module.symvers exists;
#   - every module's Kbuild lists its provider symvers in KBUILD_EXTRA_SYMBOLS,
#     so only the build order below matters (providers before consumers).
#
# Environment:
#   KO_OUT  directory to collect the built .ko files into (default: <modules-root>/out-moto)
set -euo pipefail

if [ "$#" -lt 3 ]; then
	sed -n '2,22p' "$0"
	exit 1
fi

KSRC=$(readlink -f "$1")
KOUT=$(readlink -f "$2")
MODS=$(readlink -f "$3")
shift 3
EXTRA_ARGS=("$@")

[ -f "$KOUT/Module.symvers" ] || {
	echo "error: $KOUT/Module.symvers not found; build the kernel (Image modules) first" >&2
	exit 1
}

MAKE=(make -C "$KSRC")
if [ "$KSRC" != "$KOUT" ]; then
	MAKE+=("O=$KOUT")
fi
if [ "${#EXTRA_ARGS[@]}" -gt 0 ]; then
	MAKE+=("${EXTRA_ARGS[@]}")
fi

# Dependency order (see scripts/scan-moto-deps.mjs / notes-moto-deps.txt):
#   sensors_class      -> (touch, FPS, SAR consumers)
#   mmi_annotate       -> mmi_info -> mmi_charger -> mmi_discrete_charger
#   mmi_discrete_charger -> mmi_tcpc -> rt9471_chg_mmi / sgm4154x_chg_mmi
#   mmi_info           -> st21nfc
#   sensors_class      -> aw9610x, touchscreen_mmi, focaltech, ili9882, nova
MODORDER=(
	adapter_class
	sensors_class
	mmi_annotate
	mmi_info
	mmi_charger
	mmi_discrete_charger
	mmi_tcpc
	rt9471_chg_mmi
	sgm4154x_chg_mmi
	st21nfc
	aw9610x
	mmi_relay
	touchscreen_mmi
	focaltech_0flash_v2_mmi
	ili9882_mmi
	nova_0flash_mmi
	ets_bix_mmi
	fpc1020_mmi
	aw99703
	lm3697
	mmi_nfc_clk
	cw2217b_fg_mmi
	sm5602_fg_mmi
	bq2597x_mmi_iio
	ldo_vibrator_mmi
	regulator_vibrator_mmi
	mmi_sys_temp
	moto_f_diag
	moto_f_usbnet
	moto_f_mass_storage
	moto_mmap_fault
	indicator_pwm
)

# Feed every previously built module's Module.symvers into modpost so modules
# can resolve symbols exported by sibling Moto modules (adapter_class,
# mmi_annotate, mmi_charger, ...). MODORDER is topological, so providers come
# before consumers.
EXTRA_SYMS=()
for m in "${MODORDER[@]}"; do
	dir="$MODS/moto/opensource/$m"
	if [ ! -d "$dir" ]; then
		echo "error: missing module directory $dir" >&2
		exit 1
	fi
	echo "=== moto/$m"
	"${MAKE[@]}" M="$dir" KBUILD_EXTRA_SYMBOLS="${EXTRA_SYMS[*]:-}" modules
	if [ -f "$dir/Module.symvers" ]; then
		EXTRA_SYMS+=("$dir/Module.symvers")
	fi
done

DEST=${KO_OUT:-$MODS/out-moto}
mkdir -p "$DEST"
for m in "${MODORDER[@]}"; do
	find "$MODS/moto/opensource/$m" -maxdepth 1 -name '*.ko' -exec cp -f {} "$DEST"/ \;
done
echo "collected $(find "$DEST" -maxdepth 1 -name '*.ko' | wc -l) modules in $DEST"
