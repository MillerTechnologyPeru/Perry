#!/usr/bin/env python3
"""A fake NetworkManager for MobileWiFi's tests: the service on the bus in
DBUS_SYSTEM_BUS_ADDRESS, with one Ethernet device and one Wi-Fi device, wlan0,
which is joined to the first of its access points and sees a third only after
a scan. Every name and address is made up. It prints "ready" once it owns its
name."""

import os

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

NAME = "org.freedesktop.NetworkManager"
ROOT = "/org/freedesktop/NetworkManager"
DEVICE = NAME + ".Device"
WIRELESS = DEVICE + ".Wireless"
ACCESS_POINT = NAME + ".AccessPoint"
PROPERTIES = "org.freedesktop.DBus.Properties"


class Thing(dbus.service.Object):
    """An object with properties, by interface."""

    def __init__(self, bus, path, props):
        super().__init__(bus, path)
        self.props = props

    @dbus.service.method(PROPERTIES, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.props[interface][name]

    @dbus.service.method(PROPERTIES, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return dbus.Dictionary(self.props.get(interface, {}), signature="sv")

    @dbus.service.method(PROPERTIES, in_signature="ssv")
    def Set(self, interface, name, value):
        # MobileWiFi must change nothing.
        raise dbus.DBusException("set %s" % name, name=NAME + ".PermissionDenied")


class Root(Thing):
    def __init__(self, bus, devices):
        super().__init__(bus, ROOT, {NAME: {"WirelessEnabled": dbus.Boolean(True)}})
        self.devices = devices

    @dbus.service.method(NAME, out_signature="ao")
    def GetAllDevices(self):
        return self.devices


class Wireless(Thing):
    def __init__(self, bus, path, points, hidden):
        super().__init__(bus, path, {
            DEVICE: {"DeviceType": dbus.UInt32(2), "Interface": "wlan0", "State": dbus.UInt32(100)},
            WIRELESS: {"HwAddress": "02:00:00:00:00:01", "ActiveAccessPoint": dbus.ObjectPath(points[0]),
                       "AccessPoints": dbus.Array(points, signature="o"), "LastScan": dbus.Int64(1)},
        })
        self.hidden = hidden

    @dbus.service.method(WIRELESS, in_signature="a{sv}")
    def RequestScan(self, options):
        GLib.timeout_add(100, self.scanned)

    def scanned(self):
        wireless = self.props[WIRELESS]
        if self.hidden:
            wireless["AccessPoints"] = dbus.Array(list(wireless["AccessPoints"]) + self.hidden, signature="o")
            self.hidden = []
        wireless["LastScan"] = dbus.Int64(wireless["LastScan"] + 1)
        return False


def point(bus, number, ssid, frequency, strength, privacy=0, wpa=0, rsn=0):
    path = ROOT + "/AccessPoint/%d" % number
    Thing(bus, path, {ACCESS_POINT: {
        "Ssid": dbus.Array(ssid.encode(), signature="y"), "HwAddress": "02:00:00:00:01:%02X" % (0xA0 + number),
        "Frequency": dbus.UInt32(frequency), "Strength": dbus.Byte(strength), "Flags": dbus.UInt32(privacy),
        "WpaFlags": dbus.UInt32(wpa), "RsnFlags": dbus.UInt32(rsn), "Mode": dbus.UInt32(2)}})
    return dbus.ObjectPath(path)


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.bus.BusConnection(os.environ["DBUS_SYSTEM_BUS_ADDRESS"])
    name = dbus.service.BusName(NAME, bus)
    points = [
        point(bus, 1, "Harbour", 2437, 80, privacy=1, rsn=0x188),
        point(bus, 2, "Harbour", 5180, 60, privacy=1, rsn=0x188),
    ]
    late = [
        point(bus, 3, "Café", 2412, 40),
        point(bus, 4, "Office", 5745, 20, privacy=1, wpa=0x244, rsn=0x24C),
    ]
    ethernet, wifi = dbus.ObjectPath(ROOT + "/Devices/1"), dbus.ObjectPath(ROOT + "/Devices/2")
    kept = [Thing(bus, ethernet, {DEVICE: {"DeviceType": dbus.UInt32(1), "Interface": "eth0"}}), Wireless(bus, wifi, points, late),
            Root(bus, dbus.Array([ethernet, wifi], signature="o")), name]
    print("ready", flush=True)
    GLib.MainLoop().run()
    del kept


if __name__ == "__main__":
    main()
