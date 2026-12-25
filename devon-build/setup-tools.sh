#!/usr/bin/env bash
# Build/install the device-tree and boot-image tools devon 5.15 packaging
# needs, into ~/bin (no sudo). Idempotent: skips anything already built.
set -euo pipefail

BIN=${BIN:-$HOME/bin}
TOOLS=${TOOLS:-$HOME/tools}
mkdir -p "$BIN" "$TOOLS"
export PATH="$BIN:$PATH"

say() { echo "==> $*"; }

# 1) CLO/Android dtc fork: fdtoverlay, fdtoverlaymerge, fdtget, fdtput
#    These utils only need libfdt + gcc (no bison/flex).
if [ ! -x "$BIN/fdtoverlaymerge" ] || [ ! -x "$BIN/fdtoverlay" ] || \
   [ ! -x "$BIN/fdtget" ] || [ ! -x "$BIN/fdtput" ]; then
	if [ ! -d "$TOOLS/dtc" ]; then
		say "cloning android_external_dtc (has fdtoverlaymerge) -> $TOOLS/dtc"
		git clone --depth 1 -b lineage-23.0 \
			https://github.com/AxionAOSP/android_external_dtc.git "$TOOLS/dtc"
	fi
	say "building dtc userspace tools (fdtoverlay, fdtoverlaymerge, fdtget, fdtput)"
	make -C "$TOOLS/dtc" NO_PYTHON=1 NO_YAML=1 NO_VALGRIND=1 \
		EXTRA_CFLAGS="-Wno-error" \
		fdtoverlay fdtoverlaymerge fdtget fdtput
	for t in fdtoverlay fdtoverlaymerge fdtget fdtput; do
		[ -x "$TOOLS/dtc/$t" ] && cp -f "$TOOLS/dtc/$t" "$BIN/"
	done
fi

# 2) AOSP libufdt: ufdt_apply_overlay binary + mkdtboimg.py
if [ ! -x "$BIN/ufdt_apply_overlay" ] || [ ! -f "$BIN/mkdtboimg.py" ]; then
	if [ ! -d "$TOOLS/libufdt" ]; then
		say "cloning AOSP libufdt -> $TOOLS/libufdt"
		git clone --depth 1 -b lineage-24.0 \
			https://github.com/LineageOS/android_system_libufdt.git "$TOOLS/libufdt"
	fi
	if [ ! -x "$BIN/ufdt_apply_overlay" ]; then
		say "building ufdt_apply_overlay"
		gcc -O2 -Wno-unused-parameter -Wno-unused-variable \
			-o "$BIN/ufdt_apply_overlay" \
			-I "$TOOLS/libufdt/include" \
			-I "$TOOLS/libufdt/sysdeps/include" \
			-I "$TOOLS/libufdt/tests/src" \
			-I "$TOOLS/dtc/libfdt" \
			"$TOOLS/libufdt/tests/src/ufdt_overlay_test_app.c" \
			"$TOOLS/libufdt/tests/src/util.c" \
			"$TOOLS/libufdt"/ufdt_*.c \
			"$TOOLS/libufdt/sysdeps/libufdt_sysdeps_posix.c" \
			"$TOOLS/dtc"/libfdt/fdt*.c
	fi
	if [ ! -f "$BIN/mkdtboimg.py" ]; then
		if [ -f "$TOOLS/libufdt/utils/src/mkdtboimg.py" ]; then
			say "using mkdtboimg.py from the libufdt clone"
			cp -f "$TOOLS/libufdt/utils/src/mkdtboimg.py" "$BIN/"
		else
			say "fetching mkdtboimg.py"
			curl -fsSL --connect-timeout 10 --max-time 60 \
				"https://raw.githubusercontent.com/LineageOS/android_system_libufdt/lineage-24.0/utils/src/mkdtboimg.py" \
				-o "$BIN/mkdtboimg.py" \
				|| curl -fsSL --connect-timeout 10 --max-time 60 \
				"https://raw.githubusercontent.com/aosp-mirror/platform_system_libufdt/master/utils/src/mkdtboimg.py" \
				-o "$BIN/mkdtboimg.py"
		fi
	fi
fi

# 3) AOSP mkbootimg/unpack_bootimg (for later boot/vendor_boot repack)
if [ ! -d "$TOOLS/mkbootimg" ] || [ ! -f "$TOOLS/mkbootimg/mkbootimg.py" ]; then
	if [ -d "$TOOLS/mkbootimg" ]; then
		say "removing incomplete mkbootimg clone"
		rm -rf "$TOOLS/mkbootimg"
	fi
	say "cloning AOSP mkbootimg -> $TOOLS/mkbootimg"
	git clone --depth 1 -b lineage-23.0 \
		https://github.com/LineageOS/android_system_tools_mkbootimg.git "$TOOLS/mkbootimg"
fi
for f in mkbootimg.py unpack_bootimg.py mkbootimg_utils.py bootimg_utils.py dtb.py; do
	if [ -f "$TOOLS/mkbootimg/$f" ]; then
		cp -f "$TOOLS/mkbootimg/$f" "$BIN/"
	fi
done
# mkbootimg.py imports the gki package (generate_gki_certificate)
if [ -d "$TOOLS/mkbootimg/gki" ]; then
	rm -rf "$BIN/gki"
	cp -rf "$TOOLS/mkbootimg/gki" "$BIN/"
fi

chmod +x "$BIN"/*.py 2>/dev/null || true

echo
say "Installed into $BIN:"
for t in fdtoverlay fdtoverlaymerge fdtget fdtput ufdt_apply_overlay \
	 mkdtboimg.py mkbootimg.py unpack_bootimg.py; do
	if [ -e "$BIN/$t" ]; then echo "   $BIN/$t"; fi
done
echo
echo 'If you run scripts in new shells, prefix commands with:  export PATH="$HOME/bin:$PATH"'