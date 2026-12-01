# Field test guide

Work through these in order: Android first, then iPhones. Each part ends with a line to fill in.
Before starting, give every phone its own player number and write down its model.

| Player | Phone model | OS version | Role in test |
|---|---|---|---|
| 01 | | | Seeker |
| 07 | | | Hider |
| | | | |

---

## 1. Two Android phones: detection

1. Phone A: player 01, **Seeker**. Phone B: player 07, **Hider**.
2. Stand about 2 m apart. Within a few seconds, phone A should list **07** with a dBm value that
   updates several times a second (the "/s" figure).
3. Walk away slowly. The number should fall (more negative). Past roughly 15–30 m, 07 shows
   "Lost … s ago".

Result: detected yes / no · readings per second: ____ · lost at about ____ m

## 2. Pulse and cooldown

1. Stand 1–2 m from the Hider and tap **PULSE**. The button shows *Listening* for 2 s, then
   **Tagged 07!**.
2. Tap again straight away. Nothing happens until the countdown reaches 0 (5 s from the first tap).
3. With two Hiders (07 close, 12 further), Pulse once. 07 is tagged. Pulse again: 12 is tagged
   if it is above the threshold (07 is skipped as already tagged); otherwise you get a Miss
   naming 12.
4. Walk to 10 m from every Hider and Pulse: expect **Miss**.

Result: cooldown respected yes / no · strongest picked yes / no · notes: ____

## 3. Calibration (the main measurement)

**Set up**
- Mark 1, 3, 5, 8 and 10 m on the ground with a tape measure.
- The Seeker phone stays at 0 m, held at chest height. The Hider stands at each mark facing
  the Seeker.

**Record**
- In **Calibration**: pick the Hider, check its phone model, pick distance and conditions, and
  record **30 s** per run.
- Minimum set, outdoor:
  - 1, 3, 5, 8, 10 m with the Hider phone **in hand**
  - the same five with the phone **in pocket**
- Then repeat indoors if games will be indoors.
- After each block, look at **Which threshold?**:
  - A large share of Pulses at ≤5 m and close to 0% at ≥8 m means Bluetooth can tag fairly
    under those conditions.
  - The red warning means near and far overlap too much.

**Export**
- Tap **Export CSV** and send both files to yourself (email, Drive).

Result: best threshold ____ dBm · hits at ≤5 m ____% · false tags at ≥8 m ____%
(in hand) · ____ / ____% (in pocket)

Things worth trying if near and far overlap:
- Swap which phone is the Hider. Phone models broadcast at different strengths.
- Increase "Readings needed to tag" to 3, or the listening time to 3 s.
- Compare filters: is it pockets that blur the result?

## 4. iPhone build

Install on one iPhone (see README) and check:
- it starts
- it asks for Bluetooth
- as a Hider, an Android Seeker sees its number
- as a Seeker, it sees an Android Hider

Result: builds yes / no · iPhone Hider seen by Android yes / no · iPhone Seeker sees Android
yes / no

## 5. iPhone background test

Use an iPhone **Hider** (screen-on switch **off**) and as many different Seekers as you have:
Android and iPhone.

1. With the Hider app on screen, confirm every Seeker lists the iPhone's number.
2. Press the iPhone's Home button or swipe up, so PulseProto is in the background but the screen
   stays on. Wait 30 s.
3. Lock the iPhone. Wait 30 s.
4. Unlock and open PulseProto. Its log shows the exact times of each step.

On each Seeker, note what happened to that player in each step:
- **listed normally**
- listed with the **iPhone bg** badge
- **Lost**

For calibration numbers, record runs with *Hider app: In background* and *Phone locked*.

| Seeker phone | On screen | Background (screen on) | Locked | Notes |
|---|---|---|---|---|
| | | | | |
| | | | | |

What the outcome means:
- **Android Seekers lose backgrounded iPhones** (expected by Apple's design):
  - either make "keep PulseProto on screen" a game rule for iPhone Hiders (the app already keeps
    the screen awake)
  - or treat the **iPhone bg** detection as good enough, if it holds up in your test
- **iPhone Seekers lose backgrounded iPhones:** check the iPhone Seeker was on screen. The
  patch in `third_party/universal_ble` is what lets an iPhone Seeker read backgrounded iPhones.
- **Locked iPhones disappear everywhere:** iOS may slow or stop advertising when locked; a
  "keep the game on screen" rule is the fix.

Also check: an iPhone that stays in the background for more than ~15 minutes changes its
Bluetooth address. After that, an Android Seeker only recognises it if a pattern was learned
(Seeker → Pulse settings shows "iPhone background patterns learned").
