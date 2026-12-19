#!/usr/bin/env python3
import hashlib
import os
import struct
import sys

def pad(data, page_size=4096):
    rem = len(data) % page_size
    if rem:
        return data + b"\x00" * (page_size - rem)
    return data

def main():
    if len(sys.argv) != 5:
        print(f"Usage: {sys.argv[0]} <Image.gz> <initramfs.cpio.gz> <dtb> <out_boot.img>")
        sys.exit(1)

    kernel = open(sys.argv[1], "rb").read()
    ramdisk = open(sys.argv[2], "rb").read()
    dtb = open(sys.argv[3], "rb").read()
    out_path = sys.argv[4]

    page_size = 4096
    kernel_addr = 0x8000
    ramdisk_addr = 0x2000000
    second_addr = 0x0
    tags_addr = 0x1e00000
    dtb_addr = 0x1f00000
    header_version = 2
    os_version = 0x160001a2
    header_size = 1660
    name = b"SRPUK11C014"

    cmdline = (
        "console=tty0 androidboot.hardware=qcom androidboot.memcg=1 "
        "lpm_levels.sleep_disabled=1 msm_rtb.filter=0x237 "
        "service_locator.enable=1 androidboot.usbcontroller=4e00000.dwc3 "
        "swiotlb=2048 loop.max_part=7 "
        "firmware_class.path=/vendor/firmware_mnt/image printk.devkmsg=on "
        "selinux=0 rdinit=/init"
    ).encode("ascii")
    assert len(cmdline) < 512, f"cmdline too long: {len(cmdline)}"

    sha = hashlib.sha1()
    sha.update(kernel)
    sha.update(struct.pack("<I", len(kernel)))
    sha.update(ramdisk)
    sha.update(struct.pack("<I", len(ramdisk)))
    sha.update(b"")
    sha.update(struct.pack("<I", 0))
    sha.update(b"")
    sha.update(struct.pack("<Q", 0))
    sha.update(dtb)
    sha.update(struct.pack("<Q", len(dtb)))
    boot_id = sha.digest().ljust(32, b"\x00")

    hdr = struct.pack(
        "<8s10I16s512s32s1024sIQIIQ",
        b"ANDROID!",
        len(kernel),
        kernel_addr,
        len(ramdisk),
        ramdisk_addr,
        0,
        second_addr,
        tags_addr,
        page_size,
        header_version,
        os_version,
        name,
        cmdline,
        boot_id,
        b"",
        0,
        0,
        header_size,
        len(dtb),
        dtb_addr,
    )
    assert len(hdr) == header_size, len(hdr)

    img = pad(hdr, page_size) + pad(kernel, page_size) + pad(ramdisk, page_size) + pad(dtb, page_size) + b"SEANDROIDENFORCE"
    max_boot_size = 98304 * 1024  # 96 MiB (sda25)
    print(f"kernel={len(kernel)} bytes, ramdisk={len(ramdisk)} bytes, dtb={len(dtb)} bytes")
    print(f"total boot.img={len(img)} bytes ({len(img)/(1024*1024):.2f} MiB) / max={max_boot_size/(1024*1024):.2f} MiB")
    if len(img) > max_boot_size:
        raise RuntimeError(f"boot.img exceeds 96 MiB partition! ({len(img)} > {max_boot_size})")

    with open(out_path, "wb") as f:
        f.write(img)
    print(f"Wrote {out_path}")

if __name__ == "__main__":
    main()
