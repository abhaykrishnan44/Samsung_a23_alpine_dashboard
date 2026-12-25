# AGENT.md — End-to-End Rebuild Guide from Upstream Kernel

This document is a technical blueprint for an AI agent or developer rebuilding the **Samsung Galaxy A23 4G (`SM-A235F` / `a23q`) Bare-Metal Alpine Linux + Docker Server** from scratch, starting from the upstream Android kernel:

- **Upstream Kernel**: `https://github.com/wonderful-mobile/android_kernel_samsung_a23q` (branch `wonderful-u9`, Linux `4.19.157`, `arm64` / `aarch64`)
- **Target Device**: Samsung Galaxy A23 4G (`SM-A235F` / `a23q`, Qualcomm Snapdragon 680 / `SM6225` `khaje`, Adreno 610, UFS storage)

---

## 1. Partition Map Used on Device

Do **not** repartition UFS. The system reuses stock Samsung partitions as follows:

| Partition | Label | Mount / Role | Notes |
|---|---|---|---|
| `/dev/sda25` | `BOOT` | `mini_boot.img` (max 96 MiB) | Kernel `Image.gz` + Stage-1 `mini_initramfs.cpio.gz` + DTB |
| `/dev/sda30` | `CACHE` | `/mnt/cache` (`ext4`) | Holds `alpine-docker.sqfs` (~53 MB) and small runtime flags (`wifi_saved.conf`, `wifi_disabled`, `last_lan_ip`) |
| `/dev/sda34` | `USERDATA` | `/mnt/data` (`ext4`) | Formatted `ext4`, mounted `rw,noatime,nodiratime,commit=60`; `/mnt/data/docker` bind-mounted to `/var/lib/docker`, `/mnt/data/homeassistant`, `/mnt/data/netpulse`, `/mnt/data/web_auth.conf` |
| `/dev/sda19` | `APNHLOS` / modem fw | `/vendor/firmware_mnt` (`vfat`, `ro`) | Stock modem/Wi-Fi/GPU firmware blobs (`firmware_class.path=/vendor/firmware_mnt/image`) |
| `/dev/sda24` | `MODEM` | `/vendor/firmware-modem` (`vfat`, `ro`) | Additional Qualcomm firmware images |
| `/dev/sda5` | `PERSIST` | `/mnt/vendor/persist` (`ext4`, `ro`) | Qualcomm `rfs/msm/mpss` calibration files copied to `/var/lib/tqftpserv` |
| `/dev/sda6` | `EFS` | `/tmp/efs` (temp `ro` mount at boot) | Reads `wifi/.mac.info` to generate `/run/wlan_mac.bin` |

---

## 2. Step 1 — Build the Linux Kernel (`Image.gz` + `dtb`)

> [!WARNING]
> **Case-Sensitive Filesystem Required for Kernel Source**: The Linux `netfilter` tree contains case-colliding filenames (`include/uapi/linux/netfilter/xt_MARK.h` vs `xt_mark.h`, `xt_CONNMARK.h`, `xt_DSCP.h`, etc.). On macOS, clone `android_kernel_samsung_a23q` onto a **case-sensitive APFS volume** (or inside a Linux/Docker container volume) to avoid `git status` dirty files or header collisions.

1. Clone the upstream kernel:
   ```sh
   git clone --depth=1 -b wonderful-u9 https://github.com/wonderful-mobile/android_kernel_samsung_a23q.git
   ```
2. Build the kernel using `scripts/build_kernel.sh` (which builds `a23-kbuild` from `scripts/Dockerfile.kbuild`, applies `kernel/rsuntk_defconfig` + `scripts/apply_linux_docker_config.sh`, and exports `Image.gz`):
   ```sh
   chmod +x scripts/build_kernel.sh
   ./scripts/build_kernel.sh /path/to/android_kernel_samsung_a23q ./out_kernel
   ```
   Key toolchain flags inside `a23-kbuild` (Ubuntu 22.04 `clang-12` + `lld-12` + `aarch64-linux-gnu-`):
   ```sh
   make -j$(nproc) -C /src O=/src/out ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- \
     DTC_EXT=/usr/bin/dtc CONFIG_SECTION_MISMATCH_WARN_ONLY=y \
     CONFIG_BUILD_ARM64_DT_OVERLAY=y KCFLAGS=-w Image.gz
   ```
   - **Important**: Do **not** pass `LLVM_IAS=1`; Qualcomm inline assembly requires the GNU `aarch64-linux-gnu-` assembler (`CROSS_COMPILE=aarch64-linux-gnu-`).
   - **Config changes applied by `scripts/apply_linux_docker_config.sh`**:
     - Enables `DEVTMPFS`, `DEVTMPFS_MOUNT`, `VT`, `VT_CONSOLE`, `UNIX98_PTYS`, `BINFMT_MISC`, `FANOTIFY`, `SQUASHFS` (`ZLIB`, `XZ`), `SECURITY_SELINUX_BOOTPARAM=y` (`0`).
     - Disables `ANDROID_PARANOID_NETWORK`, `SECURITY_DEFEX`, `DEFEX_KERNEL_ONLY`.
     - Enables Docker/containerd requirements: `SYSVIPC`, `POSIX_MQUEUE`, `NAMESPACES`, `CGROUPS` v1, `OVERLAY_FS`, `BLK_DEV_LOOP`, `BLK_DEV_DM`, `SECCOMP`, `BRIDGE`, `VETH`, `VXLAN`, `MACVLAN`, `IPVLAN`, `NF_TABLES`, `IP_NF_*`, `IP_VS`, and USB ConfigFS (`NCM`, `ECM`, `RNDIS`, `ACM`).
     - Sets `LOCALVERSION="-linux-docker"`, `DEFAULT_HOSTNAME="a23-linux"`, clears `CMDLINE`.
3. **Extract or Use Included Stock `dtb`**:
   - A verified stock Samsung A23 DTB is included at `boot/a23.dtb`.
   - If extracting fresh from your own device's stock `boot.img` (e.g., from Samsung firmware `AP_*.tar.md5` or via rooted `dd if=/dev/block/by-name/boot of=/sdcard/stock_boot.img`), unpack the Android `boot.img` v2 header to obtain `dtb`.

---

## 3. Step 2 — Userspace Binaries & Firmware Prerequisites

`scripts/build_qcom_daemons.sh` builds all `aarch64` Alpine musl userspace binaries and extracts the Turnip Vulkan driver (`libvulkan_freedreno.so`) automatically when run with the repo mounted at `/scratch`:

```sh
docker run --rm --platform linux/arm64 -v "$PWD:/scratch" alpine:3.20 sh /scratch/scripts/build_qcom_daemons.sh
```

This produces:
1. **`a23_display`** (`src/a23_display.c`) and **`bin/a23_wlfw_bdf`** (`src/a23_wlfw_bdf.c`).
2. **Qualcomm QRTR / Modem / Wi-Fi Userspace Daemons** (cloned & compiled from `linux-msm`): `qrtr-ns`, `qrtr-lookup`, `libqrtr.so.1`, `liblzma.so.5`, `pd-mapper`, `bin/tqftpserv`, `bin/rmtfs` (invoked read-only `-r -P -o /dev/disk/by-partlabel` so UFS modem EFS is never corrupted).
3. **Included Firmware & GPU Assets** (already in the repo):
   - `wifi_fw/`: `WCNSS_qcom_cfg.ini`, `bdwlan.bin`, `regdb.bin`
   - `gpu_fw/a630_sqe.fw`: Adreno 610/630 SQE microcode
   - `turnip/freedreno_icd.aarch64.json` + extracted `libvulkan_freedreno.so`
4. **SSH Access**:
   - Place your public key in `./authorized_keys` before running `build_mini_initramfs.sh` / `build_squashfs.sh` (excluded by `.gitignore`; never commit it). Default root password in build scripts is `linux`.

---

## 4. Step 3 — Build the Two-Stage Rootfs & Boot Image

Because the Android `BOOT` partition (`sda25`) is capped at **96 MiB**, the system uses a tiny Stage-1 initramfs inside `boot.img` that mounts the full Alpine + Docker squashfs from `/dev/sda30` (`/mnt/cache/alpine-docker.sqfs`):

1. **Build Stage-1 `mini_initramfs.cpio.gz`** (inside `aarch64` `alpine:3.20` container with `/scratch` mounted):
   ```sh
   sh scripts/build_mini_initramfs.sh
   ```
   What `/init` in Stage-1 does:
   - Mounts `proc`, `sysfs`, `devtmpfs`, `configfs`, `pstore`.
   - Enables USB data (`echo 1 > /sys/class/usb_notify/usb_control/usb_data_enabled`).
   - Configures USB ConfigFS gadget `g1` (`0x1d6b:0x0104`, `ncm.usb0` + `acm.gs0`) bound to UDC `4e00000.dwc3`.
   - Waits for `/dev/sda30`, mounts `/mnt/cache`, mounts `/mnt/cache/alpine-docker.sqfs` read-only at `/mnt/lower`, creates a `3G` `tmpfs` `/mnt/rw`, combines them with `overlayfs` at `/mnt/newroot`, moves `/dev`, `/proc`, `/sys`, `/mnt/cache`, and `exec`s `busybox switch_root /mnt/newroot /etc/init.d/stage2_init` (must be `switch_root`, **not** `chroot`, or `runc` `docker exec` and container `HEALTHCHECK`s fail with `open /proc/self/fd: no such file or directory`).
   - If `/mnt/cache/.skip_sqfs` exists or the squashfs mount fails, drops cleanly into a rescue shell with `dropbear` SSH on `usb0` (`10.42.0.2`).

2. **Build Stage-2 `alpine-docker.sqfs`**:
   ```sh
   sh scripts/build_squashfs.sh
   ```
   What `/etc/init.d/rc.boot` in Stage-2 does:
   - Sets timezone (`Asia/Kolkata`), enables `ip_forward` + `route_localnet`, mounts `binfmt_misc` and `cgroups` v1 (`cpu,cpuacct`, `net_cls,net_prio`, `blkio`, `cpuset`, `devices`, `freezer`, `memory`, `perf_event`, `pids`, `schedtune`).
   - Starts `/usr/bin/a23_display` immediately to take over DRM/KMS and clear the bootloader splash.
   - Mounts stock firmware partitions read-only (`sda19`, `sda24`, `sda5`), reads Wi-Fi MAC from `sda6`, starts `qrtr-ns`, `pd-mapper`, `tqftpserv`, `rmtfs`, enables `/dev/ipa`, starts `a23_wlfw_bdf`, holds `/dev/subsys_modem` open, and brings up `wlan0` (unless `/mnt/cache/wifi_disabled` is present).
   - Brings up `usb0` at `10.42.0.2/24` with `udhcpd` (`10.42.0.10–50`), starts `sshd` and `ntpd`.
   - Mounts `/dev/sda34` (`userdata`) at `/mnt/data` (`noatime,nodiratime,commit=60`) and bind-mounts `/mnt/data/docker` -> `/var/lib/docker`, then starts `containerd` and `dockerd` (`overlay2`, `json-file` logs capped at `1m` x `2`).

3. **Pack `mini_boot.img`**:
   ```sh
   python3 scripts/pack_boot.py Image.gz mini_initramfs.cpio.gz a23.dtb mini_boot.img
   ```
   Boot command line embedded by `pack_boot.py`:
   ```
   console=tty0 androidboot.hardware=qcom androidboot.memcg=1 lpm_levels.sleep_disabled=1 msm_rtb.filter=0x237 service_locator.enable=1 androidboot.usbcontroller=4e00000.dwc3 swiotlb=2048 loop.max_part=7 firmware_class.path=/vendor/firmware_mnt/image printk.devkmsg=on selinux=0 rdinit=/init
   ```

---

## 5. Step 4 — Flash & Provision the Phone

1. **Prerequisites**: Unlock the bootloader (`OEM Unlock` + Download Mode long-press Vol Up) and ensure `vbmeta` verification is disabled (standard unlocked Samsung setup).
2. **Enter Download Mode**: Power off, hold **Vol Up + Vol Down**, and plug in the USB cable (press Vol Up once to confirm Download Mode).
3. **Flash `mini_boot.img` with Heimdall** (using `heimdall` built from source on macOS/Linux, or Odin on Windows with `.tar` packaging):
   ```sh
   heimdall print-pit --no-reboot   # optional: verify BOOT partition exists
   heimdall flash --BOOT mini_boot.img
   ```
   - **Critical Samsung Bootloader Constraints**:
     - `scripts/pack_boot.py` appends the `SEANDROIDENFORCE` trailer at the end of `mini_boot.img`. Without it, the Samsung Qualcomm bootloader halts on boot.
     - Keep `mini_initramfs.cpio.gz` small (~3 MB -> ~23.5 MB `mini_boot.img`). Packing a ~66 MB full ramdisk directly into `boot.img` exceeds Samsung's bootloader ramdisk limit even though `sda25` is 96 MiB.
4. **Provision `/mnt/cache` and `/mnt/data`**:
   - On first boot, Stage-1 starts `dropbear` SSH on `usb0` (`10.42.0.2`). Connect via `ssh root@10.42.0.2` (password `linux` or your `authorized_keys`).
   - Copy `alpine-docker.sqfs` to `/mnt/cache/alpine-docker.sqfs` (`/dev/sda30`).
   - Format `/dev/sda34` (`userdata`) as `ext4` **once** if it still contains Android FBE/userdata:
     ```sh
     mkfs.ext4 -F -L userdata /dev/sda34
     ```
   - Reboot (`reboot`). The phone boots into full Stage-2 Alpine + Docker + `a23_display` (`http://10.42.0.2` or Wi-Fi LAN IP).
5. **Deploy Containers onto `/mnt/data`**:
   - `homeassistant` (`ghcr.io/home-assistant/home-assistant:stable`, `:8123`, config `/mnt/data/homeassistant`)
   - `netpulse` (ARM64 image with `--no-healthcheck`, `:3000`, data `/mnt/data/netpulse`)

---

## 6. Architecture Notes & Pitfalls Solved

### A. 24×7 Hardware Charging Bypass (50–66%)
`a23_display.c` regulates battery health via Samsung/Qualcomm sysfs nodes:
- Above `66%` (`CHG_LIMIT_MAX`): enables hardware bypass / drain trim (`batt_slate_mode` / `batt_full_capacity` / `siop_level`).
- Between `51%` and `66%`: holds **`Not charging` (0 mA hardware bypass)** on USB power so the battery is not trickle-charged at 100%.
- At `<= 50%` (`CHG_LIMIT_MIN`): resumes slow charging (`siop_level=50`) back up to `66%`.

### B. Wi-Fi Off / USB-Only LAN Failover (`192.168.1.5` over `usb0`)
Connecting the phone's USB-C port (via a **USB data cable**, not charge-only) to an OpenWrt router (`192.168.1.3`) allows turning Wi-Fi off while keeping `192.168.1.5` (`:80`, `:8123`, `:3000`, `:22`) reachable from the entire LAN:
1. OpenWrt setup is documented in `openwrt/README.md` (`kmod-usb-net-cdc-ncm`, `ip-full`, `iputils-arping`, `usbnet` `10.42.0.1/24`, `dhcp.usbnet.ignore=1`).
2. `openwrt/a23-usb-sync` polls `http://10.42.0.2/api/usb_mode` every 2s via `a23-usb-watch`. Only when `"failover":1` is reported, OpenWrt installs `192.168.1.5/32 via 10.42.0.2 dev usb0` + `ip neigh replace proxy 192.168.1.5 dev br-lan` + gratuitous ARP (`arping`).
3. On the phone, `apply_usb_failover()` binds `192.168.1.5/32` to `lo`, routes `192.168.1.0/24` & `default` via `10.42.0.1 dev usb0 src 192.168.1.5`, **and** inserts an `iptables` `SNAT` rule (`-s 172.16.0.0/12 ! -d 10.42.0.0/24 -o usb0 -j SNAT --to-source 192.168.1.5`) because Docker bridge containers (`172.17.0.x`) would otherwise MASQUERADE as `10.42.0.2`, which LAN hosts cannot route back to without NAT on the dumb AP.
4. Safety guard: `set_wifi_radio(0)` refuses to turn off Wi-Fi if `usb0` `carrier == 0` or `10.42.0.1` does not reply to ICMP; on boot, if `/mnt/cache/wifi_disabled` exists but USB is absent after 6 checks, Wi-Fi auto-restores.
5. **Router Power-Cycle Recovery (`dwc3-msm` DRD Reset)**: `soft_connect` alone does **not** reset `dwc3-msm`'s `DRD_STATE_IDLE` / `B_SESS_VLD` state after real VBUS loss. `a23_display` tracks `/sys/class/power_supply/usb/online` (`1 → 0 → 1`) and cycles `/sys/devices/platform/soc/4e00000.ssusb/mode` (`none` → 600ms → `peripheral`), escalating every second attempt to a full `g1/UDC` unbind/rebind + `usb0` IP restore (`10.42.0.2/24`). Retries every 15s while `usb_online == 1 && !usb_carrier` (and every 60s when `wifi_disabled == 1 && !usb_online` in case `muic` stalls at `0`).

### C. Updating `a23_display` Without Reflashing `boot.img`
Compile `a23_display` inside a temporary `alpine:3.20` container on the phone, unpack `/mnt/cache/alpine-docker.sqfs` with `squashfs-tools`, replace `/usr/bin/a23_display`, repack with `mksquashfs ... -comp xz -b 262144 -noappend`, overwrite `/mnt/cache/alpine-docker.sqfs`, and restart `a23_display --start-off`.
