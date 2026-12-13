# Aphelion Setup 🖥️

## On a Mac

1. Install Xcode 16 or newer with iOS and watchOS platform support. Have an iPhone on iOS 17+ and its paired Apple Watch on watchOS 10+ for real readings.
2. Clone the repository. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) (e.g. `brew install xcodegen`), then run:

   ```sh
   bash scripts/generate-project.sh
   open Aphelion.xcodeproj
   ```

3. In Xcode, set the same team in **Signing & Capabilities** for **Aphelion**, **AphelionWatch**, and **AphelionWidgets**. The two Watch targets need the same registered **App Group**, `group.com.akshaybahadur.aphelion`, to share the latest battery snapshot. The phone target does not use the group. If provisioning rejects those identifiers, update all three related bundle identifiers, `WKCompanionAppBundleIdentifier`, and both App Group entries in `project.yml`; change the group constant in `Sources/AphelionCore/BatteryReading.swift` to match and regenerate. A team unable to provision App Groups cannot test the shared complication cache using that team.
4. Connect and trust your iPhone and wait for Xcode to recognize the pair. Enable **Settings → Privacy & Security → Developer Mode** on the iPhone and Watch; restart and confirm when prompted. Select **Aphelion** and the physical iPhone in Xcode and run. Install the companion through the iPhone Watch app if it is not installed automatically. Open Aphelion once on the iPhone, then open it on the Watch.
5. Edit a watch face and choose **Aphelion → iPhone Battery** for a compatible circular slot, or add the rectangular widget to Smart Stack. Both display a cached reading and open the Watch app to request a new sample.

When pulling an update that changes Xcode resources or capabilities, including the iPhone background refresh change, run `bash scripts/generate-project.sh` again before rebuilding. Re-select your signing team if needed. Verify the icon in the iPhone Home Screen and Apple Watch app list after installing the new build.

## Battery refresh settings

On the Watch, open Aphelion and tap the gear. **While open** can check every 15 seconds, every 30 seconds, or only when you open the app. The refresh button still works in all modes. **Watch face** requests a separate background check every 15, 30, or 60 minutes, or Off. The watch-face value is a preference, not a deadline: iOS and watchOS control background execution, and WidgetKit controls redraws. Keep the complication on your active face; it shows the last successful iPhone reading when a new check is unavailable. The generated iPhone project includes Background Fetch. Make sure Background App Refresh is enabled for Aphelion on the iPhone and Watch; leave the apps normally rather than force-quitting them for the test.

## First paired-device check

- Plug in the phone, lock it, leave it in another room within range, then open Aphelion on the Watch. Compare its number and **Charging** status with the phone. Repeat after unplugging, at full charge, and with a powered-off or out-of-range phone.
- Unreachable with a previous sample should show **Last seen** and its age, never an old lightning bolt. With no sample yet it shows a dash rather than zero.
- With Aphelion visible, leave the Watch raised and plug or unplug the paired iPhone. Test the 15-second and 30-second in-app settings without tapping refresh. Switch to On open only, repeat, then reopen Aphelion or tap refresh. Turning the wrist down or leaving Aphelion must stop its foreground timer.
- Install the updated iPhone and Watch apps, launch each once from its Home Screen, and stop the Xcode debugger before testing in the background. Add iPhone Battery to the active watch face and to Smart Stack; set Watch face to 15 minutes. Note the Smart Stack reading time, return to the watch face, and leave the iPhone locked and nearby. Don't tap the complication or relaunch either app. After allowing at least a few refresh opportunities, check the age in Smart Stack again without tapping it. A newer timestamp confirms a new background reading even if the rounded percentage didn't move. Only after observing the face, open **Refresh → Background status**. “Watch woke” means watchOS delivered a scheduled task; “Reading saved” is the sample time of a newer reading saved to the shared cache in the background. A phone-initiated delivery can advance “Reading saved” without advancing “Watch woke.” If the latter advances but the face stayed old, it points to the WidgetKit redraw rather than the phone round trip. iOS and watchOS may defer or skip a requested wake, so one missed 15-minute mark is not a failure.
- Repeat with the phone out of range and then bring it back. Confirm the old timestamp stays unchanged until a real new sample is delivered. Off stops new scheduled Watch requests and cancels future iPhone background checks once the preference reaches the phone. The Watch cancels undelivered requests when possible; passive updates and opening the app can still refresh the cache. Console logs for the Watch app’s `battery-refresh` category distinguish a granted wake, a queued request, and a shared snapshot saved for WidgetKit.
- Inspect Fuel Arc on Infograph's left subdial. Check that the number and phone glyph are legible at 100%, and repeat with a tinted face. A recent reading fills the arc; an older one keeps the percent and phone glyph but shows a clock without a filled arc. With no reading, look for a dash. watchOS can defer that visual transition.
- Plug in the iPhone, tap the complication to request a reading, and return to the watch face. Look for the pale-lavender bolt next to the phone glyph after a confirmed charging reading. Unplug, resample, and check that it disappears. With no newer reading, it is scheduled to disappear after five minutes, subject to watchOS redraw timing.
- In Smart Stack, check that the Eclipse card fits the percentage and last-seen line, including at 100% and with no saved sample. Tap the card or the circular complication and check that the app requests a reading. Both use the shared cache; neither runs its own timer or guarantees live charging status.
- Simulator builds and Swift tests do not validate a real battery, charging state, locked-device behavior, or Watch Connectivity transport. The native device tests above are still required.

Apple references: [Device setup](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices) · [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) · [Watch Connectivity](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity).
