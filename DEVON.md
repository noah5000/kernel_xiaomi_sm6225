# Moto G32 (devon) — Linux 5.15 kernel port

This one repository contains everything needed for the Moto G32 (`devon`,
SM6225 "khaje") 5.15 port:

| Path | What |
|---|---|
| `./` (repo root) | Linux **5.15.227** kernel (`kernel_xiaomi_sm6225`, branch `lineage-23.2`) + devon changes |
| `devicetrees/` | Device trees & overlays (`kernel_xiaomi_sapphire-devicetrees`) + devon overlays; `devicetrees/build.sh` |
| `modules/` | Out-of-tree modules: `qcom/opensource/*`, `xiaomi/opensource/*`, and the 30 Moto modules in `moto/opensource/*` |
| `devon-build/` | Build scripts + full `BUILD.md` guide |
| `.devcontainer/` | Codespaces / VS Code devcontainer (installs the needed packages) |

## Build in GitHub Codespaces (or any Ubuntu 22.04 Linux)

Open this repo in a Codespace, wait for the devcontainer to finish installing
packages, then:

```bash
./devon-build/build-kernel.sh          # defconfig + Image + in-tree modules -> out/kernel
./devon-build/build-moto.sh            # 30 Moto modules -> modules/out-moto
```

Or run the raw commands yourself:

```bash
export ARCH=arm64
make O=$PWD/out/kernel LLVM=1 vendor/devon_defconfig
make O=$PWD/out/kernel LLVM=1 -j"$(nproc)" Image modules
```

The first real compile has not been run yet — expect ordinary 5.15 API errors
in the ported 4.19 drivers and fix them iteratively. Full details
(prerequisites, device trees, module build order, packaging, troubleshooting)
are in [`devon-build/BUILD.md`](devon-build/BUILD.md).
