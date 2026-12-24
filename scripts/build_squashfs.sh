#!/usr/bin/env bash
set -euo pipefail

OUT_SQFS="/scratch/alpine-docker.sqfs"
ROOTFS="/tmp/sqfs_rootfs"
rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"

mkdir -p "$ROOTFS/etc/apk"
cp /etc/apk/repositories "$ROOTFS/etc/apk/repositories"
cp -a /etc/apk/keys "$ROOTFS/etc/apk/keys"

apk --root "$ROOTFS" --initdb --no-cache add \
  alpine-baselayout \
  alpine-release \
  busybox \
  busybox-extras \
  docker-engine \
  docker-cli \
  containerd \
  runc \
  iptables \
  ip6tables \
  e2fsprogs \
  losetup \
  mount \
  umount \
  findmnt \
  lsblk \
  blkid \
  iproute2 \
  wpa_supplicant \
  iw \
  libdrm \
  vulkan-loader \
  expat \
  openssh-server \
  openssh-client \
  bash \
  curl \
  ca-certificates \
  nano \
  procps \
  tini \
  tzdata

mkdir -p /tmp/zi_keep/Asia /tmp/zi_keep/Etc
cp -a "$ROOTFS/usr/share/zoneinfo/Asia/Kolkata" /tmp/zi_keep/Asia/
[ -e "$ROOTFS/usr/share/zoneinfo/UTC" ] && cp -a "$ROOTFS/usr/share/zoneinfo/UTC" /tmp/zi_keep/
[ -e "$ROOTFS/usr/share/zoneinfo/Etc/UTC" ] && cp -a "$ROOTFS/usr/share/zoneinfo/Etc/UTC" /tmp/zi_keep/Etc/
rm -rf "$ROOTFS/usr/share/zoneinfo/"*
cp -a /tmp/zi_keep/* "$ROOTFS/usr/share/zoneinfo/"
rm -rf /tmp/zi_keep

cp "$ROOTFS/usr/share/zoneinfo/Asia/Kolkata" "$ROOTFS/etc/localtime"
echo "Asia/Kolkata" > "$ROOTFS/etc/timezone"
echo "IST-5:30" > "$ROOTFS/etc/TZ"
echo "export TZ=Asia/Kolkata" > "$ROOTFS/etc/profile"

rm -rf "$ROOTFS/var/cache/apk/"* "$ROOTFS/usr/share/doc/"* "$ROOTFS/usr/share/man/"*

echo "a23-linux" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1 localhost a23-linux
::1 localhost a23-linux
EOF
cat > "$ROOTFS/etc/resolv.conf" <<'EOF'
nameserver 1.1.1.1
nameserver 8.8.8.8
EOF
cat > "$ROOTFS/etc/shells" <<'EOF'
/bin/sh
/bin/ash
/bin/bash
EOF

echo "root:linux" | chroot "$ROOTFS" /bin/busybox chpasswd
mkdir -p "$ROOTFS/root/.ssh" "$ROOTFS/var/lib/misc" "$ROOTFS/var/log" "$ROOTFS/mnt/cache"
chmod 700 "$ROOTFS/root" "$ROOTFS/root/.ssh"
if [ -f /scratch/authorized_keys ]; then
  cp /scratch/authorized_keys "$ROOTFS/root/.ssh/authorized_keys"
  chmod 600 "$ROOTFS/root/.ssh/authorized_keys"
fi
chown -R 0:0 "$ROOTFS/root"

chroot "$ROOTFS" /usr/bin/ssh-keygen -A
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' "$ROOTFS/etc/ssh/sshd_config"
sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication yes/' "$ROOTFS/etc/ssh/sshd_config"

mkdir -p "$ROOTFS/etc/docker"
cat > "$ROOTFS/etc/docker/daemon.json" <<'EOF'
{
  "storage-driver": "overlay2",
  "iptables": true,
  "ip-forward": true,
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "1m",
    "max-file": "2"
  }
}
EOF

touch "$ROOTFS/var/lib/misc/udhcpd.leases"
cat > "$ROOTFS/etc/udhcpd.conf" <<'EOF'
start 10.42.0.10
end 10.42.0.50
interface usb0
lease_file /var/lib/misc/udhcpd.leases
option subnet 255.255.255.0
option lease 86400
EOF

mkdir -p "$ROOTFS/vendor/firmware/wlan/qca_cld" "$ROOTFS/vendor/firmware_mnt" "$ROOTFS/vendor/firmware-modem" "$ROOTFS/mnt/vendor/persist" "$ROOTFS/lib/firmware"
if [ -d /scratch/wifi_fw ]; then
  cp /scratch/wifi_fw/WCNSS_qcom_cfg.ini /scratch/wifi_fw/bdwlan.bin /scratch/wifi_fw/regdb.bin "$ROOTFS/vendor/firmware/wlan/qca_cld/"
  ln -sf /run/wlan_mac.bin "$ROOTFS/vendor/firmware/wlan/qca_cld/wlan_mac.bin"
  ln -sf /vendor/firmware/wlan "$ROOTFS/lib/firmware/wlan"
fi
if [ -f /scratch/gpu_fw/a630_sqe.fw ]; then
  cp /scratch/gpu_fw/a630_sqe.fw "$ROOTFS/vendor/firmware/a630_sqe.fw"
  cp /scratch/gpu_fw/a630_sqe.fw "$ROOTFS/lib/firmware/a630_sqe.fw"
  chmod 644 "$ROOTFS/vendor/firmware/a630_sqe.fw" "$ROOTFS/lib/firmware/a630_sqe.fw"
fi
if [ -f /scratch/turnip/libvulkan_freedreno.so ] && [ -f /scratch/turnip/freedreno_icd.aarch64.json ]; then
  mkdir -p "$ROOTFS/usr/share/vulkan/icd.d" "$ROOTFS/etc/vulkan/icd.d"
  cp /scratch/turnip/libvulkan_freedreno.so "$ROOTFS/usr/lib/libvulkan_freedreno.so"
  chmod 755 "$ROOTFS/usr/lib/libvulkan_freedreno.so"
  cp /scratch/turnip/freedreno_icd.aarch64.json "$ROOTFS/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json"
  chmod 644 "$ROOTFS/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json"
  ln -sf /usr/share/vulkan/icd.d/freedreno_icd.aarch64.json "$ROOTFS/etc/vulkan/icd.d/freedreno_icd.aarch64.json"
fi

# Install display + QRTR + PD-mapper + modem/Wi-Fi daemons
cp /scratch/a23_display /scratch/qrtr-ns /scratch/qrtr-lookup /scratch/pd-mapper /scratch/bin/rmtfs /scratch/bin/tqftpserv /scratch/bin/a23_wlfw_bdf "$ROOTFS/usr/bin/"
cp /scratch/scripts/a23-update-ctr "$ROOTFS/usr/bin/a23-update-ctr" 2>/dev/null || true
chmod 755 "$ROOTFS/usr/bin/a23_display" "$ROOTFS/usr/bin/qrtr-ns" "$ROOTFS/usr/bin/qrtr-lookup" "$ROOTFS/usr/bin/pd-mapper" "$ROOTFS/usr/bin/rmtfs" "$ROOTFS/usr/bin/tqftpserv" "$ROOTFS/usr/bin/a23_wlfw_bdf"
[ -f "$ROOTFS/usr/bin/a23-update-ctr" ] && chmod 755 "$ROOTFS/usr/bin/a23-update-ctr"
cp -L /scratch/libqrtr.so.1 /scratch/liblzma.so.5 "$ROOTFS/usr/lib/"
chmod 755 "$ROOTFS/usr/lib/libqrtr.so.1" "$ROOTFS/usr/lib/liblzma.so.5"
ln -sf libqrtr.so.1 "$ROOTFS/usr/lib/libqrtr.so"
ln -sf liblzma.so.5 "$ROOTFS/usr/lib/liblzma.so"

cat > "$ROOTFS/etc/inittab" <<'EOF'
::sysinit:/etc/init.d/rc.boot
ttyGS0::respawn:/sbin/getty -L 115200 ttyGS0 vt100
tty1::respawn:/sbin/getty 38400 tty1
::ctrlaltdel:/sbin/reboot
::shutdown:/bin/umount -a -r
EOF

mkdir -p "$ROOTFS/etc/init.d"
cat > "$ROOTFS/etc/init.d/stage2_init" <<'EOF'
#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export TZ=Asia/Kolkata

mkdir -p /dev/pts /dev/shm /dev/mqueue /run /tmp /var/log /sys/kernel/config /sys/kernel/debug /sys/fs/pstore
mount -t devpts devpts /dev/pts -o gid=5,mode=620,ptmxmode=0666
mount -t tmpfs tmpfs /dev/shm -o mode=1777
mount -t tmpfs tmpfs /run -o mode=0755,size=3G
mount -t tmpfs tmpfs /tmp -o mode=1777
mount -t mqueue none /dev/mqueue 2>/dev/null || true
mount -t configfs none /sys/kernel/config 2>/dev/null || true
mount -t debugfs none /sys/kernel/debug 2>/dev/null || true
mount -t pstore pstore /sys/fs/pstore 2>/dev/null || true

ln -sf /proc/self/fd /dev/fd
ln -sf /proc/self/fd/0 /dev/stdin
ln -sf /proc/self/fd/1 /dev/stdout
ln -sf /proc/self/fd/2 /dev/stderr

exec /bin/busybox init
EOF
chmod 755 "$ROOTFS/etc/init.d/stage2_init"

cat > "$ROOTFS/etc/init.d/rc.boot" <<'EOF'
#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export TZ=Asia/Kolkata

hostname a23-linux
mount -o remount,noatime,nodiratime,commit=60 /mnt/cache 2>/dev/null || true
syslogd -O /var/log/messages -s 64 -b 1 -l 5 2>/dev/null || true

echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true
echo 1 > /proc/sys/net/ipv4/conf/all/route_localnet 2>/dev/null || true

if [ -d /proc/sys/fs/binfmt_misc ]; then
  mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc 2>/dev/null || true
fi

# Mount cgroups v1 hierarchy for Docker / containerd / runc
mkdir -p /sys/fs/cgroup
mount -t tmpfs -o uid=0,gid=0,mode=0755 cgroup_root /sys/fs/cgroup

if grep -q "^cpu[[:space:]]" /proc/cgroups && grep -q "^cpuacct[[:space:]]" /proc/cgroups; then
  mkdir -p /sys/fs/cgroup/cpu,cpuacct
  mount -t cgroup -o cpu,cpuacct cgroup /sys/fs/cgroup/cpu,cpuacct
  ln -sf cpu,cpuacct /sys/fs/cgroup/cpu
  ln -sf cpu,cpuacct /sys/fs/cgroup/cpuacct
fi

if grep -q "^net_cls[[:space:]]" /proc/cgroups && grep -q "^net_prio[[:space:]]" /proc/cgroups; then
  mkdir -p /sys/fs/cgroup/net_cls,net_prio
  mount -t cgroup -o net_cls,net_prio cgroup /sys/fs/cgroup/net_cls,net_prio
  ln -sf net_cls,net_prio /sys/fs/cgroup/net_cls
  ln -sf net_cls,net_prio /sys/fs/cgroup/net_prio
fi

for sys in blkio cpuset devices freezer memory perf_event pids schedtune; do
  if grep -q "^${sys}[[:space:]]" /proc/cgroups; then
    mkdir -p "/sys/fs/cgroup/$sys"
    mount -t cgroup -o "$sys" cgroup "/sys/fs/cgroup/$sys"
  fi
done

if [ -w /sys/fs/cgroup/cpuset/cgroup.clone_children ]; then
  echo 1 > /sys/fs/cgroup/cpuset/cgroup.clone_children
fi
if [ -w /sys/fs/cgroup/memory/memory.use_hierarchy ]; then
  echo 1 > /sys/fs/cgroup/memory/memory.use_hierarchy
fi

# Start display + Power-button toggle daemon immediately to clear bootloader splash
/usr/bin/a23_display </dev/null >/var/log/a23_display.log 2>&1 &

# Mount stock firmware and persist read-only
[ -b /dev/sda19 ] && mount -t vfat -o ro /dev/sda19 /vendor/firmware_mnt 2>/dev/null || true
[ -b /dev/sda24 ] && mount -t vfat -o ro /dev/sda24 /vendor/firmware-modem 2>/dev/null || true
[ -b /dev/sda5 ] && mount -t ext4 -o ro /dev/sda5 /mnt/vendor/persist 2>/dev/null || true

# Read factory Wi-Fi MAC read-only from EFS if present so wlan_mac.bin never blocks on sysfs fallback
MACHEX=""
if [ -b /dev/sda6 ]; then
  mkdir -p /tmp/efs
  if mount -t ext4 -o ro /dev/sda6 /tmp/efs 2>/dev/null; then
    [ -r /tmp/efs/wifi/.mac.info ] && MACHEX=$(tr -d ':\r\n ' </tmp/efs/wifi/.mac.info | grep -E '^[0-9A-Fa-f]{12}$' || true)
    umount /tmp/efs 2>/dev/null || true
  fi
  rmdir /tmp/efs 2>/dev/null || true
fi
[ -n "$MACHEX" ] || MACHEX="020AF5A23001"
printf 'Intf0MacAddress=%s\nEND\n' "$MACHEX" > /run/wlan_mac.bin

for f in /vendor/firmware_mnt/image/* /vendor/firmware-modem/image/*; do
  [ -e "$f" ] && ln -sf "$f" /lib/firmware/ 2>/dev/null || true
done
[ -c /dev/kgsl-3d0 ] && chmod 666 /dev/kgsl-3d0 2>/dev/null || true

# Populate partition-label symlinks for read-only rmtfs and copy initial TFTP RFS files
mkdir -p /dev/disk/by-partlabel /var/lib/tqftpserv
for ue in /sys/class/block/*/uevent; do
  [ -r "$ue" ] || continue
  dev=$(sed -n 's/^DEVNAME=//p' "$ue")
  part=$(sed -n 's/^PARTNAME=//p' "$ue")
  [ -n "$dev" ] && [ -n "$part" ] && [ -b "/dev/$dev" ] && ln -sf "/dev/$dev" "/dev/disk/by-partlabel/$part"
done
if [ -d /mnt/vendor/persist/rfs/msm/mpss ]; then
  cp -a /mnt/vendor/persist/rfs/msm/mpss/* /var/lib/tqftpserv/ 2>/dev/null || true
fi

# Start QRTR, PD-mapper, TFTP, read-only RMTFS, IPA FW, and WLFW BDF loader before modem boot
/usr/bin/qrtr-ns -f </dev/null >/dev/null 2>/var/log/qrtr.log &
sleep 0.2
/usr/bin/pd-mapper </dev/null >/dev/null 2>/var/log/pd-mapper.log &
/usr/bin/tqftpserv </dev/null >/dev/null 2>/var/log/tqftpserv.log &
/usr/bin/rmtfs -r -P -o /dev/disk/by-partlabel </dev/null >/dev/null 2>/var/log/rmtfs.log &
if [ -c /dev/ipa ]; then
  echo 1 > /dev/ipa 2>/dev/null || true
fi
/usr/bin/a23_wlfw_bdf </dev/null >/dev/null 2>/var/log/a23_wlfw_bdf.log &
sleep 0.3
if [ -c /dev/subsys_modem ]; then
  (exec 3</dev/subsys_modem; while :; do sleep 3600; done) </dev/null >/dev/null 2>&1 &
fi
(
  for i in $(seq 1 40); do
    if ip link show wlan0 >/dev/null 2>&1; then
      [ -f /mnt/cache/wifi_disabled ] || ip link set wlan0 up 2>/dev/null || true
      break
    fi
    sleep 0.5
  done
) </dev/null >/dev/null 2>&1 &

# Bring up loopback and USB Ethernet (usb0 / eth0 / ncm0)
ip link set lo up
USB_IF=""
for i in $(seq 1 40); do
  USB_IF=$(ip -o link show 2>/dev/null | awk -F': ' '$2 ~ /^(usb|ncm|eth)[0-9]/ {print $2; exit}')
  [ -n "$USB_IF" ] && break
  sleep 0.1
done
if [ -n "$USB_IF" ]; then
  ip addr flush dev "$USB_IF" 2>/dev/null || true
  ip addr add 10.42.0.2/24 dev "$USB_IF"
  ip link set "$USB_IF" up
  sed -i "s/^interface .*/interface $USB_IF/" /etc/udhcpd.conf
  udhcpd -S /etc/udhcpd.conf 2>/dev/null || true
fi

# Start OpenSSH
/usr/sbin/sshd

# Auto-sync clock once internet/Wi-Fi comes up, then keep ntpd running quietly
(
  for i in $(seq 1 120); do
    if ntpd -n -q -p time.cloudflare.com -p time.google.com -p pool.ntp.org >/dev/null 2>&1; then
      touch /tmp/.ntp_synced
      break
    fi
    sleep 5
  done
  exec ntpd -p time.cloudflare.com -p time.google.com -p pool.ntp.org >/dev/null 2>&1
) </dev/null >/dev/null 2>&1 &

# Mount dedicated Linux storage (/dev/sda34 userdata -> /mnt/data) or fall back to RAM disk
mkdir -p /mnt/data /var/lib/docker /run/containerd /tmp/docker-tmp
DATA_DEV=""
for ue in /sys/class/block/*/uevent; do
  [ -r "$ue" ] || continue
  part=$(sed -n 's/^PARTNAME=//p' "$ue")
  if [ "$part" = "userdata" ]; then
    dev=$(sed -n 's/^DEVNAME=//p' "$ue")
    [ -b "/dev/$dev" ] && DATA_DEV="/dev/$dev"
    break
  fi
done
[ -z "$DATA_DEV" ] && [ -b /dev/sda34 ] && DATA_DEV="/dev/sda34"

if [ -n "$DATA_DEV" ] && mount -t ext4 -o rw,noatime,nodiratime,commit=60 "$DATA_DEV" /mnt/data 2>/dev/null; then
  mkdir -p /mnt/data/docker /mnt/data/homeassistant
  mount --bind /mnt/data/docker /var/lib/docker
else
  mount -o remount,size=3800M /run 2>/dev/null || true
  mkdir -p /mnt/cache/homeassistant
  dd if=/dev/zero of=/run/docker-disk.img bs=1M count=0 seek=3584 2>/dev/null
  mkfs.ext4 -F -q /run/docker-disk.img
  mount -o loop /run/docker-disk.img /var/lib/docker
fi

# Start containerd and wait for its socket before starting dockerd
/usr/bin/containerd --log-level warn >/dev/null 2>/var/log/containerd.log 2>&1 &
for i in $(seq 1 50); do
  [ -S /run/containerd/containerd.sock ] && break
  sleep 0.2
done
DOCKER_TMPDIR=/tmp/docker-tmp /usr/bin/dockerd --log-level=warn --containerd=/run/containerd/containerd.sock >/dev/null 2>/var/log/dockerd.log 2>&1 &
EOF
chmod 755 "$ROOTFS/etc/init.d/rc.boot"

rm -f "$OUT_SQFS"
mksquashfs "$ROOTFS" "$OUT_SQFS" -comp xz -b 262144 -noappend
ls -lh "$OUT_SQFS"
