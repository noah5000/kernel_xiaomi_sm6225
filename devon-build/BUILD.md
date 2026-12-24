# Moto G32 (devon) — Linux 5.15 build guide

Everything here is meant to be run on **Linux x86_64** (native, VM or WSL2).
The Windows workspace (`F:\kernel-port\`) cannot compile this tree (no git,
clang, make or python there); it is only where the sources and static checks
live. No build has been run yet, so treat the first run as a bring-up: expect
compile/modpost/dtc errors and fix them iteratively.

## 0. Trees (this repository)

Everything is in one repo/one branch (`lineage-23.2`):

| Path | What |
|---|---|
| `./` (repo root) | Kernel **5.15.227** (`kernel_xiaomi_sm6225`) + devon patches (`arch/arm64/configs/vendor/devon_defconfig`, `drivers/soc/qcom/Kconfig`, DT binding headers) |
| `devicetrees/` | Device trees (`kernel_xiaomi_sapphire-devicetrees`) + devon overlays; `devicetrees/build.sh` |
| `modules/` | Out-of-tree modules: `qcom/opensource/*`, `xiaomi/opensource/*`, `moto/opensource/*` |
| `devon-build/` | This guide + helper scripts (`build-kernel.sh`, `build-moto.sh`, `build-moto-modules.sh`) |

### 0.1 Getting the code (GitHub Codespaces or Linux)

The single repo with everything is
`https://github.com/noah5000/kernel_xiaomi_sm6225` branch `lineage-23.2`.

- **Codespaces**: open `noah5000/kernel_xiaomi_sm6225` → *Code* → *Codespaces*
  → *Create codespace on lineage-23.2*. The `.devcontainer/` config installs
  the toolchain automatically. Then run `./devon-build/build-kernel.sh`.
- **Your own Linux machine**:

```bash
sudo apt update
sudo apt install -y git build-essential clang lld llvm bc bison flex \
    libssl-dev libelf-dev python3 zip unzip cpio rsync device-tree-compiler

git clone -b lineage-23.2 https://github.com/noah5000/kernel_xiaomi_sm6225.git devon
cd devon
./devon-build/build-kernel.sh
```

The separate forks `kernel_xiaomi_sapphire-devicetrees` and
`kernel_xiaomi_sapphire-modules` still exist, but `devicetrees/` and `modules/`
in this repo are copies of them.

## 1. Prerequisites (Linux)

- `bash`, GNU `make`, `python3`, `gcc` (host), `bc`, `bison`, `flex`,
  `libssl-dev`, `libelf-dev`, `zip`, `unzip`, `cpio`, `rsync`.
- **Clang/LLVM for arm64**: an Android/LineageOS prebuilt clang (the same
  `clang-r*` prebuilt LineageOS 23.2 uses for 5.15 kernels) with `ld.lld`,
  `llvm-ar`, `llvm-nm`, `llvm-objcopy`, `llvm-objdump`, `llvm-strip` on PATH.
  (`LLVM=1` makes kbuild use them; add `CROSS_COMPILE=aarch64-linux-gnu-` only
  if you rely on GNU binutils.)
- **Device-tree tools** (Qualcomm/AOSP forks, not plain distro `dtc`):
  - CLO dtc fork (`kernel.build.lnx.1.0.r10-rel`): `dtc`, `fdtoverlay`,
    `fdtoverlaymerge`, `fdtget`, `fdtput` — `fdtoverlaymerge` is not upstream.
  - `ufdt_apply_overlay` built from `platform/system/libufdt` (see comment at
    the top of `devicetrees/build.sh`).
  - `mkdtboimg.py` from AOSP `system/libufdt/utils/src`.

## 2. Kernel (vmlinux / Image + in-tree modules)

The only kernel-source change beyond `devon_defconfig` is:

- `drivers/soc/qcom/Kconfig`: `config QCOM_PANEL_EVENT_NOTIFIER` now has
  `select DRM_PANEL`, so `drm_panel.o` (`of_drm_find_panel()`) and
  `panel_event_notifier.o` are built into vmlinux when
  `CONFIG_QCOM_PANEL_EVENT_NOTIFIER=y`. The hidden `CONFIG_DRM_PANEL` cannot be
  set from `devon_defconfig` directly; do not remove the `select`.

```bash
cd /path/to/devon
export ARCH=arm64
K=.
O=$PWD/out/kernel
mkdir -p "$O"

make -C "$K" O="$O" LLVM=1 vendor/devon_defconfig
make -C "$K" O="$O" LLVM=1 -j"$(nproc)" Image modules
```

Sanity-check the config/output before going further:

```bash
grep -E 'CONFIG_QCOM_PANEL_EVENT_NOTIFIER|CONFIG_DRM=|CONFIG_DRM_PANEL' "$O/.config"
grep -w 'CONFIG_DRM_PANEL' "$O/include/generated/autoconf.h"   # must be present
grep -E '\b(of_drm_find_panel|panel_event_notifier_register)\b' "$O/Module.symvers"
```

Notes on `devon_defconfig` (`./arch/arm64/configs/vendor/`):

- Derived from `sapphire_defconfig`, cleaned of duplicates. Moto drivers are
  **out-of-tree modules**, not Kconfig symbols, so do not try to enable
  `CONFIG_MMI_CHARGER` / `CONFIG_AW9610X_SAR` / `CONFIG_INPUT_TOUCHSCREEN_MMI`
  / etc. in defconfig — 4.19-only names are silently ignored by Kconfig.
- `CONFIG_QCOM_PANEL_EVENT_NOTIFIER=y` (built-in) is required by the ported
  touch/FPS drivers (they call `panel_event_notifier_register()` via
  `of_drm_find_panel()`).
- `CONFIG_NFC=y`, `CONFIG_TYPEC=y/TCPM/TCPCI/UCSI`, `CONFIG_DRM=y`,
  `CONFIG_BACKLIGHT_CLASS_DEVICE=y` come from the sapphire base.
- `CONFIG_QCOM_FSA4480_I2C` is not set (devon has no FSA4480).

## 3. Device trees (`dtb.img` and `dtbo.img`)

`devicetrees/build.sh` compiles every base DTS + techpack base overlay and
emits:

- `out/dtb.img` — concatenated base DTBs for the vendor_boot `dtb` section
  (`khaje.dtb` merged with video/camera/wlan/audio/gpu/display/bt base overlays,
  emitted for msm-id 518 and 586, plus the reference SKU DTBs).
- `out/dtbo.img` — stock reference entries **plus three appended devon entries**
  (`devon-evt`, `devon-dvt2`, `devon-pvt`), each produced with
  `fdtoverlaymerge(kernel board overlay, camera overlay, audio overlay,
  variant display overlay)`.

```bash
cd devicetrees
KERNEL_DIR=.. \
QDTC=/path/to/dtc-fork/bin \
FDTOVERLAY=/path/to/fdtoverlay UFDT_APPLY_OVERLAY=/path/to/ufdt_apply_overlay \
FDTOVERLAYMERGE=/path/to/fdtoverlaymerge FDTGET=/path/to/fdtget FDTPUT=/path/to/fdtput \
MKDTBOIMG=/path/to/mkdtboimg.py \
./build.sh
```

- devon `msm-id` is `<518 0x10000>`; board-ids are EVT `0xA000`,
  DVT2 `0xB200`, PVT `0xC000` (`qcom/devon-{evt,dvt2,pvt}-overlay.dts`).
- `scripts/check-devon4.mjs` (run with `node`, Windows or Linux) recursively
  resolves every `&label` of all devon overlays (including included `.dtsi`)
  against the merged base DTB compile units; it should print
  `total missing refs: 0`. It does not replace a real `dtc` run.
- Known static-check caveats: a `dtc` warning/error on duplicate node names
  when overlays override base pinctrl nodes (`cam_sensor_*` under `&tlmm`,
  audio macros, SDE nodes) is the normal overlay pattern (same as sapphire);
  only real compilation will tell if any override has a mismatch.

## 4. External modules

All out-of-tree modules build the standard kbuild way:
`make -C <kernel-src> O=<kernel-out> M=<module-dir> ... modules`.
A module's `Module.symvers` is written into its own directory; consumers need
the providers' `Module.symvers` in `KBUILD_EXTRA_SYMBOLS`.

### 4.1 Moto modules (30 modules, `modules/moto/opensource/`)

Each Moto `Kbuild` already contains:

```make
KBUILD_EXTRA_SYMBOLS += $(wildcard $(abspath $(MOTO_SRC)/../<provider>/Module.symvers))
```

`scripts/Makefile.modpost` re-includes the module's `Kbuild` when running
modpost, so this works for both `make -C <kernel> M=<dir> modules` and the
wrapper `Makefile` (`make -C <dir>` with `KERNEL_SRC=...`). The wrapper
`Makefile` also passes the same symvers via `KBUILD_OPTIONS`. **Build order is
therefore the only requirement**; the helper does that:

```bash
devon-build/build-moto-modules.sh . out/kernel modules \
    ARCH=arm64 LLVM=1 CC=clang -j"$(nproc)"
# .ko files are collected into modules/out-moto/
```

Provider → consumer order (from `notes-moto-deps.txt`):

```
sensors_class, mmi_annotate          (no Moto deps)
mmi_info            -> needs mmi_annotate
mmi_charger         -> needs mmi_info
mmi_discrete_charger-> needs mmi_charger
mmi_tcpc            -> needs mmi_charger, mmi_discrete_charger
rt9471_chg_mmi      -> needs mmi_charger, mmi_discrete_charger, mmi_tcpc
sgm4154x_chg_mmi    -> needs mmi_charger, mmi_discrete_charger
st21nfc             -> needs mmi_info
aw9610x             -> needs sensors_class
touchscreen_mmi     -> needs sensors_class   (unused on devon; see below)
focaltech_0flash_v2_mmi / ili9882_mmi / nova_0flash_mmi -> needs sensors_class
all others          (aw99703, lm3697, ets_bix_mmi, fpc1020_mmi, mmi_nfc_clk,
                     cw2217b_fg_mmi, sm5602_fg_mmi, bq2597x_mmi_iio,
                     ldo_vibrator_mmi, regulator_vibrator_mmi, mmi_sys_temp,
                     moto_f_diag, moto_f_usbnet, moto_f_mass_storage,
                     moto_mmap_fault, indicator_pwm)
```

Notes:

- Every module's `Kbuild` gets `-I$(MOTO_INC)` pointing at
  `modules/moto/include` (24+ Moto headers, incl. the inline stubs in
  `linux/panel_notifier.h` and the `linux/msm_drm_notify.h` shim).
- `touchscreen_mmi` is not used on devon (4.19 devon builds do not set
  `CONFIG_INPUT_TOUCHSCREEN_MMI`; the three touch drivers are standalone).
  It is kept in the tree for completeness; if it fails to compile, skip it in
  the order list — nothing else depends on it with devon's flags.
- `focaltech_0flash_v2_mmi`, `ili9882_mmi`, `nova_0flash_mmi` use the native
  5.15 `panel_event_notifier` API (`DRM_PANEL_EVENT_BLANK` with
  `early_trigger=true` → suspend, `DRM_PANEL_EVENT_UNBLANK` with
  `early_trigger=false` → resume). Probe returns `-EPROBE_DEFER` until the DSI
  panel exists.
- `fpc1020_mmi` is built with `-DSUPPORT_PIN_CTRL` (devon 4.19 used it; the
  devon FPS DT node has the pinctrl states).
- `devon_defconfig` does not need any `CONFIG_*` for these modules; they are
  Kconfig-free out-of-tree modules. Module-level feature flags come from each
  `Kbuild` (`ccflags-y += -D...`).

### 4.2 QCOM / Xiaomi modules (`modules/qcom`, `xiaomi`)

These are the sapphire techpack modules (`display-drivers`, `audio-kernel`,
`camera-kernel`, `video-driver`, `graphics-kernel`, `mmrm-driver`,
`securemsm-kernel`, `wlan/platform`, `wlan/qcacld-3.0`, `bt-kernel`,
`datarmnet`, `dataipa`, `xiaomi/opensource/*` ...). They were adapted for the
LineageOS inline build (`TARGET_KERNEL_EXT_MODULES`) with the sapphire module
output layout, so their wrapper `Makefile`s contain e.g.:

```
KBUILD_OPTIONS += KBUILD_EXTRA_SYMBOLS="$(OUT_DIR)/../sapphire-modules/qcom/opensource/mmrm-driver/Module.symvers ..."
```

For a standalone build (not inside a Lineage device tree) use the module's
`Kbuild` directly and pass the required variables, e.g.:

```bash
make -C . O=out/kernel M=$PWD/modules/qcom/opensource/display-drivers \
    ARCH=arm64 LLVM=1 CONFIG_DRM_MSM=m \
    DISPLAY_ROOT=$PWD/modules/qcom/opensource/display-drivers modules

make -C . O=out/kernel M=$PWD/modules/qcom/opensource/audio-kernel \
    ARCH=arm64 LLVM=1 AUDIO_ROOT=$PWD/modules/qcom/opensource/audio-kernel \
    MODNAME=audio_dlkm modules
```

(Other roots/vars follow the same pattern: `CAMERA_KERNEL_ROOT`,
`MMRM_ROOT`, `VIDEO_ROOT`, `KERNEL_ROOT`, ... — see each `Kbuild`/`Makefile`.
Provider `Module.symvers` such as `mmrm-driver`, `securemsm-kernel`, `miev`
must be passed via `KBUILD_EXTRA_SYMBOLS` or built first.)

The display techpack carries the devon backlight patch
(`DSI_BACKLIGHT_I2C` / `DSI_BACKLIGHT_DUMMY` in `msm/dsi/dsi_panel.{c,h}`,
which DEVON panels use for `aw99703-bl@36` / `lm3697@37`).

The cleanest way to get the full Android stack later is to plug these trees
into a LineageOS 23.2 device tree using the same inline kernel/module build
flow the sapphire stack came from; the standalone commands above are for the
first kernel/module bring-up.

## 5. Packaging and flashing (first boot)

Not yet automated/tested; verify against the existing devon LineageOS device
tree before flashing:

1. **Kernel**: `boot.img` kernel = `out/kernel/arch/arm64/boot/Image`
   (or `Image.gz`/`Image.lz4` depending on the boot header). Reuse the known
   good ramdisk/header tooling (mkgki/mkbootimg or the device tree's
   `BOARD_KERNEL_*` settings).
2. **DTB**: `devicetrees/out/dtb.img` goes into the **vendor_boot** image
   `dtb` section (or appended per the devon vendor_boot header version).
3. **DTBO**: `devicetrees/out/dtbo.img` → `dtbo` partition
   (`fastboot flash dtbo dtbo.img`). The devon entries are the last three of
   the image; bootloader selects by `msm-id`/`board-id`.
4. **Modules**: in-tree `=m` modules + qcom/xiaomi DLKMs + the 30 Moto modules
   must be packaged where devon's Android userspace loads them from (4.19-era
   devon uses a vendor_boot v3-style ramdisk rather than vendor_dlkm — confirm
   the exact module path and `modules.load`/`modules.dep` for the ROM you
   flash). Minimum for first boot attempt: display-drivers, audio-kernel,
   graphics-kernel, video-driver, camera-kernel + Moto touch/FPS/regulators/
   charger/NFC/SAR modules.
5. **First debug**: keep a stock boot/dtbo/vendor_boot backup (`fastboot
   dump` or ROM zip) and be ready to read `pstore`/`ramoops`
   (devon-sm6225.dtsi has the ramoops region) or serial/UART logs. The DTS
   already includes the 4.19 devon debug paths.

## 6. First-build expectations / troubleshooting

- **`WARNING: Symbol version dump ".../Module.symvers" is missing`** → a
  provider module has not been built yet, or the provider name/path in the
  consumer's `Kbuild` is wrong. Build providers first (section 4.1 order).
- **`undefined!` at modpost for Moto symbols** → same cause; check
  `KBUILD_EXTRA_SYMBOLS` resolved (the `wildcard` returns empty if the file
  does not exist).
- **`of_drm_find_panel` undefined when building a touch/FPS module** → the
  kernel was built without `CONFIG_QCOM_PANEL_EVENT_NOTIFIER=y` (and the
  `select DRM_PANEL` in `drivers/soc/qcom/Kconfig`), so `drm_panel.o` is not
  in vmlinux. Check `$O/Module.symvers` as shown in section 2.
- **`-EPROBE_DEFER` from touch/FPS probe** → expected until the DSI panel is
  registered by display-drivers; if it loops forever, the display techpack or
  its panel DTS is not loading.
- **DTC `Label or path ... not found`** → a referenced label is missing from
  the base DTB compile units; run `node scripts/check-devon4.mjs`.
- **`fdtoverlaymerge` failure on a devon dtbo** → inspect with the same merge
  command from `build.sh` without `>/dev/null 2>&1` to see the real error.
- No real compile has happened yet: the first Linux run will surface ordinary
  5.15 API/typing problems in the ported 4.19 drivers and techpack patches;
  fix them in place and re-run.

## 7. Static checks available on Windows

```powershell
node F:\kernel-port\scripts\check-devon4.mjs     # DTS overlay ref check (0 missing expected)
node F:\kernel-port\scripts\scan-moto-deps.mjs   # module dependency scan
```
