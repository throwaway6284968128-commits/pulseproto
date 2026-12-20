# Pulse Hunt Bluetooth prototype (Mass Games Club)

## Context
Mass Games Club (Singapore) runs large real-world games for youth. "PLAYGROUND" is the club app.
A web version already exists (`playground.html`): events, sign-up, alerts, and a full Pulse Hunt
round with lobby, roles, timer, zones, scoring and organiser controls. In it, tags are confirmed by
the tagged Hider or by an organiser. This project adds real proximity detection over Bluetooth.

## Pulse Hunt rules (already decided, keep them)
- Roles: 1 Seeker per 10 Hiders (at least 1 Seeker), assigned at random.
- Round: 25 min (5 and 10 min allowed for tests), split into 5 equal blocks. Zone shrinks at each
  block boundary: 100% → 85% → 70% → 50% → 30% of the area.
- Pulse: Seeker taps Pulse → tags ONE Hider in range → 5 s cooldown → Hiders get a warning.
- Hider points: 10/15/20/25/30 per game minute across the 5 blocks, +25 per zone shrink survived,
  +300 for surviving the whole round (a full-round survivor scores 900).
- Seeker points: +100 per confirmed tag, +50 for the first tag of the round, +25 for a tag in the
  final zone; the Seeker team gets +50 per 5 team tags.
- Win rule: compare AVERAGE points per player per team. Never compare team totals: a simulation
  showed Seekers then never win (50 Hiders vs 5 Seekers). With averages, the break-even point is
  when about half the Hiders are tagged.
- Safety: Stop / "I need help" on every game screen; organiser emergency stop; no physical contact.

## What to build now: a Bluetooth tag-detection prototype (Flutter, iOS + Android)
Goal: find out whether phone-to-phone Bluetooth can tell "within ~5 m" from "further away" well enough
to tag fairly. This is a test tool, not the full game app.

Features:
1. Enter a player number (e.g. 07) and a role (Hider or Seeker).
2. Hider mode: broadcast a BLE advertisement carrying the player number (custom service UUID + data).
3. Seeker mode: scan continuously; list nearby players with smoothed signal strength (RSSI).
4. Pulse button with a 5 s cooldown: scan for ~2 s, then name the strongest player above an
   adjustable RSSI threshold, or "Miss".
5. Calibration mode: pick a distance (1/3/5/8/10 m) and a condition (hand/pocket, indoor/outdoor);
   record readings; export the log as CSV (share sheet).
6. Keep scoring, lobby and organiser features OUT of this app; the web app handles those.

Technical notes:
- Packages: a scanning package (flutter_blue_plus is the usual choice) plus a separate
  peripheral/advertising package for broadcasting; check both are maintained before choosing.
- iOS: add NSBluetoothAlwaysUsageDescription to Info.plist or the app crashes on first BLE use.
  Add bluetooth-central and bluetooth-peripheral background modes only when testing background.
- iOS background limit: a backgrounded iPhone's advertisement drops the local name and moves
  service UUIDs to an "overflow" area that other platforms may not see. Test early whether Android
  Seekers can detect backgrounded iPhone Hiders; design around it (e.g. a "keep the game on
  screen" rule) if not.
- The iOS Simulator has no Bluetooth: all BLE testing is on real phones.
- Android: request the Bluetooth scan/advertise/connect permissions for the phone's Android
  version, and location permission where older versions need it for scanning.

## Constraints
- No paid Apple developer account yet. iPhones are installed from Xcode with a free Apple ID
  ("Personal Team"): each phone plugged into the Mac, apps expire after 7 days, no TestFlight.
  Keep one bundle id, e.g. `sg.massgamesclub.pulseproto`, to avoid free-account app id limits.
- Android builds are installed directly as APKs (no Play account needed).
- Order of work: Android first, then 2–5 iPhones for background-behaviour tests.

## Quick check before calling the prototype done
- [ ] Two Android phones: Hider detected by Seeker, RSSI shown and updating.
- [ ] Pulse respects the 5 s cooldown and picks the strongest player above the threshold.
- [ ] Calibration log exports as CSV with distance, condition, phone models and readings.
- [ ] Builds and runs on at least one iPhone via free provisioning.
- [ ] Background test result for iPhone Hiders written down (detected or not, by which phones).

## Build notes (prototype v0.1)
- See README.md "Decisions, and changes from the plan": universal_ble (not flutter_blue_plus,
  licence), player number inside the service UUID, patched universal_ble for iPhone overflow
  UUIDs, Pulse reads the running scan, iOS background modes on.
- Field-test procedure and results sheet: docs/FIELD_TEST.md.
- Run `flutter test` (46 tests) and `flutter analyze` before changes are called done; CI also
  runs `integration_test/smoke_test.dart` on an iOS Simulator and an Android emulator.
- iPhone testers (Windows + free Apple ID): docs/IPHONE_QUICKSTART.md.
