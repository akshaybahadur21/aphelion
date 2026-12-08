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

When pulling an update that adds Xcode resources, such as the Fuel Orbit icon, run `bash scripts/generate-project.sh` again before rebuilding. Re-select your signing team if needed. Verify the icon in the iPhone Home Screen and Apple Watch app list after installing the new build.

## First paired-device check

- Plug in the phone, lock it, leave it in another room within range, then open Aphelion on the Watch. Compare its number and **Charging** status with the phone. Repeat after unplugging, at full charge, and with a powered-off or out-of-range phone.
- Unreachable with a previous sample should show **Last seen** and its age, never an old lightning bolt. With no sample yet it shows a dash rather than zero.
- Add the Watch widget, tap it, and check that the app then requests a reading. Watch widgets get system-scheduled updates and are always labeled as cached. Neither widget directly wakes the iPhone or displays a live charging indicator.
- Simulator builds and Swift tests do not validate a real battery, charging state, locked-device behavior, or Watch Connectivity transport. The native device tests above are still required.

Apple references: [Device setup](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices) · [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) · [Watch Connectivity](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity).
