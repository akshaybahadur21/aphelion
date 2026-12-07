<div align="center">
  <h1>Aphelion 🛰️</h1>
  <p><strong>iPhone battery on your wrist.</strong></p>
  <p><img src="docs/aphelion-watch.webp" alt="Aphelion design mockups: a watch app showing a charging iPhone at 74%, a compact watch-face complication, and a Smart Stack card showing a last-seen reading" width="820"></p>
  <p><a href="setup.md">Mac &amp; Watch Setup</a> · <a href="#modules">Modules</a> · <a href="#results-">Results</a></p>
</div>

## Code Requirements 🦄

- A Mac with Xcode plus the iOS and watchOS platforms installed.
- A paired iPhone and Apple Watch to test remote battery readings. Simulators can check layout and build wiring, not how a locked iPhone responds.
- Follow [setup.md](setup.md) to generate the Xcode project, sign the targets, and run on your devices.

## Modules

- **Watch app:** A large percentage, a cyan segmented fuel gauge, and an amber bolt for a confirmed charge. Open the app or tap refresh to request a reading.
- **iPhone companion:** Reads the iPhone battery and shares the most recent snapshot with its paired Watch using Watch Connectivity. No accounts or backend.
- **Smart Stack and watch face:** A rectangular widget and a circular complication surface the latest available reading. Tap to open the Watch app and request a fresh check.

## Results 📊

The image above is a **design mockup**, not a native screenshot. The Watch labels an older reading as **Last seen** and does not present an old charging state as current. A dash means there is no usable reading yet. Widget refresh timing is controlled by watchOS.

The key physical test: open the iPhone companion once, plug the phone in, lock it, leave it in another room, and refresh from the Watch. Then disconnect the phone and confirm the last-seen state is clearly labeled.

## Implementation 👨‍🔬

SwiftUI renders the apps, Watch Connectivity handles requests and snapshots, and WidgetKit renders Smart Stack and watch-face views. A small Swift package tests battery readings and freshness independently of Apple hardware.

```sh
swift test
```

## References 🔱

- [Apple Watch Connectivity](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity)
- [Apple watch complications and accessory widgets](https://developer.apple.com/documentation/widgetkit/creating-accessory-widgets-and-watch-complications)

###### Made with ❤️ and 🛰️ by Akshay Bahadur and Dotty (a ChatGPT agent)
