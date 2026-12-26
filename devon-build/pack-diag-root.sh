#!/usr/bin/env bash
# Build a temporary stock-4.19 root ADB recovery image (RAM-only via fastboot
# boot) used to read the ramoops/pstore left behind by a failed 5.15 boot.
#
# It takes the stock Mist boot kernel (4.19), the stock Mist boot ramdisk, and
# patches the recovery init.rc so that:
#   - the recovery UI service is not started
#   - sys.usb.config=adb is set on boot, starting the root adbd service
#   - ro.debuggable=1 and ro.adb.secure=0 are set in prop.default
# The kernel command line additionally configures ramoops at the Motorola
# pstore region (0xaf000000, 0xbf800) matching the devon layout.
#
# Output: out/boot/diag-root-recovery.img (padded to 96 MiB)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN=${BIN:-$HOME/bin}
export PATH="$BIN:$PATH"
MIST=${MIST:-$ROOT/mist}
WORK=${WORK:-$ROOT/out/boot-diag}
PAD=${PAD:-100663296}
IMG=${IMG:-$ROOT/out/boot/diag-root-recovery.img}

BOOT_IMG=$MIST/boot.img
VENDOR_BOOT_IMG=$MIST/vendor_boot.img
RAMDISK_IN=$MIST/boot_unpacked/ramdisk

[ -f "$BOOT_IMG" ] || { echo "error: missing $BOOT_IMG" >&2; exit 1; }
[ -f "$RAMDISK_IN" ] || { echo "error: missing $RAMDISK_IN" >&2; exit 1; }
if [ ! -f "$MIST/vendor_boot_dtb.bin" ] && [ ! -f "$VENDOR_BOOT_IMG" ]; then
	echo "error: missing $VENDOR_BOOT_IMG (and $MIST/vendor_boot_dtb.bin)" >&2
	exit 1
fi
[ -f "$BIN/mkbootimg.py" ] || { echo "error: missing $BIN/mkbootimg.py; run ./devon-build/setup-tools.sh" >&2; exit 1; }
command -v python3 >/dev/null || { echo "error: python3 not found" >&2; exit 1; }
command -v cpio >/dev/null || { echo "error: cpio not found" >&2; exit 1; }

rm -rf "$WORK"
mkdir -p "$WORK/root" "$(dirname "$IMG")"

echo "=== extracting stock 4.19 kernel from $BOOT_IMG"
python3 - "$BOOT_IMG" "$WORK/kernel-4.19" <<'PY'
import struct, sys
src, dst = sys.argv[1], sys.argv[2]
b = open(src, 'rb').read()
assert b[:8] == b'ANDROID!', 'not an Android boot image'
ksize = struct.unpack_from('<I', b, 8)[0]
open(dst, 'wb').write(b[4096:4096 + ksize])
print(f'kernel_size={ksize}')
PY

if [ -f "$MIST/vendor_boot_dtb.bin" ]; then
	echo "=== using $MIST/vendor_boot_dtb.bin"
	cp -f "$MIST/vendor_boot_dtb.bin" "$WORK/vendor_boot_dtb.bin"
else
	echo "=== extracting 4.19 base DTB from $VENDOR_BOOT_IMG"
	python3 - "$VENDOR_BOOT_IMG" "$WORK/vendor_boot_dtb.bin" <<'PY'
import struct, sys
src, dst = sys.argv[1], sys.argv[2]
b = open(src, 'rb').read()
assert b[:8] == b'VNDRBOOT', 'not a vendor_boot image'
page = struct.unpack_from('<I', b, 12)[0]
vrsize = struct.unpack_from('<I', b, 24)[0]
dtbsize = struct.unpack_from('<I', b, 2100)[0]
dtboff = page + ((vrsize + page - 1) // page) * page
dtb = b[dtboff:dtboff + dtbsize]
assert dtb[:4] == b'\xd0\x0d\xfe\xed', 'bad DTB magic'
open(dst, 'wb').write(dtb)
print(f'dtb_off=0x{dtboff:x} dtb_size={dtbsize}')
PY
fi

echo "=== unpacking stock Mist boot ramdisk"
(
	cd "$WORK/root"
	umask 0
	gzip -dc "$RAMDISK_IN" | cpio -idmu --quiet --no-preserve-owner
)

echo "=== patching recovery ramdisk for root ADB"
python3 - "$WORK/root" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])

init = root / 'system/etc/init/hw/init.rc'
s = init.read_text()
old = ('service recovery /system/bin/recovery\n'
       '    socket recovery stream 422 system system\n')
new = ('service recovery /system/bin/recovery\n'
       '    disabled\n'
       '    socket recovery stream 422 system system\n')
if old not in s:
    raise SystemExit('error: recovery service block not found in init.rc')
s = s.replace(old, new, 1)

old = ('on boot\n'
       '    ifup lo\n'
       '    hostname localhost\n'
       '    domainname localdomain\n'
       '\n'
       '    class_start default\n'
       '    class_start hal\n')
new = ('on boot\n'
       '    ifup lo\n'
       '    hostname localhost\n'
       '    domainname localdomain\n'
       '\n'
       '    setprop sys.usb.config adb\n'
       '    class_start default\n'
       '    class_start hal\n')
if old not in s:
    raise SystemExit('error: on boot block not found in init.rc')
s = s.replace(old, new, 1)
init.write_text(s)

prop = root / 'prop.default'
p = prop.read_text()
p = p.replace('ro.debuggable=0', 'ro.debuggable=1')
p = p.replace('ro.force.debuggable=0', 'ro.force.debuggable=1')
p = p.replace('ro.adb.secure=1', 'ro.adb.secure=0')
if 'ro.adb.secure=' not in p:
    p += '\nro.adb.secure=0\n'
prop.write_text(p)
print('patched init.rc and prop.default')
PY

echo "=== packing diagnostic ramdisk"
(
	cd "$WORK/root"
	umask 0
	find . -print0 | LC_ALL=C sort -z |
		cpio --null -o -H newc --owner=0:0 --quiet | gzip -9 -n > "$WORK/ramdisk"
)
ls -l "$WORK/ramdisk"

echo "=== building v2 boot image (stock 4.19 kernel + root ADB ramdisk)"
rm -f "$WORK/image.raw" "$IMG"
CMDLINE='androidboot.console=ttyMSM0 androidboot.hardware=qcom androidboot.memcg=1 console=ttyMSM0,115200n8 earlycon=msm_geni_serial,0x4a90000 loop.max_part=7 lpm_levels.sleep_disabled=1 msm_rtb.filter=0x237 service_locator.enable=1 swiotlb=2048 buildvariant=userdebug ramoops.mem_address=0xaf000000 ramoops.mem_size=0xbf800 ramoops.record_size=0x3f800 ramoops.console_size=0x40000 ramoops.pmsg_size=0x40000 ramoops.dump_oops=1'
python3 "$BIN/mkbootimg.py" \
	--header_version 2 --pagesize 4096 \
	--base 0x00000000 --kernel_offset 0x00008000 \
	--ramdisk_offset 0x01000000 --tags_offset 0x00000100 \
	--dtb_offset 0x01f00000 \
	--os_version 17.0.0 --os_patch_level 2026-11 \
	--kernel "$WORK/kernel-4.19" --ramdisk "$WORK/ramdisk" \
	--dtb "$WORK/vendor_boot_dtb.bin" \
	--cmdline "$CMDLINE" \
	-o "$WORK/image.raw"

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
