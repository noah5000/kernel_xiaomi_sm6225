#!/usr/bin/env bash
# Build a temporary 5.15 devon boot image for `fastboot boot` (RAM only).
#
# The image is a header v3 boot image (normal boot path on this non-A/B Moto):
#   - kernel:  out/kernel/arch/arm64/boot/Image (with the embedded devon DTB)
#   - ramdisk: Mist reference boot ramdisk + all 5.15 modules staged in
#              /lib/modules/<uname -r>/ (picked up before the 4.19 vendor
#              ramdisk modules)
# The output is zero-padded to the 96 MiB boot partition size.
#
# Prerequisites:
#   ./devon-build/build-kernel.sh
#   ./devon-build/build-moto.sh
#   ./devon-build/build-techpack.sh
#   ./mist/boot_unpacked/ramdisk (from the Mist boot.img in mist.tar.gz)
#
# Usage: ./devon-build/pack-boot.sh [v3|v2]
#   v3 (default): normal boot path, output out/boot/devon-5.15-boot.img
#   v2:           recovery path (loads the Mist recovery UI; useful as a
#                 diagnostic with a visible screen/adb), output
#                 out/boot/devon-5.15-recovery.img
set -euo pipefail

MODE=${1:-${MODE:-v3}}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN=${BIN:-$HOME/bin}
export PATH="$BIN:$PATH"
O=${O:-$ROOT/out/kernel}
MIST=${MIST:-$ROOT/mist}
WORK=${WORK:-$ROOT/out/boot}
VARIANT=${DEVON_VARIANT:-pvt}
PAD=${PAD:-100663296}
JOBS=${JOBS:-$(nproc)}

IMAGE=$O/arch/arm64/boot/Image
RAMDISK_IN=$MIST/boot_unpacked/ramdisk
MOTO_KO=${MOTO_KO:-$ROOT/modules/out-moto}
TECH_KO=${TECH_KO:-$ROOT/modules/out-tech}
FSTAB=$ROOT/devon-build/fstab.qcom
# In-tree usb_f_diag exports the same symbols as Moto's moto_f_diag and is not
# needed on devon (moto_f_diag provides the diag USB function). Loading both
# makes init fail its module-load phase and reboot into recovery.
SKIP_MODULES=${SKIP_MODULES:-usb_f_diag.ko}

[ -f "$IMAGE" ] || { echo "error: missing $IMAGE; run ./devon-build/build-kernel.sh" >&2; exit 1; }
[ -f "$RAMDISK_IN" ] || { echo "error: missing $RAMDISK_IN (Mist boot ramdisk); extract mist.tar.gz into $MIST" >&2; exit 1; }
[ -f "$FSTAB" ] || { echo "error: missing $FSTAB" >&2; exit 1; }
[ -f "$BIN/mkbootimg.py" ] || { echo "error: missing $BIN/mkbootimg.py; run ./devon-build/setup-tools.sh" >&2; exit 1; }
command -v depmod >/dev/null || { echo "error: depmod (kmod) not found" >&2; exit 1; }
command -v cpio >/dev/null || { echo "error: cpio not found" >&2; exit 1; }

REL=${REL:-}
if [ -z "$REL" ]; then
	REL=$(sed -n 's/^#define UTS_RELEASE "\(.*\)"$/\1/p' "$O/include/generated/utsrelease.h" 2>/dev/null || true)
fi
if [ -z "$REL" ]; then
	REL=$(make -s -C "$ROOT" O="$O" ARCH=arm64 LLVM=1 kernelrelease)
fi
echo "pack-boot: mode=$MODE variant=$VARIANT release=$REL"
[ -n "$REL" ] || { echo "error: cannot determine kernel release" >&2; exit 1; }

if [ "$MODE" = "v2" ]; then
	IMG=${IMG:-$WORK/devon-5.15-recovery.img}
else
	IMG=${IMG:-$WORK/devon-5.15-boot.img}
fi

rm -rf "$WORK/root" "$WORK/modstage" "$WORK/modules.all" "$WORK/modules.txt"
mkdir -p "$WORK/root" "$WORK/modstage/lib/modules/$REL" "$WORK/modules.all"

echo "=== collecting modules"
collect() {
	local src=$1
	[ -d "$src" ] || { echo "error: missing module dir $src" >&2; exit 1; }
	find "$src" -type f -name '*.ko' -print0
}
collect "$O" > "$WORK/modules.all/list"
collect "$MOTO_KO" >> "$WORK/modules.all/list"
collect "$TECH_KO" >> "$WORK/modules.all/list"

declare -A seen=()
count=0
while IFS= read -r -d '' ko; do
	b=$(basename "$ko")
	case " $SKIP_MODULES " in
	*" $b "*) echo "skipping $b (superseded by Moto module)"; continue ;;
	esac
	if [ -n "${seen[$b]:-}" ]; then
		if cmp -s "$ko" "${seen[$b]}"; then
			continue
		fi
		echo "error: duplicate module filename '$b':" >&2
		echo "       ${seen[$b]}" >&2
		echo "       $ko" >&2
		exit 1
	fi
	seen[$b]=$ko
	cp -f "$ko" "$WORK/modstage/lib/modules/$REL/$b"
	count=$((count + 1))
done < "$WORK/modules.all/list"
echo "collected $count modules"
[ "$count" -gt 0 ] || { echo "error: no .ko files found" >&2; exit 1; }

# Canonical module names, one per line (libmodprobe strips .ko and maps - to _).
(
	cd "$WORK/modstage/lib/modules/$REL"
	for ko in *.ko; do
		n=${ko%.ko}
		echo "${n//-/_}"
	done | LC_ALL=C sort -u > modules.load
)

echo "=== depmod"
depmod -a -b "$WORK/modstage" "$REL"
ls -l "$WORK/modstage/lib/modules/$REL/modules.dep" "$WORK/modstage/lib/modules/$REL/modules.load" >/dev/null

echo "=== unpacking Mist ramdisk"
(
	cd "$WORK/root"
	umask 0
	gzip -dc "$RAMDISK_IN" | cpio -idmu --quiet --no-preserve-owner
)
mkdir -p "$WORK/root/lib/modules"
rm -rf "$WORK/root/lib/modules/$REL"
cp -a "$WORK/modstage/lib/modules/$REL" "$WORK/root/lib/modules/$REL"
# Drop any 4.19-flat modules.load fallback names? No: /lib/modules/$REL takes
# precedence and the installed vendor_ramdisk supplies /lib/modules separately.
chmod -R a+rX "$WORK/root/lib/modules/$REL"

# Stock Mist ships fstab.qcom only in vendor_boot's ramdisk; include the same
# file in the boot ramdisk so first-stage init can always find it (identical
# bytes are harmless if the bootloader also merges the vendor ramdisk).
mkdir -p "$WORK/root/first_stage_ramdisk"
cp -f "$FSTAB" "$WORK/root/first_stage_ramdisk/fstab.qcom"
chmod 0644 "$WORK/root/first_stage_ramdisk/fstab.qcom"

echo "=== packing ramdisk"
(
	cd "$WORK/root"
	umask 0
	find . -print0 | LC_ALL=C sort -z |
		cpio --null -o -H newc --owner=0:0 --quiet | gzip -9 -n > "$WORK/ramdisk"
)
ls -l "$WORK/ramdisk"

echo "=== building boot image ($MODE)"
rm -f "$WORK/image.raw" "$IMG"
if [ "$MODE" = "v2" ]; then
	DTB=$ROOT/devicetrees/out/merged/devon-$VARIANT-merged.dtb
	[ -f "$DTB" ] || { echo "error: missing $DTB; run ./devon-build/build-devon-dtb.sh $VARIANT" >&2; exit 1; }
	python3 "$BIN/mkbootimg.py" \
		--header_version 2 --pagesize 4096 \
		--base 0x00000000 --kernel_offset 0x00008000 \
		--ramdisk_offset 0x01000000 --tags_offset 0x00000100 \
		--dtb_offset 0x01f00000 \
		--os_version 17.0.0 --os_patch_level 2026-11 \
		--kernel "$IMAGE" --ramdisk "$WORK/ramdisk" --dtb "$DTB" \
		--cmdline 'androidboot.console=ttyMSM0 androidboot.hardware=qcom androidboot.memcg=1 console=ttyMSM0,115200n8 earlycon=msm_geni_serial,0x4a90000 loop.max_part=7 lpm_levels.sleep_disabled=1 msm_rtb.filter=0x237 service_locator.enable=1 swiotlb=2048 buildvariant=userdebug' \
		-o "$WORK/image.raw"
else
	python3 "$BIN/mkbootimg.py" \
		--header_version 3 --os_version 17.0.0 --os_patch_level 2026-11 \
		--kernel "$IMAGE" --ramdisk "$WORK/ramdisk" \
		--cmdline 'androidboot.force_normal_boot=1 ignore_loglevel printk.devkmsg=on' \
		-o "$WORK/image.raw"
fi

SIZE=$(stat -c %s "$WORK/image.raw")
echo "raw boot image size: $SIZE bytes (partition pad: $PAD)"
if [ "$SIZE" -gt "$PAD" ]; then
	echo "error: boot image is larger than the $PAD-byte boot partition" >&2
	exit 1
fi
truncate -s "$PAD" "$WORK/image.raw"
mv -f "$WORK/image.raw" "$IMG"
ls -l "$IMG"
sha256sum "$IMG" | sed 's/^/sha256: /'
