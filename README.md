# AW Bridge: Android phone to Apple Watch over Bluetooth LE

Shows Google Maps turn-by-turn directions and Android notifications on an Apple
Watch, straight from an Android phone. No root, no jailbreak, and the watch stays
paired with its iPhone.

Built for a Xiaomi Mi 10 and an Apple Watch Series 4 on watchOS 9.6.3. Nothing in
it is specific to those two: any Android 8+ phone with BLE advertising and any
watch on watchOS 9+ should behave the same.

## What it does

- **Live map** on the watch with the phone position in the middle. The phone
  sends its GPS fix every second and relays map tiles, which the watch caches.
  Tiles are cut from double resolution (512 pixel) OpenStreetMap tiles hosted
  by FAU Erlangen and sent as exact copies, so they are drawn pixel for pixel
  on the watch screen. The crown zooms. Four small buttons: drag mode (move
  the map with a finger to look ahead), back to my position, compass (north
  up, or direction of travel up) and crown mode (zoom or turn the map freely).
  A turned map is resampled, so it is a little softer than north up.
- **Route and turns**: share a place from Google Maps to AW Bridge (or type it
  in the app). The route line is drawn in blue on the map and shrinks as you
  ride: the road already travelled is no longer drawn. The watch lists the
  next three turns of that route with their distances, and Google Maps is
  started navigating (two-wheeler) to the same place. Routing is done on
  OpenStreetMap data with a motorbike profile, because Google Maps does not
  expose its own route. The next turn is a slim bar at the bottom of the map,
  and while moving the position sits below the middle so more road ahead shows.
- **Google Maps alone**: pressing Start in Google Maps shows its next turn on
  the watch, but no route line (Google does not publish its route). Turns
  tap the wrist and never cover the map. A destination left over from an
  earlier trip is dropped when Google Maps is clearly heading somewhere else.
- **Notifications**: the watch mirrors the phone list: app, title, full text,
  time. Each new one taps the wrist and is shown full screen over the app,
  and is also handed to watchOS as a normal notification for when the watch
  face or another app is in front. Removing one on either side removes it on the other, and the
  whole list is resent after a reconnect so nothing is lost.
- **Without the phone** (phone out of battery, switched off or out of
  range): the watch switches to its own GPS by itself and keeps showing the
  map, the route and where you are. Map tiles are only there for places
  saved beforehand. On the status page, under "Without the phone":
  - "Download map around here (5 km)" or "Download map along the route" saves map
    tiles (crown zoom 13 to 16, closer zooms are magnified) in storage watchOS
    does not clear. A 5 km area is roughly 1,500 tiles and 20 to 40 MB, and
    takes a while over Bluetooth: keep the app open next to the phone.
  - The watch records the road travelled on this trip (orange line once the
    phone is gone). "Way back to the start" turns it into a route back to
    where the trip began, with the distance left at the top.
  - The last route is kept on the watch, so it survives the phone dying and
    the app restarting. Without the phone there are no new routes and no turn
    instructions, only the line, the distance left and your position.
- **Find my phone** from the watch.
- **Dark map** by default (status page: "Dark map"): on the watch's OLED
  screen black pixels use no power, and OpenStreetMap is mostly white. The
  link itself is never cut to save power: the phone keeps advertising and
  sending, and the watch keeps searching until it finds the phone.

## How it works

```
Google Maps notification, GPS, notifications, map tiles
        |
   Android app  (BLE peripheral, GATT server)
        |  Bluetooth LE, custom service, encrypted after pairing
   watchOS app  (BLE central, CoreBluetooth)
        |
   wrist: map, route, next turn, notifications, haptic tap
```

- **Android app** (`android/`): a foreground service advertises a custom BLE
  service. A notification listener reads the Google Maps navigation
  notification and every other notification. The service also streams the
  position, fetches map tiles and plans routes for the watch, which has no
  internet of its own.
- **watchOS app** (`apple/Watch`): connects to the phone as a BLE central and
  shows the map, the route, the current maneuver and the notification list.
- **iPhone host app** (`apple/Host`): an empty shell. watchOS apps can only be
  installed through the paired iPhone, so the watch app ships inside it. The
  iPhone is not involved once the watch app is installed.

The wire format is in [`android/app/src/main/java/dev/awbridge/Protocol.kt`](android/app/src/main/java/dev/awbridge/Protocol.kt).

Map tiles come from the OpenStreetMap tile server and routes from the public
Valhalla server run by FOSSGIS; place names are looked up with Photon and
Nominatim. Map data (c) OpenStreetMap contributors. These are shared community
services: this app only asks for what is on screen and caches it.

## Install

Download both files from the [latest release](../../releases/latest).

### Android phone

1. Install `AWBridge.apk` (allow installing from unknown sources).
2. Open the app and press the buttons in order: grant Bluetooth and location,
   allow notification access, start the bridge.
3. Press buttons 4 and 5 as well: exempt the app from battery optimisation and,
   on MIUI / HyperOS, set its battery saver to **No restrictions** and turn on
   **Autostart**. Without this the system cuts the app's network once the phone
   is in a pocket, and the watch gets no map tiles and no new routes. The
   status lines at the top of the app ("Background", "Network") show whether it worked.

Some internet providers refuse to resolve `openstreetmap.org` (seen on Viettel
in Vietnam). The app notices the failed lookup, asks a public resolver over
HTTPS (1.1.1.1, 8.8.8.8) for the address and fetches the tiles from there, so
no DNS setting has to be changed on the phone.

### Apple Watch (through its iPhone)

The IPA is unsigned. Sign and install it with your own Apple ID from a computer.
On Windows the tool that handles the watch part is
[WatchBridge](https://github.com/AdminZachary/WatchBridge) (unrelated project,
similar name). It needs iTunes or the Apple Devices app for the USB driver.

1. Connect the iPhone by cable, open WatchBridge, pick the iPhone.
2. Pair the watch in WatchBridge and accept the trust prompt on the watch. Ask
   it to show the Developer Mode switch, then on the watch: Settings > Privacy &
   Security > Developer Mode > on, restart, confirm.
3. On the iPhone: Settings > Privacy & Security > Developer Mode > on, restart.
4. Sign in with your Apple ID in WatchBridge, choose `AWBridge.ipa`, sign and
   install. It installs the iPhone host first, then the watch app.
5. On the iPhone: Settings > General > VPN & Device Management > trust your
   Apple ID.

[Sideloadly](https://sideloadly.io) also works on some setups (turn off
automatic bundle ID). If its log says the watch app was stripped from the IPA,
use WatchBridge.

With a free Apple ID the signature lasts 7 days. WatchBridge can re-sign
automatically before it expires.

## Use

1. Start the bridge on the phone, open AW Bridge on the watch. The first time
   both ask to pair over Bluetooth: accept on both. The watch shows
   "Connected" on the last page.
2. Press "Send a test turn to the watch" on the phone to check the link.
3. The first page is the live map. For a route, open a place in Google Maps,
   tap Share and pick AW Bridge. A dropped pin always works; a named place is
   looked up by name and can miss.

## When the link drops

Both apps say why. On the phone, the log has a line like
`Watch disconnected after 240s (closed by the watch, code 19; link timeout was 5000 ms)`.
On the watch, the last page lists the latest drops with the time, the system's
reason and how long the link had been up.

- **Code 8** on the phone, "timed out" on the watch: packets stopped arriving.
  The watch picks the link timing, and Apple devices start with a timeout of
  under a second, so the phone asks for 5 seconds right after connecting; the
  log line
  `Link timing: ... survives 5000 ms of silence` shows the watch agreed. If
  that line never appears, the watch refused and short gaps still drop it.
- **Code 19**, or "Closed by watchOS while the app was asleep" on the watch:
  the watch ended it. watchOS does that when the app is suspended, which
  means no background session was running ("Keep running in background" on
  the last page, and the note under it).
- **Code 22**: the phone ended it. Usually the phone's system stopped the app;
  see buttons 4 and 5.

## Limits

- watchOS only lets an app keep a Bluetooth link while it is on screen or
  holding a background session. The app starts a session by itself when
  navigation begins. One session lasts at most an hour; reopen the app to start
  another.
- Forwarded notifications only arrive while the watch app is running like that.
  This is not a replacement for system notification mirroring.
- The link is encrypted and needs Bluetooth pairing ("Encrypt the link", on by
  default). Notifications are only forwarded over an encrypted link.
- The route comes from an open routing engine without live traffic, so it can
  differ from the route Google Maps would choose.
- A new map area takes several seconds to load over Bluetooth the first time.
- The watch's GPS uses a lot of power: a Series 4 lasts a few hours with it
  on. It only runs while the phone is not sending a position, and with the
  wrist down only while there is a route or the watch moved in the last ten
  minutes. The app asks for location access the first time it is opened;
  allow it.
- The road travelled is recorded from whatever position the watch has. While
  the phone is alive and the screen is off with no route, the phone sends
  none, so that stretch shows as a straight line. Once the phone is gone the
  watch's own GPS records every few metres.
- Saved map areas come from free community tile servers. Save the areas you
  need (home, a trip), not whole regions.
- Google Maps "Live Updates" notifications (Android 16) hide the text this app
  reads. Turn Live Updates off for Maps if directions stop showing.

## Build

Everything is built by GitHub Actions (`.github/workflows/build.yml`): the APK on
Linux, the watch app on macOS with XcodeGen and `xcodebuild`, unsigned.
