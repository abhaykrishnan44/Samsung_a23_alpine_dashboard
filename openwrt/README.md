# OpenWrt USB LAN Failover (`192.168.1.5` over USB)

Allows the Samsung A23 (`10.42.0.2` on `usb0`) to turn Wi-Fi completely off while keeping `192.168.1.5` and all hosted Docker services reachable from the LAN through an OpenWrt router (`192.168.1.3`).

## 1. Install Required Packages on OpenWrt
```sh
apk update
apk add kmod-usb-net-cdc-ncm ip-full iputils-arping
```

## 2. Configure `usb0` Interface (`10.42.0.1/24`)
```sh
uci set network.usbnet=interface
uci set network.usbnet.device=usb0
uci set network.usbnet.proto=static
uci set network.usbnet.ipaddr=10.42.0.1
uci set network.usbnet.netmask=255.255.255.0

uci set dhcp.usbnet=dhcp
uci set dhcp.usbnet.interface=usbnet
uci set dhcp.usbnet.ignore=1

uci add_list firewall.@zone[0].network=usbnet
uci commit network && uci commit dhcp && uci commit firewall
/etc/init.d/network reload
```

## 3. Install Watch & Hotplug Scripts
Copy from `openwrt/` to the router:
- `a23-usb-sync` -> `/usr/bin/a23-usb-sync` (`chmod 755`)
- `90-a23-usb` -> `/etc/hotplug.d/net/90-a23-usb` (`chmod 755`)
- `a23-usb-watch` -> `/etc/init.d/a23-usb-watch` (`chmod 755`)

Enable and start:
```sh
/etc/init.d/a23-usb-watch enable
/etc/init.d/a23-usb-watch start
```

When the phone enables **Turn Off Wi-Fi (USB Mode)** (`http://10.42.0.2/api/usb_mode` reports `"failover":1`), `a23-usb-sync` adds `192.168.1.5/32 via 10.42.0.2 dev usb0`, installs single-IP proxy ARP on `br-lan`, and broadcasts gratuitous ARP. When Wi-Fi is re-enabled or USB unplugs, it removes the proxy ARP and `/32` route cleanly.
