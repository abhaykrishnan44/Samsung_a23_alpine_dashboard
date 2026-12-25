# Samsung Galaxy A23 4G (`SM-A235F` / `a23q`) Alpine Linux Docker & Dashboard

Native Alpine Linux + Docker server running directly on a Samsung Galaxy A23 4G (`SM6225` Snapdragon 680 / Adreno 610, `4.19.157` kernel, `aarch64`) with a custom DRM framebuffer UI, authenticated web dashboard, 24×7 hardware charging bypass, Adreno 610 KGSL/Turnip GPU support, and OpenWrt USB-only LAN failover.

## Features
- **4-Page Web & DRM Framebuffer Dashboard (`src/a23_display.c`)**
  - **1 Wi-Fi**: Network scanner, dual-SSID saved auto-connect, USB NCM link status, and **Turn Off Wi-Fi (USB Mode)** / **Turn On Wi-Fi** failover control.
  - **2 Stats**: Battery health, sysfs bypass telemetry, CPU/RAM/storage (`/mnt/data` on `sda34`, `/mnt/cache`), all thermal sensors, NTP sync, and web dashboard password management.
  - **3 Docker**: Live container list, Start/Stop/Restart controls, pulled image list, and one-click image deletion.
  - **4 Containers**: Dedicated service cards (Home Assistant `:8123`, NetPulse `:3000`, etc.) with `192.168.1.5:<port>` open links, resource usage, Refresh, and image Update.
  - **Web Login**: SHA-256 cookie auth with unauthenticated **Open LAN Services** quick links on the login screen.
- **24×7 Battery Health Hardware Bypass**: Uses Qualcomm sysfs controls (`batt_slate_mode`, `batt_full_capacity`, `siop_level`) to hold charge safely in the 50–66% window while running 24×7 on USB power.
- **USB-Only LAN Mode (`192.168.1.5` over `usb0`)**: Disables `wlan0` while keeping the host and all Docker containers (`:80`, `:8123`, `:3000`, `:22`) reachable at `192.168.1.5` via `OpenWrt` L3 routing + proxy ARP + Docker NAT `SNAT`.
- **Adreno 610 GPU**: Kernel KGSL (`/dev/kgsl-3d0`) + Turnip Vulkan verification tools (`src/kgsl_test.c`, `src/vk_test.c`).

## Repository Layout
```
src/
  a23_display.c              # DRM + HTTP dashboard, Wi-Fi/USB failover, Docker & battery control
  a23_wlfw_bdf.c             # Qualcomm WLFW BDF loader daemon
  kgsl_test.c / vk_test.c    # Adreno 610 KGSL & Vulkan Turnip tests
scripts/
  build_squashfs.sh          # Builds Alpine Linux + Docker squashfs rootfs (alpine-docker.sqfs)
  build_initramfs.sh         # Builds full initramfs
  build_mini_initramfs.sh    # Builds lightweight initramfs mounting /mnt/cache/alpine-docker.sqfs
  pack_boot.py               # Packs Android boot.img from Image.gz + initramfs
  apply_linux_docker_config.sh
  Dockerfile.kbuild          # Kernel build container
kernel/
  rsuntk_defconfig           # Modified kernel defconfig (based on wonderful-mobile/android_kernel_samsung_a23q)
  device.config              # Extracted kernel config
openwrt/
  a23-usb-sync               # OpenWrt USB failover route + single-IP proxy ARP sync
  90-a23-usb                 # netifd hotplug hook
  a23-usb-watch              # procd service
  README.md                  # OpenWrt router setup guide
```

## Compiling `a23_display`
On an `aarch64` Alpine environment (or inside `alpine:3.20` on the device):
```sh
apk add --no-cache gcc musl-dev libdrm-dev linux-headers
gcc -O2 -Wall -Wextra -Werror -I/usr/include/libdrm src/a23_display.c -o a23_display -ldrm
```

For full end-to-end rebuild instructions starting from the upstream kernel (`wonderful-mobile/android_kernel_samsung_a23q`), see [AGENT.md](AGENT.md).
