# AirPort Utility

What AirPort Utility 1.3.6 for iOS (arm64, the App Store's latest) and 6.3.9 for
the Mac need from Perry on arm64, how each part is checked, and the private
frameworks they link that Perry has no provider for yet.

## What runs

On a OnePlus 6T (arm64, Debian 13), with Avahi running and UDP 5353 let in:

- **iOS 1.3.6** finds a Time Capsule and draws it in its topology (#807, #808).
  It needs `PERRY_UNIMPLEMENTED=continue`, as it otherwise stops at
  `WiFiManagerClientCreate`. The navigation bar's title is black on a dark bar,
  as it is on an iPhone.
- **Mac 6.3.9** finds it too, but its topology there lacks the pictures of the
  Internet and the base station, and the line between them is off to one side.
  macOS 27 ships only arm64e and x86_64 slices, and the loader refuses arm64e,
  so what runs is a copy `Scripts/arm64e-to-arm64.py` makes.

On x86_64 (#795) the Mac app's pictures and line are there, but the Internet is
below the base station and names are above the pictures: upside down next to
iOS's.

## What each app needs

| Framework | iOS 1.3.6 | Mac 6.3.9 | Used for |
| --- | --- | --- | --- |
| AppleSRP | 11 functions | the same 11 | signing in to a base station |
| MobileWiFi | 27 functions | not linked | scans, the current network, joining |
| CoreWLAN | not linked | linked | the Mac's equivalent; Perry has it |
| MobileInstallation | linked, no imports | not linked | nothing |
| EasyConfig | not linked | 1 class, 9 constants | setting up accessories |
| AOSKit | not linked | 5 functions, 6 constants | the iCloud account |

The Mac app found a Time Capsule under Perry and drew it in the topology (#795)
with none of these but CoreWLAN. It finds base stations over Bonjour
(`_airport._tcp`). That report did not verify a base station's details or
settings, which is where signing in comes.

Both apps sign in the same way, in one function each that makes every SRP call,
so AppleSRP serves both. It comes first.

## 1. AppleSRP

`libPerryAppleSRP.so`, a C target over libcrypto's `BN_*`, as `PerryCrypto` is.
The API is Stanford libsrp's: `SRP_new(SRP6a_client_method())`, username,
parameters, `SRP_gen_pub`, password, `SRP_compute_key`, `SRP_respond`,
`SRP_verify`, `SRP_free`, `cstr_free`. Functions return 0 or -1.

Checked by running macOS's framework against an independent server
calculation, with a 2048-bit group, generator 2 and the username `admin`:

- SHA-1. `k = H(N | PAD(g))`; `x = H(salt | H(user ":" password))`.
- The session key is 40 bytes, `MGF1-SHA1(S)`, not libsrp's interleaved hash.
- `M1 = H(H(N) ^ H(g) | H(user) | salt | A | B | K)`, with `g` unpadded, and
  `M2 = H(A | M1 | K)`, 20 bytes each.
- The apps read a `cstr` directly: `data` at 0 and a 64-bit `length` at 8 on
  arm64.

Still to check the same way: `u`, `A` and `S` when a value has a leading zero
byte, which decides whether they are padded, and the 32-bit `cstr` layout.

The app derives its two AES keys from the session key with PBKDF2 and
CommonCrypto, which libSystem has.

Test: a fixture that plays both sides with fixed salts and passwords, with a
reference from macOS, including a wrong password and a `B` that is 0 mod N.

## 2. MobileWiFi

`libPerryMobileWiFi.so`, over NetworkManager. `PerryCoreWLAN` already has a
client for it (devices, access points, scans, the radio switch). Move
`NetworkManager.swift` to a target both providers use, as `PerryMapKitShared`
is shared, then add what CoreWLAN does not have.

| Stage | Functions | NetworkManager |
| --- | --- | --- |
| Start | Manager `Create`, `SetType`, `ScheduleWithRunLoop`, `CopyDevices`, `Enable`, `Disable`; Device `GetInterfaceName`, `GetPower`, `CopyCurrentNetwork`; Network `GetSSID`, `CopyRecord` | has it |
| Scan | Device `ScanAsync`, `ScanCancel` | has it; not the information elements |
| Saved networks | Manager `CopyNetworks`, `AddNetwork`; Network passwords and association dates | new: `Settings` |
| Join | Device `AssociateAsync`, `AssociateCancel`, `Disassociate`; Network `Create` | new: `AddAndActivateConnection` |

- The app opens the manager when its `WiFiUtils` singleton is made. It handles a
  null manager or an empty device list as an error, so a phone without Wi-Fi
  gets an empty list.
- It blocks on a semaphore with no timeout until a scan's callback. Every
  `ScanAsync` that returns 0 must call back once, including on cancel, on a
  refused scan and when NetworkManager leaves the bus. The run loop it is
  scheduled on is the main one.
- Records are CoreWLAN-era scan dictionaries: `SSID_STR`, `BSSID`, `RSSI`,
  `CHANNEL`, `AP_MODE`, `WPA_IE`, `RSN_IE`.
- Unconfigured base stations are recognized by Apple's vendor information
  element, which NetworkManager does not report. Setting up a new base station
  over Wi-Fi would need nl80211 instead. Managing one already on the network
  does not.
- Joining changes the device's own network, and would drop an SSH session over
  Wi-Fi. Put it behind a setting, off by default, that fails the call cleanly.

## 3. MobileInstallation

No provider. The app imports no function from it, so check only that the loader
accepts the missing library.

## 4. EasyConfig and AOSKit

Mac only, and not needed to manage a base station. Export the constants, an
`EasyConfigDevice` that reports failure, and AOSKit transactions that fail as if
signed out, if the Mac app reaches them.

## Validation

The Mac app is compared with the same version on macOS, against the same base
station. The iOS app is compared with pictures of three of its screens on an
iPhone (the topology, a base station's details and its hardware info), and for
the rest with the Mac app's values. Nothing is saved to the base station: settings are opened and
cancelled.

Each phase is done when its checks pass on the phone, with no stand-ins.

| Phase | Checks | Mac | iOS |
| --- | --- | --- | --- |
| 1. Start | Starts three times running and finds the base station each time | | |
| 2. Topology | Names, status lights, pictures and lines as on macOS | | |
| | The Internet above the base station, names below pictures | | |
| | Window resized, device turned | | |
| | Base station leaves and returns | | |
| 3. Signed out | The base station's address, version and network | | |
| | Hardware Info: model, Ethernet and two Wi-Fi addresses | n/a | |
| | The Internet's details | | |
| | Other Wi-Fi Devices, menus, preferences, About | | n/a |
| | Password prompt opens and cancels | | |
| 4. Signing in | The right password signs in | | |
| | A wrong one is refused, and can be tried again | | |
| 5, 6. Settings | Every tab's values and choices as on macOS | | |
| | Configuration unchanged afterwards | | |
| 7. MobileWiFi | 2 to 6 again with no `PERRY_UNIMPLEMENTED`; scans | n/a | |
| 8. Over time | Wi-Fi off and on, sleep, 30 minutes open, ten starts | | |

Phase 4 needs AppleSRP, and phase 7 MobileWiFi. Phase 8 needs dynamic store
sessions to be told of changes, which nothing does yet.

### What the Mac app shows

From version 6.3.9 on macOS 27, with a fourth generation Time Capsule in bridge
mode. The values are the base station's own, so they are not written here.

- **Topology**: the Internet on top, its name and light under it. Base stations
  in a row below, each with its light, name and model under its picture, joined
  to the Internet by rounded lines. One that is known but away is dimmed, with a
  warning sign in place of its light. Enlarging the window centers it all.
- **Internet's popover**: connection, router address, DNS servers.
- **Base station's popover**: network, IP address, LAN IP address, serial number,
  version, wireless clients, and Edit. It may extend past the window.
- **Edit** is a sheet with five tabs, Cancel and Update:
  - Base Station: name, password and its verification, keychain checkbox.
  - Internet: Connect Using, IPv4 address with Renew DHCP Lease, subnet mask,
    router, two DNS and two IPv6 DNS servers, domain, IPv6 WAN address. Internet
    Options has the IPv6 settings and the dynamic global hostname.
  - Wireless: mode, name, security, password, guest network. Wireless Options has
    the 5 GHz name, region, hidden network, radio mode and both channels.
  - Network: router mode, DHCP reservations (disabled in bridge mode), port
    settings, access control. Network Options has three checkboxes.
  - Disks: partitions with free space, Erase and Archive, file sharing, how
    shared disks are secured.
- **Settings**: checking for updates, and monitoring base stations.
- **Menus**: File has Configure Other, Import and Export Configuration File. Base
  Station has Show Passwords, Restart, Restore Default Settings and Add WPS
  Printer.

Versions 1.3.3 and 1.3.4 call the same private functions, but are armv7, so they
also need these providers in the `perry32` build.

## Not planned

Writing settings to a base station is the app's own protocol over the sign-in
above, so it needs no more from Perry. It should be tried only on a base station
whose configuration has been exported.
