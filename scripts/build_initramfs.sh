#!/usr/bin/env bash
set -euo pipefail

OUT_CPIO_GZ="/scratch/initramfs.cpio.gz"
ROOTFS="/tmp/rootfs"
rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"

# Bootstrap Alpine Linux aarch64 rootfs using apk.static from the alpine container
mkdir -p "$ROOTFS/etc/apk"
cp /etc/apk/repositories "$ROOTFS/etc/apk/repositories"
cp -a /etc/apk/keys "$ROOTFS/etc/apk/keys"

apk --root "$ROOTFS" --initdb --no-cache add \
  alpine-baselayout \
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
  openssh-server \
  bash \
  curl \
  ca-certificates \
  nano \
  procps \
  tini

# Trim docs/caches to keep initramfs compact
rm -rf "$ROOTFS/var/cache/apk/"* "$ROOTFS/usr/share/doc/"* "$ROOTFS/usr/share/man/"*

# Hostname and basic network files
echo "a23-linux" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1 localhost a23-linux
::1 localhost a23-linux
EOF
cat > "$ROOTFS/etc/resolv.conf" <<'EOF'
nameserver 1.1.1.1
nameserver 8.8.8.8
EOF

# Set root password to 'linux' and configure SSH keys
echo "root:linux" | chroot "$ROOTFS" /bin/busybox chpasswd || true
mkdir -p "$ROOTFS/root/.ssh"
chmod 700 "$ROOTFS/root/.ssh"
if [ -f /scratch/authorized_keys ]; then
  cp /scratch/authorized_keys "$ROOTFS/root/.ssh/authorized_keys"
  chmod 600 "$ROOTFS/root/.ssh/authorized_keys"
fi

# Generate SSH host keys offline and enable root login
chroot "$ROOTFS" /usr/bin/ssh-keygen -A
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' "$ROOTFS/etc/ssh/sshd_config"
sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication yes/' "$ROOTFS/etc/ssh/sshd_config"

# Docker daemon config
mkdir -p "$ROOTFS/etc/docker"
cat > "$ROOTFS/etc/docker/daemon.json" <<'EOF'
{
  "storage-driver": "overlay2",
  "iptables": true,
  "ip-forward": true,
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "2"
  }
}
EOF

# BusyBox udhcpd config for USB NCM Ethernet (do NOT push default router so macOS keeps its own internet!)
mkdir -p "$ROOTFS/var/lib/misc"
touch "$ROOTFS/var/lib/misc/udhcpd.leases"
cat > "$ROOTFS/etc/udhcpd.conf" <<'EOF'
start 10.42.0.10
end 10.42.0.50
interface usb0
lease_file /var/lib/misc/udhcpd.leases
option subnet 255.255.255.0
option lease 86400
EOF

# Copy Wi-Fi calibration/config files
mkdir -p "$ROOTFS/vendor/firmware/wlan/qca_cld" "$ROOTFS/vendor/firmware_mnt" "$ROOTFS/mnt/vendor/persist" "$ROOTFS/lib/firmware"
if [ -d /scratch/wifi_fw ]; then
  cp /scratch/wifi_fw/WCNSS_qcom_cfg.ini /scratch/wifi_fw/bdwlan.bin /scratch/wifi_fw/regdb.bin "$ROOTFS/vendor/firmware/wlan/qca_cld/"
  ln -sf /mnt/vendor/persist/wlan_mac.bin "$ROOTFS/vendor/firmware/wlan/qca_cld/wlan_mac.bin"
  ln -sf /vendor/firmware/wlan "$ROOTFS/lib/firmware/wlan"
fi

# BusyBox inittab
cat > "$ROOTFS/etc/inittab" <<'EOF'
::sysinit:/etc/init.d/rc.boot
ttyGS0::respawn:/sbin/getty -L 115200 ttyGS0 vt100
tty1::respawn:/sbin/getty 38400 tty1
::ctrlaltdel:/sbin/reboot
::shutdown:/bin/umount -a -r
EOF

# Early PID 1 /init before handing over to busybox init
cat > "$ROOTFS/init" <<'EOF'
#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mkdir -p /dev/pts /dev/shm /dev/mqueue /run /tmp /var/log
mount -t devpts devpts /dev/pts -o gid=5,mode=620,ptmxmode=0666
mount -t tmpfs tmpfs /dev/shm -o mode=1777
mount -t tmpfs tmpfs /run -o mode=0755,size=3G
mount -t tmpfs tmpfs /tmp -o mode=1777
mount -t mqueue none /dev/mqueue 2>/dev/null || true
mount -t configfs none /sys/kernel/config 2>/dev/null || true
mount -t debugfs none /sys/kernel/debug 2>/dev/null || true

ln -sf /proc/self/fd /dev/fd
ln -sf /proc/self/fd/0 /dev/stdin
ln -sf /proc/self/fd/1 /dev/stdout
ln -sf /proc/self/fd/2 /dev/stderr

# Ensure Samsung usb_notify allows USB data
if [ -w /sys/class/usb_notify/usb_control/usb_data_enabled ]; then
  echo 1 > /sys/class/usb_notify/usb_control/usb_data_enabled 2>/dev/null || true
fi

# Wait briefly for UDC (4e00000.dwc3) and configure USB NCM + ACM gadget
UDC=""
for i in $(seq 1 50); do
  UDC=$(ls /sys/class/udc 2>/dev/null | head -n 1)
  [ -n "$UDC" ] && break
  sleep 0.1
done

if [ -n "$UDC" ] && [ -d /sys/kernel/config/usb_gadget ]; then
  G=/sys/kernel/config/usb_gadget/g1
  mkdir -p "$G/strings/0x409" "$G/configs/c.1/strings/0x409"
  echo 0x1d6b > "$G/idVendor"
  echo 0x0104 > "$G/idProduct"
  echo 0x0100 > "$G/bcdDevice"
  echo 0x0200 > "$G/bcdUSB"
  echo "a23-linux-01" > "$G/strings/0x409/serialnumber"
  echo "Samsung-A23" > "$G/strings/0x409/manufacturer"
  echo "A23 Bare-Metal Linux" > "$G/strings/0x409/product"
  echo 500 > "$G/configs/c.1/MaxPower"
  echo "NCM+ACM" > "$G/configs/c.1/strings/0x409/configuration"

  mkdir -p "$G/functions/ncm.usb0"
  echo "02:a2:30:00:00:01" > "$G/functions/ncm.usb0/host_addr" 2>/dev/null || true
  echo "02:a2:30:00:00:02" > "$G/functions/ncm.usb0/dev_addr" 2>/dev/null || true
  ln -sf "$G/functions/ncm.usb0" "$G/configs/c.1/"

  mkdir -p "$G/functions/acm.gs0"
  ln -sf "$G/functions/acm.gs0" "$G/configs/c.1/"

  echo "$UDC" > "$G/UDC" 2>/dev/null || true
fi

exec /bin/busybox init
EOF
chmod 755 "$ROOTFS/init"

# System init script run by busybox init
mkdir -p "$ROOTFS/etc/init.d"
cat > "$ROOTFS/etc/init.d/rc.boot" <<'EOF'
#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

hostname a23-linux
syslogd -O /var/log/messages 2>/dev/null || true

# Mount loopback & sysctl basics
echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true
echo 1 > /proc/sys/net/ipv4/conf/all/route_localnet 2>/dev/null || true

# Register binfmt_misc if available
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

for sys in blkio cpuset devices freezer memory perf_event pids; do
  if grep -q "^${sys}[[:space:]]" /proc/cgroups; then
    mkdir -p "/sys/fs/cgroup/$sys"
    mount -t cgroup -o "$sys" cgroup "/sys/fs/cgroup/$sys"
  fi
done

# Required for cpuset cgroup children in Docker
if [ -w /sys/fs/cgroup/cpuset/cgroup.clone_children ]; then
  echo 1 > /sys/fs/cgroup/cpuset/cgroup.clone_children
fi
if [ -w /sys/fs/cgroup/memory/memory.use_hierarchy ]; then
  echo 1 > /sys/fs/cgroup/memory/memory.use_hierarchy
fi

# Wait briefly for UFS partitions and mount stock firmware/persist read-only
for i in $(seq 1 30); do
  [ -b /dev/sda19 ] && break
  sleep 0.1
done
[ -b /dev/sda19 ] && mount -t vfat -o ro /dev/sda19 /vendor/firmware_mnt 2>/dev/null || true
[ -b /dev/sda5 ] && mount -t ext4 -o ro /dev/sda5 /mnt/vendor/persist 2>/dev/null || true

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

# Prepare genuine ext4 storage in RAM (sparse 2.5 GiB) for Docker overlay2
mkdir -p /var/lib/docker /run/containerd
dd if=/dev/zero of=/run/docker-disk.img bs=1M count=0 seek=2560 2>/dev/null
mkfs.ext4 -F -q /run/docker-disk.img
mount -o loop /run/docker-disk.img /var/lib/docker

# Start containerd and wait for its socket before starting dockerd
/usr/bin/containerd >/var/log/containerd.log 2>&1 &
for i in $(seq 1 50); do
  [ -S /run/containerd/containerd.sock ] && break
  sleep 0.2
done
/usr/bin/dockerd --containerd=/run/containerd/containerd.sock >/var/log/dockerd.log 2>&1 &
EOF
chmod 755 "$ROOTFS/etc/init.d/rc.boot"

# Pack initramfs.cpio.gz
(cd "$ROOTFS" && find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9 > "$OUT_CPIO_GZ")
ls -lh "$OUT_CPIO_GZ"
