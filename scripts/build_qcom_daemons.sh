#!/usr/bin/env bash
set -euo pipefail

# Builds a23_display, a23_wlfw_bdf, Qualcomm QRTR/PD-mapper/RMTFS/TQFTP daemons,
# and extracts libvulkan_freedreno.so inside an aarch64 alpine:3.20 container.
# Run with repo root mounted at /scratch:
#   docker run --rm --platform linux/arm64 -v "$PWD:/scratch" alpine:3.20 sh /scratch/scripts/build_qcom_daemons.sh

apk add --no-cache \
  build-base git meson ninja pkgconfig \
  libdrm-dev linux-headers xz-dev zlib-dev eudev-dev \
  mesa-vulkan-freedreno

mkdir -p /tmp/qcom_src /scratch/bin

# 1. a23_display & a23_wlfw_bdf
gcc -O2 -Wall -Wextra -Werror -I/usr/include/libdrm /scratch/src/a23_display.c -o /scratch/a23_display -ldrm
gcc -O2 -Wall -Wextra /scratch/src/a23_wlfw_bdf.c -o /scratch/bin/a23_wlfw_bdf

# 2. qrtr (libqrtr.so.1, qrtr-ns, qrtr-lookup)
git clone --depth=1 https://github.com/linux-msm/qrtr.git /tmp/qcom_src/qrtr
make -C /tmp/qcom_src/qrtr prefix=/usr
make -C /tmp/qcom_src/qrtr prefix=/usr install
cp -f /usr/bin/qrtr-ns /usr/bin/qrtr-lookup /scratch/
cp -L /usr/lib/libqrtr.so.1 /scratch/libqrtr.so.1
cp -L /usr/lib/liblzma.so.5 /scratch/liblzma.so.5

# 3. pd-mapper
git clone --depth=1 https://github.com/linux-msm/pd-mapper.git /tmp/qcom_src/pd-mapper
make -C /tmp/qcom_src/pd-mapper prefix=/usr
cp -f /tmp/qcom_src/pd-mapper/pd-mapper /scratch/pd-mapper

# 4. rmtfs
git clone --depth=1 https://github.com/linux-msm/rmtfs.git /tmp/qcom_src/rmtfs
make -C /tmp/qcom_src/rmtfs prefix=/usr
cp -f /tmp/qcom_src/rmtfs/rmtfs /scratch/bin/rmtfs

# 5. tqftpserv
git clone --depth=1 https://github.com/linux-msm/tqftpserv.git /tmp/qcom_src/tqftpserv
make -C /tmp/qcom_src/tqftpserv prefix=/usr
cp -f /tmp/qcom_src/tqftpserv/tqftpserv /scratch/bin/tqftpserv

# 6. Turnip Vulkan driver
cp -f /usr/lib/libvulkan_freedreno.so /scratch/turnip/libvulkan_freedreno.so
