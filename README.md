# FieldScan (iPhone only)

Runs entirely on your iPhone's own Bluetooth. No extra hardware.

## What it can catch
| Category | Bluetooth clues |
|---|---|
| Axon body cams / TASERs / holster sensors | `BWCDEVICE` tag, TASER company ID 0x034D, services 0xFC81 / 0xFE6B / 0xFE6C |
| Other police gear | Motorola Solutions radios (0x04EC, 0xFD8E, 0xFE04), Zebra mobile printers, BodyWorn cams |
| Possible patrol vehicle | 2+ kinds of that gear appearing together or whose signals rise and fall together |
| Flock hardware (Bluetooth side) | 0x09C8, Penguin / FS Ext Battery / FS- names, Flock accessory service |
| Raven gunshot sensors | services 0x3100–0x3500 |
| Drones | Remote ID broadcasts: serial, position, altitude, speed, pilot location |
| Camera glasses | Ray-Ban Meta, Luxottica, Meta, Snap, Vuzix |
| Trackers | Tile, Samsung SmartTag, Google Find Hub (flags ones that move with you) |
| Skimmers / hacking gadgets | HC-05/06-type modules, Flipper Zero |

Each device gets a 0–99 score from all its clues combined. Weak hits must be heard twice before
alerting, and you can set the alert level in Setup. Map pins go where the signal was strongest.

## What an iPhone can't see (Apple restriction)
- Wi-Fi of any kind: Flock cameras' Wi-Fi, Cradlepoint/Sierra patrol-car routers, Axon's Wi-Fi.
- MAC addresses, so no maker-prefix matching.
- AirTags / Find My (Apple hides them from apps).
- Anything while the app is closed. Keep it open; it keeps the screen awake while scanning.

## Install
You need a Mac with Xcode 15+ (or an iPad with Swift Playgrounds 4.4+) once, to put it on the phone.
1. Double-click `FieldScan.swiftpm`.
2. Xcode › Settings › Accounts → add your Apple ID (free works).
3. Project → Signing & Capabilities → pick your Team (change the bundle ID in `Package.swift` if taken).
4. Plug in the iPhone, select it, press ▶︎.
5. iPhone: Settings › Privacy & Security › Developer Mode → on. Then Settings › General ›
   VPN & Device Management → trust your certificate.
6. Open FieldScan, allow Bluetooth + Location, tap **Start scan**.

Free-Apple-ID installs expire after 7 days; re-run from Xcode. A $99/yr developer account lasts a
year and lets you use TestFlight.

A match is context, not proof of who owns a device or what it's doing.
