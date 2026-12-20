# iPhone quick start (Windows PC, free Apple ID)

For a first test with 3–4 iPhones. It takes about an hour the first time.

## 1. Get the app file (on the PC)

1. Open the repository's **Releases** page on GitHub (right-hand side of the repository's main
   page) and pick the newest release, e.g. **v0.1.0**. No sign-in needed.
2. Download **`pulseproto-iphone-unsigned.ipa`**. (`pulseproto-android.apk` is there too.)

Newer, untagged builds are under the **Actions** tab → a green **Build** run → *Artifacts*
(sign-in needed; unzip the download to get the `.ipa`).

**Making a release** (repository owner, about 30 seconds): on GitHub open **Releases** →
**Draft a new release** → *Choose a tag* → type `v0.1.0` → **Create new tag** → **Publish
release**. The Build workflow then runs (about 15 minutes) and attaches the `.ipa` and the APK
to that release by itself.

## 2. Prepare the PC (once)

1. Make a **club Apple ID** at appleid.apple.com (club email, two-factor on). Don't use anyone's
   personal Apple ID: the signing tool asks for its password.
2. Install **iTunes** and **iCloud** for Windows. Use the versions Sideloadly's website links to,
   not the Microsoft Store versions.
3. Install **Sideloadly** from sideloadly.io.

## 3. Install on each iPhone (5–10 minutes each)

| Step | Do this |
|---|---|
| 1 | Check **Settings → General → About**: iOS 15 or newer (iPhone 6s or later). Write down the model. |
| 2 | Plug the iPhone into the PC, unlock it, tap **Trust**. |
| 3 | In Sideloadly, drag in the `.ipa`, type the club Apple ID, press **Start**. Enter the password and 6-digit code when asked. Wait for "Done". |
| 4 | On the iPhone: **Settings → Privacy & Security → Developer Mode → On**, restart. (This switch only appears after step 3.) |
| 5 | **Settings → General → VPN & Device Management** → the club Apple ID → **Trust**. |
| 6 | Open **PulseProto** (dark icon with lime rings and an orange dot). Tap **Allow** for Bluetooth. |
| 7 | Stick a label on the phone with its player number: 01, 02, 03, 04. |

After 7 days the app stops opening. Plug the phone in and press **Start** in Sideloadly again;
saved settings and calibration runs stay.

## 4. First test (15 minutes)

1. Phone 01: number **01**, **Seeker**, Start scanning.
2. Phones 02–04: their numbers, **Hider**, Start broadcasting. Each should say **Broadcasting**.
3. On the Seeker, within a few seconds, 02, 03 and 04 appear with numbers that keep changing
   (about −50 to −90 dBm) and a rate above 1/s.
4. Stand 1–2 m from one Hider and tap **PULSE**: "Tagged 0X!", then a 5 s countdown.
5. Walk about 10 m away from everyone and Pulse: **Miss**.
6. Swap so every phone has been the Seeker once.

Then continue with `docs/FIELD_TEST.md`:
- **Part 3, calibration:** choose the right threshold for your phones.
- **Part 5, background test:** what happens when a Hider presses Home or locks the phone.

## If something goes wrong

| What you see | What to do |
|---|---|
| "Untrusted Developer" when opening the app | Step 5: trust the Apple ID under VPN & Device Management. |
| The app opens and closes immediately | Developer Mode is off (step 4), or the 7 days ran out: re-install with Sideloadly. |
| No Bluetooth question; the app says "Allow Bluetooth for PulseProto in Settings" | Settings → PulseProto → turn **Bluetooth** on, then tap **Try again**. |
| "Turn Bluetooth on" | Settings → Bluetooth → on, then **Try again**. |
| Hider says "Not broadcasting" with an error | Tap **Try again**. If it repeats, send the error text. |
| The Seeker lists nobody | Check both screens are on and the Hider says Broadcasting. Stand within 2 m. Stop and start the Seeker. |
| A Hider shows "Lost" | Too far, or its app went to the background. Keep the Hider app on screen for now. |
| Pulse always says Miss, even close | The threshold is too strict for these phones. Tap **−** a few times (e.g. to −80 dBm), or run calibration. |
| Pulse tags people far away | The threshold is too loose: tap **+** (e.g. to −70 dBm). |
| Anything else | Send a screenshot or the exact message. |
