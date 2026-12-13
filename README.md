<div align="center">
  <img src="Design/aphelion-app-icon.svg" alt="Aphelion launcher icon, a lilac battery circled by a satellite orbit" width="84">
  <h1>Aphelion 🛰️</h1>
  <p><strong>iPhone battery on your wrist.</strong></p>
  <p><img src="docs/aphelion-eclipse-devices.webp" alt="Aphelion in Eclipse purple on a graphite iPhone and a titanium Apple Watch, both showing a charging iPhone at 74 percent" width="880"><br><em>Product mockup with sample data, not a device screenshot.</em></p>
  <p><a href="setup.md">Mac &amp; Watch Setup</a> · <a href="#modules">Modules</a> · <a href="#results-">Results</a></p>
</div>

## Code Requirements 🦄

- A Mac with Xcode plus the iOS and watchOS platforms installed.
- A paired iPhone and Apple Watch to test remote battery readings. Simulators can check layout and build wiring, not how a locked iPhone responds.
- Follow [setup.md](setup.md) to generate the Xcode project, sign the targets, and run on your devices.

## Modules

- **Watch app:** A large percentage, a muted Eclipse crescent, a lilac fuel gauge, and a bolt for a confirmed charge. Open the app or tap refresh to request a reading. In **Refresh settings** (gear), pick 15 seconds (default), 30 seconds, or On open only. Foreground polling pauses when the Watch dims or you leave Aphelion.
- **iPhone companion:** The Eclipse screen shows the battery level, last sample, and paired Watch status. The companion shares battery snapshots with Watch Connectivity. No accounts or backend.
- **Smart Stack and watch face:** The rectangular Eclipse card shows the latest stored reading and its age. The circular Fuel Arc uses the same lilac accent in full color, while tinted faces can use the watch face’s color. Tap to open the Watch app and request a fresh check. Set a separate preferred watch-face refresh interval: 15, 30 (default), or 60 minutes, or Off. The same cached reading feeds both the watch face and Smart Stack.

## Results 📊

### Eclipse Smart Stack and Fuel Arc

<p align="center"><img src="docs/aphelion-eclipse-watch-glances.webp" alt="Apple Watch product mockups: a lilac circular battery complication on an analog face and an Eclipse Smart Stack card showing a 74 percent reading from two minutes ago" width="880"><br><em>Illustrative watch face and Smart Stack, not device screenshots.</em></p>

**Smart Stack:** The crescent stays on the right. The percentage and last-seen time stay on the left, and tapping the card opens Aphelion to request a new reading.

**Fuel Arc:** The circular slot gives the percentage and phone icon their own space. A pale-lavender bolt appears beside the phone if an iPhone snapshot less than five minutes old reports charging. The bolt ages out separately from the percentage and does not trigger another battery check. After the preferred watch-face interval (30 minutes if Off), the last percentage stays visible with a clock badge instead of a filled arc. With no reading, the face shows a dash. watchOS controls when it redraws; the complication is a snapshot, not a live charging monitor.

### Fresh reading vs. last seen in the Watch app

<p align="center"><img src="docs/aphelion-eclipse-watch-readings.webp" alt="Side-by-side Apple Watch product mockups showing a fresh charging reading at 74 percent and a muted 74 percent reading last seen 12 minutes ago" width="880"><br><em>Product mockups with sample data, not device screenshots.</em></p>

- **Fresh:** A recent iPhone reading restores the lilac accent, whether it came from tapping Refresh or from an automatic update. The pale-lavender bolt appears only when the fresh sample reports charging.
- **Last seen:** When there’s no recent sample, Aphelion keeps the previous percentage, shows how old it is, and removes the bolt. A failed check doesn’t turn a still-recent sample gray or make an older one look fresh. A dash means there is no reading yet.

When watchOS grants a scheduled background refresh, Aphelion asks the paired iPhone for a new reading. If the phone can't reply immediately, Aphelion queues a single request. The iPhone samples on delivery and sends the snapshot back, with a regular queued reply when the priority complication path is unavailable. A fresh sample can restore a gray watch-face arc even when the percentage hasn’t changed. The iPhone also requests its own background wake using the Watch preference. When iOS grants one, it can sample and push a reading without waiting for a Watch request. WidgetKit can re-read the Watch cache if a redraw request was deferred. None of these mechanisms guarantees a refresh time. A redraw never changes the original sample timestamp. **Refresh → Background status** shows when watchOS granted a background check and when Aphelion last saved a background reading.

To test without touching the complication, put it on your active face, leave Aphelion, and lock the nearby iPhone. After a background opportunity, look for a newer reading in Smart Stack without tapping the card. See [setup.md](setup.md) for the paired-device check.

## Implementation 👨‍🔬

SwiftUI renders the apps, Watch Connectivity handles requests and snapshots, and WidgetKit renders Smart Stack and watch-face views. Eclipse uses one shared palette: midnight `#090713`, panel `#1B142C`, lilac `#C7B0FF`, and a pale-lavender charging bolt `#E3D6FF`. A small Swift package tests battery readings and freshness independently of Apple hardware.

```sh
swift test
```

## V2 ideas

### Connected device batteries

Parked until the iPhone complication has been tested on a paired Watch with the phone locked and Aphelion closed.

- Add an optional **Devices** screen for iPhone, Apple Watch, and supported accessories. The current complication remains iPhone-only; consider separately selectable devices later where readings are reliable. Fuel Arc can swap the device glyph without changing the layout.
- Read the Watch’s own battery via WatchKit. Prototype one Bluetooth accessory that exposes the [standard Battery Service](https://www.bluetooth.com/specifications/specs/battery-service/) before expanding compatibility.
- Show when each device was last read. Never pass off a cached percentage as a live reading.
- Leave AirPods (including the charging case) out of scope unless a documented public API can reliably read their battery levels.

## References 🔱

- [Apple Watch Connectivity](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity)
- [Apple Watch background refresh tasks](https://developer.apple.com/documentation/watchkit/wkapplicationrefreshbackgroundtask)
- [Apple watch complications and accessory widgets](https://developer.apple.com/documentation/widgetkit/creating-accessory-widgets-and-watch-complications)

###### Made with ❤️ and 🛰️ by Akshay Bahadur and Dotty (a ChatGPT agent)
