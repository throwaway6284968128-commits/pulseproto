# PulseProto: Pulse Hunt Bluetooth tag test

A test tool for Mass Games Club. It answers one question: **can one phone tell, over Bluetooth,
whether another phone is within about 5 m or further away, reliably enough to tag fairly?**

It is not the game app. Scoring, lobby, organiser controls and the "I need help" flow stay in
the PLAYGROUND web app.

- **Hider mode** broadcasts this phone's player number.
- **Seeker mode** scans and lists nearby players by signal strength. The **Pulse** button listens
  for 2 s, then tags the strongest player above the threshold, or reports a miss. Then a 5 s
  cooldown starts.
- **Calibration** records signal strength from one Hider at 1/3/5/8/10 m under different
  conditions. It suggests a threshold and exports CSV through the share sheet.

Field-test steps and a results sheet are in [`docs/FIELD_TEST.md`](docs/FIELD_TEST.md).
**Testing with iPhones and a Windows PC?** Start with [`docs/IPHONE_QUICKSTART.md`](docs/IPHONE_QUICKSTART.md).

---

## Install

### Android (start here)

The ready-made APK is `dist/pulseproto-android.apk`. It is a release build signed with a
debug key, which is fine for installing directly.

1. Copy the APK to each phone (USB, Google Drive, chat app) and open it.
2. Allow "Install unknown apps" for whichever app opened it, when Android asks.
3. On first start, allow **Nearby devices** and **Location** when asked. On the Seeker, choose
   **Precise** location and keep the Location switch on: Android withholds Bluetooth scan
   results otherwise (see "Decisions" below). The app never reads or stores your location.

Or install from a computer with `adb`:

```bash
adb install -r dist/pulseproto-android.apk
```

To build it yourself (Flutter 3.50 or newer):

```bash
flutter build apk --release
```

The APK lands in `build/app/outputs/flutter-apk/app-release.apk`.

### iPhone (free Apple ID, no paid account)

You need a Mac with Xcode, and each iPhone connected by cable once a week (apps signed by a
free "Personal Team" expire after 7 days).

1. On the Mac, get the project and run:
   ```bash
   flutter pub get
   ```
2. Open `ios/Runner.xcworkspace` in Xcode.
3. Select the **Runner** target, then **Signing & Capabilities**. Tick *Automatically manage
   signing* and pick your **Personal Team**. Keep the bundle id `sg.massgamesclub.pulseproto`
   (one app id avoids the free-account limit on new ids).
4. Plug in the iPhone, choose it as the run destination, and press Run. The first time:
   - On the iPhone, turn on **Settings → Privacy & Security → Developer Mode** (it restarts).
   - Trust the developer under **Settings → General → VPN & Device Management**.
5. Allow Bluetooth when PulseProto asks.

The iOS Simulator has no Bluetooth: always test on real iPhones.

`Info.plist` already contains `NSBluetoothAlwaysUsageDescription` (without it the app crashes
on first Bluetooth use) and the `bluetooth-central` / `bluetooth-peripheral` background modes
for the background test.

### iPhone without a Mac (free)

GitHub builds the iPhone app on its cloud Macs (`.github/workflows/build.yml`). You sign and
install it from a **Windows PC** with a free Apple ID.

**Get the file**
1. Push to `main` on GitHub, or open the **Actions** tab → **Build** → **Run workflow**.
2. When the run is green, open it and download **pulseproto-iphone-unsigned** under
   *Artifacts*, then unzip it to get `pulseproto-iphone-unsigned.ipa`. The APK for Android is
   next to it.
3. Pushing a tag such as `v0.2` also attaches both files to a GitHub Release.

**Install it (Windows)**
1. Create a separate Apple ID for the club. The signing tool needs its password; don't use
   anyone's personal Apple ID.
2. Install Apple's **iTunes** and **iCloud** for Windows, then **Sideloadly** (or AltStore's
   AltServer). Each tool's website says which iTunes/iCloud versions it needs.
3. Plug in the iPhone, unlock it and tap *Trust*.
4. In Sideloadly, pick the `.ipa` file, enter the club Apple ID and press Start.
5. On the iPhone:
   - turn on **Settings → Privacy & Security → Developer Mode** (the phone restarts)
   - trust the Apple ID under **Settings → General → VPN & Device Management**
6. Open PulseProto and allow Bluetooth.

The free Apple ID limits still apply:
- The app stops opening after **7 days**; sign it again the same way. AltStore can do this over
  Wi-Fi while the PC is on.
- At most **3** of your own apps per iPhone.
- This installs on test phones only. Publishing through TestFlight or the App Store needs the
  paid Apple Developer account.

### Demo mode (no phones needed)

```bash
flutter run --dart-define=SIM=true
```

This runs with four pretend Hiders, so you can try the screens on one phone or an emulator. A
web build always runs in demo mode:

```bash
flutter build web
```

Nothing measured in demo mode is real.

---

## How to use

1. Enter a **player number** (1–99, shown as `07`) and pick **Hider** or **Seeker**.
2. **Hider:** shows the big number and "Broadcasting". Leave *Keep screen on* switched on
   during play. The log at the bottom records when the app went to the background and came
   back, for the background test.
3. **Seeker:** players appear strongest first. Each row shows:
   - the smoothed signal (median of the last 2 s)
   - the last raw reading and readings per second
   - the phone model (Android Hiders only)
   - an **in range** badge when the signal is at or above the threshold
   - an **iPhone bg** badge when the Hider is a backgrounded iPhone

   Set the threshold with − / + or the slider. Tap **PULSE** to tag.
4. **Calibration:** open it from the home screen, or from the ruler icon on the Seeker screen.
   1. Pick the Hider being measured, then the distance and conditions.
   2. Tap **Record**. Runs are saved on the phone as you go and survive closing the app.
   3. **Which threshold?** cuts every run into 2-second Pulses and finds the threshold that
      tags the most Pulses at 5 m or closer and the fewest at 8 m or further.
   4. **Use … dBm for Pulse** applies it.
   5. **Export CSV** shares two files: every reading, and one summary line per run.

### CSV columns (raw readings file)

| Column | Meaning |
|---|---|
| `run_id` | One recording session |
| `timestamp_utc`, `ms_since_run_start` | When the reading arrived |
| `seeker_player`, `seeker_model`, `seeker_os` | The measuring phone (filled in automatically) |
| `target_player`, `hider_model` | The Hider. Android Hiders send their model; iPhones are typed in once and remembered. |
| `distance_m`, `holding`, `place`, `hider_state`, `note` | Conditions chosen for the run |
| `rssi_dbm` | Signal strength. Empty means the Hider was **not detected** during that run. |
| `device_id` | Bluetooth address (Android) or per-phone id (iPhone) of the Hider |
| `id_source` | How it was identified: `uuid`, `name`, or `ios-background` |

---

## Decisions, and changes from the plan

These are the places where I changed or added to the brief in `CLAUDE.md`, and why.

1. **One Bluetooth package, not two.** The plan named `flutter_blue_plus` plus a separate
   advertising package. Since 2025 `flutter_blue_plus` has its own licence:
   - free only for personal use, registered nonprofits and schools
   - a paid commercial licence for any for-profit organisation
   - a "build-time licence ping" that sends the app name to its author

   I used **`universal_ble`** instead (BSD-3, actively maintained, version 3.4.2 from Nov 2026).
   It scans *and* advertises on Android and iOS, so one package covers both modes. If the club
   is a registered nonprofit, `flutter_blue_plus` would also be an option.
2. **Player number inside the service UUID** (`4d47c0de-7075-6c73-6568-756e7400NNNN`, last 4
   digits = player number). The plan said "custom service UUID + data", but iPhones cannot
   broadcast service data or manufacturer data, and a backgrounded iPhone drops its name too. A
   per-player UUID works on both platforms and survives backgrounding. iPhones also send the
   name `PH07` while on screen.
3. **A small patch to `universal_ble` for iPhone Seekers** (vendored in
   `third_party/universal_ble`, details in `PULSEPROTO_PATCH.md`). A backgrounded iPhone
   advertises its UUID only in Apple's "overflow area". CoreBluetooth passes those UUIDs to an
   iPhone that scans for them, but the plugin ignored that field. It is a one-line Swift change.
4. **Android Seekers and backgrounded iPhones.** Android can't read the overflow UUID, but it
   does receive the overflow advert, from the same Bluetooth address the iPhone used while on
   screen. So a Hider that was seen on screen first is followed into the background
   (`iPhone bg` badge). As an experiment, the app also learns each player's overflow bit
   pattern, so it can recognise them after the address changes. Whether this works on real
   phones is exactly what the background test must show.
5. **The Pulse reuses the running scan.** It doesn't start a new 2-second scan. Android quietly
   blocks apps that start more than 5 scans in 30 s, which a Seeker pulsing every 5 s would hit
   within a minute. The Pulse uses readings that arrive in the 2 s after the tap.
   - A player needs at least 2 readings to be tagged, so one lucky reading can't tag.
   - The median is used, not the average, so the odd spike or body-blocked dip is ignored.
   - Both the minimum readings and the listening time are adjustable in Pulse settings.
6. **Players already tagged are skipped** by the next Pulse (with a Reset button). This is
   test-session convenience only; real game state lives in the web app.
7. **Precise location on Android 12+ too.** Declaring Bluetooth scanning as
   "never for location" makes Android hide some adverts from the app, including the iPhone
   overflow adverts we need. Without that flag, Android only delivers scan results with
   *precise* location granted and the Location switch on, so the Seeker checks both and says
   what to fix.
8. **iOS background modes are on from the start**, because the background test is part of
   "done". Remove them before any App Store submission if they are not needed.
9. **Calibration additions:**
   - a "Hider app: on screen / in background / phone locked" condition, so the background test
     uses the same tool
   - an optional note per run
   - automatic phone models
   - a second, summary CSV
   - the threshold analysis
10. **Safety:** every Hider and Seeker screen has a **Stop** button that ends broadcasting or
    scanning immediately. "I need help" and the organiser emergency stop are not duplicated
    here: this test app has no link to organisers, and the web app has both.
11. Android builds need **compileSdk 37** (required by the current `permission_handler`). This
    does not change which phones can install it: Android 7.0 and newer.

---

## What was tested, and what still needs real phones

There is no Bluetooth hardware or Mac where this was built, so:

**Verified here**
- 49 automated tests: `flutter test`, including every screen on the smallest iPhone (320 × 568) at normal and large text sizes.
  - The logic tests cover player-number encoding, advert decoding (including the iPhone
    background cases), smoothing, Pulse selection, cooldown, threshold analysis, CSV escaping,
    and the Android scan-start limit.
  - The UI tests drive every screen with simulated Bluetooth on a phone-sized screen. They check
    the Pulse timing (listen 2 s, tag, 5 s cooldown, skip tagged, miss), threshold changes, the
    Hider log, permission problems, a full calibration session with CSV export, deleting runs,
    and dark mode.
- `flutter analyze`: no issues.
- On every push, GitHub also launches the **real app** on an iOS Simulator and an Android
  emulator (`integration_test/smoke_test.dart`). It opens Seeker (with a Pulse), Hider and
  Calibration, and checks each one reaches a settled state, scanning/broadcasting or a readable
  "Bluetooth isn't ready" card, without crashing or hanging. Results are in the run's summary.
- An independent review of the real-Bluetooth code (which can't run here) against the plugin's
  Android and iOS source. Its findings were fixed:
  - the iPhone permission prompt never appearing
  - "Approximate" location silently blocking Android scans
  - scans restarting after leaving the screen
  - Android "already advertising" errors
  - ambiguous iPhone background UUIDs
- The Android release APK builds. Its merged manifest has the right permissions for Android
  7–16.
- Screens were reviewed in light and dark mode at 360 × 780.

**Not verified (needs real phones)**
- Everything in the "Quick check" list in `CLAUDE.md`: real detection, real RSSI, the
  share sheet, the iPhone build, and the background behaviour.
- The iOS build. It was never compiled here; the Swift patch is 4 lines and was reviewed by eye.
  The first Xcode build will confirm it.

## Project layout

```
lib/core/       pure logic, no Flutter: player ids, decoding, smoothing, Pulse, calibration
lib/ble/        Bluetooth: real (universal_ble) and simulated
lib/app/        Seeker and Hider controllers
lib/ui/         screens
lib/services/   settings, device info, calibration storage, CSV export
test/           unit and widget tests
third_party/    patched universal_ble
docs/           field-test guide
```
