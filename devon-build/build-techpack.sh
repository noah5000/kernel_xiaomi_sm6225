#!/usr/bin/env bash
# Build the devon 5.15 qcom/xiaomi techpack modules against out/kernel.
# Boot-critical modules in dependency order; providers are built first and
# every previously built Module.symvers is fed to consumers.
# Usage: ./devon-build/build-techpack.sh   (set JOBS=12 for speed)
#   EXTRA=1 also builds wlan/bt/datarmnet/dataipa (may need more fixes).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
export KERNEL_SRC="$ROOT"
O=${O:-$ROOT/out/kernel}
MODS=$ROOT/modules
Q=$MODS/qcom/opensource
X=$MODS/xiaomi/opensource
KO_OUT=${KO_OUT:-$MODS/out-tech}
JOBS=${JOBS:-$(nproc)}
mkdir -p "$KO_OUT"

MAKE=(make -C "$ROOT" O="$O" ARCH=arm64 LLVM=1 -j"$JOBS")

echo "=== techpack provider/consumer order (boot-critical set)"
ORDER=(
	"miev|$X/miev|"
	"mmrm-driver|$Q/mmrm-driver|MMRM_ROOT="
	"securemsm-kernel|$Q/securemsm-kernel|SSG_MODULE_ROOT="
	"display-drivers|$Q/display-drivers|DISPLAY_ROOT= CONFIG_DRM_MSM=m"
	"graphics-kernel|$Q/graphics-kernel|KGSL_PATH= MODNAME=msm_kgsl"
	"audio-kernel|$Q/audio-kernel|AUDIO_ROOT= MODNAME=audio_dlkm"
	"video-driver|$Q/video-driver|VIDEO_ROOT= MODNAME=msm_video"
	"camera-kernel|$Q/camera-kernel|CAMERA_KERNEL_ROOT= KERNEL_ROOT= MODNAME=camera"
)

EXTRA_SYMS=()
for entry in "${ORDER[@]}"; do
	IFS='|' read -r name dir vars <<<"$entry"
	if [ ! -d "$dir" ]; then
		echo "error: missing module directory $dir" >&2
		exit 1
	fi
	echo "=== techpack/$name"
	# build the var list: each VAR= expands to VAR="$dir" / VAR="$ROOT" for KERNEL_ROOT
	KB=()
	for v in $vars; do
		case "$v" in
		KERNEL_ROOT=) KB+=(KERNEL_ROOT="$ROOT") ;;
		CONFIG_*=*) KB+=("$v") ;;
		MODNAME=*)   KB+=("$v") ;;
		*=)          KB+=("${v%?}=$dir") ;;
		esac
	done
	"${MAKE[@]}" M="$dir" "${KB[@]}" \
		KBUILD_EXTRA_SYMBOLS="${EXTRA_SYMS[*]:-}" modules
	if [ -f "$dir/Module.symvers" ]; then
		EXTRA_SYMS+=("$dir/Module.symvers")
	fi
done

# WLAN/BT/network data-path modules (optional, EXTRA=1)
if [ "${EXTRA:-0}" = "1" ]; then
	echo "=== EXTRA set: building wlan/bt (not yet verified standalone)"
	# wlan platform first (provider for bt)
	"${MAKE[@]}" M="$Q/wlan/platform" \
		WLAN_ROOT="$Q/wlan/platform" MODNAME=wlan \
		KBUILD_EXTRA_SYMBOLS="${EXTRA_SYMS[*]:-}" modules || true
fi

echo "=== collecting .ko into $KO_OUT"
find "$MODS" -path "*/out-t*" -prune -o -name '*.ko' -print0 |
	while IFS= read -r -d '' k; do
		cp -f "$k" "$KO_OUT/$(basename "$k")"
	done
echo "collected $(find "$KO_OUT" -maxdepth 1 -name '*.ko' | wc -l) .ko files in $KO_OUT"
echo "symvers: ${EXTRA_SYMS[*]:-none}"