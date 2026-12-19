#!/usr/bin/env bash
set -euo pipefail

# Builds Image.gz from wonderful-mobile/android_kernel_samsung_a23q using Docker (a23-kbuild).
# Usage: ./scripts/build_kernel.sh /path/to/android_kernel_samsung_a23q [out_dir]

KERNEL_DIR="${1:?Usage: $0 <path-to-android_kernel_samsung_a23q> [out_dir]}"
OUT_DIR="${2:-$(pwd)/out_kernel}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

mkdir -p "$OUT_DIR"

docker build -t a23-kbuild -f "$SCRIPT_DIR/Dockerfile.kbuild" "$SCRIPT_DIR"

docker run --rm \
  -v "$KERNEL_DIR:/src" \
  -v "$REPO_DIR:/repo:ro" \
  -v "$OUT_DIR:/out_export" \
  a23-kbuild bash -c '
set -e
mkdir -p /src/out
cp /repo/kernel/rsuntk_defconfig /src/out/.config
/repo/scripts/apply_linux_docker_config.sh /src/out/.config
make -C /src O=/src/out ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- \
  DTC_EXT=/usr/bin/dtc CONFIG_SECTION_MISMATCH_WARN_ONLY=y \
  CONFIG_BUILD_ARM64_DT_OVERLAY=y KCFLAGS=-w olddefconfig
make -j"$(nproc)" -C /src O=/src/out ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- \
  DTC_EXT=/usr/bin/dtc CONFIG_SECTION_MISMATCH_WARN_ONLY=y \
  CONFIG_BUILD_ARM64_DT_OVERLAY=y KCFLAGS=-w Image.gz
cp -f /src/out/arch/arm64/boot/Image.gz /out_export/Image.gz
ls -lh /out_export/Image.gz
'
