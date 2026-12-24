#!/usr/bin/env bash
# Build all 30 Moto external modules against the kernel built by build-kernel.sh.
# .ko files are collected into modules/out-moto (override with KO_OUT=...).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
O=${O:-$ROOT/out/kernel}

exec "$ROOT/devon-build/build-moto-modules.sh" \
	"$ROOT" "$O" "$ROOT/modules" \
	ARCH=arm64 LLVM=1 -j"${JOBS:-$(nproc)}" "$@"
