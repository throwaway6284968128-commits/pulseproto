# Local patch to universal_ble 3.4.2

Upstream: https://pub.dev/packages/universal_ble (BSD-3-Clause, see LICENSE).
The example app, tests and hardware-in-loop folders were left out to keep the copy small.

One change, in `darwin/universal_ble/Sources/universal_ble/UniversalBlePlugin.swift`
(`centralManager(_:didDiscover:advertisementData:rssi:)`): scan results now include the
service UUIDs from `CBAdvertisementDataOverflowServiceUUIDsKey` as well as
`CBAdvertisementDataServiceUUIDsKey`.

Why: a backgrounded iPhone advertises its service UUIDs only in the "overflow area".
CoreBluetooth hands those to an iPhone that is scanning for exactly those UUIDs, but the
plugin only read the normal key, so the app could not tell which player it was.

To drop the patch: point `universal_ble` in `pubspec.yaml` back at `^3.4.2` from pub.dev.
The app still works; iPhone Seekers then identify backgrounded iPhone Hiders only by
remembering their Bluetooth device ID from when they were on screen.
