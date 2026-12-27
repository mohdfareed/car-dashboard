# Car Dashboard

Car Dashboard is a native iPhone app for monitoring live vehicle data and
reading diagnostic trouble codes through an OBD-II adapter.
It requires iOS 27.0 or later.

## Using the app

Open the app to connect to an **OBDLink CX**. Tap **Try Simulation** for
sample data, including in the simulator. Tap the vehicle name to choose
City, Highway or Idle, simulate a check engine light, or end simulation.
Returning from the background always starts in adapter mode.

**Dashboard tiles** show readings inside the app. Use **Edit Dashboard**
to choose and arrange them.

**Vehicle Overview** is a large iOS Home Screen widget. It shows the latest
saved summary and how old it is. On iPhone, only real readings appear.
In the iOS Simulator, tap **Try Simulation** and go Home to see a separate
preview labeled **Simulation**. Choose **End Simulation** to clear the preview.

### Connecting to a 2010 Toyota Camry 3.5L V6

1. While parked, plug in the CX and turn the ignition on. Close other apps
   connected to the adapter.
2. Allow Bluetooth. Tap the vehicle name, choose **2010 Toyota Camry V6 (US)**
   and select your CX. Accept pairing within
   [five minutes of powering on the adapter](https://support.obdlink.com/support/solutions/articles/43000746707-obdlink-cx-adapter-notes).
3. Wait for **Live**. A dash means there is no current reading. The app
   retries the saved adapter while open. **Forget Adapter** clears the
   saved connection and the Home Screen summary.

Use the car’s instruments for driving. In **All → Trouble Codes**, tap
**Read Codes** to request a standard freeze frame for a stored fault.
Review the report before sharing it. The app never clears codes. It does
not query Toyota-specific modules such as ABS, airbags or tire pressure.

### Trips and range

Choose **Edit Dashboard → Calculated** to add supported measurements.
A trip covers the current connection. Tap a trip reading to reset it.
Distance needs speed. Fuel used needs fuel rate. The Camry profile can
estimate fuel use from mass airflow if the car omits fuel rate. This
assumes gasoline at a 14.7 air–fuel ratio and 745 g/L. Fuel blends, cold
starts and coasting affect accuracy. Enter a price per liter or US gallon
in **Settings** for trip cost.

The [US Camry manual](https://cdn.dealereprocess.org/cdn/servicemanuals/toyota/2010-camry.pdf#page=506)
lists a 70 L tank. Fuel remaining needs a tank capacity and a reported
fuel level. Generic OBD-II assumes no capacity. Range multiplies remaining
fuel by the trip’s distance per liter, including fuel consumed at idle.
Economy and range need 100 m and 5 mL of paired samples. Early estimates
can vary widely. No reserve is deducted. Use the car’s gauge for refueling.

The [privacy policy](CarDashboard/Resources/Privacy.md) appears in Settings → About.

## Dependencies

- Xcode 27.3 with the iOS Simulator runtime
- typos for spelling checks (`brew install typos-cli`)
- xcode-build-server v1.3.0 (optional, `brew install xcode-build-server`)
- Fastlane 2.243.0 (optional, `brew install fastlane`)

## Architecture

SwiftUI observes a shared vehicle session. Both sources supply readings
in the same units. Display conversions happen at the view boundary.

```mermaid
flowchart LR
    CX[OBDLink CX] -->|Core Bluetooth| OBD[OBD-II reader]
    OBD --> Session[Vehicle session]
    Simulation --> Session
    Session --> Dashboard
    Session --> All
    Session -->|Last real summary| Widget[Vehicle Overview]
```

The [reader](CarDashboard/Sources/OBD) handles 11-bit CAN responses, discovers
supported parameters and prioritizes dashboard readings. It uses standard
OBD-II services 01, 02, 03, 07 and 0A. No third-party packages are required.

## Development

Open `CarDashboard.xcodeproj` and select the shared `CarDashboard` scheme.
To install locally, select your paired iPhone as the destination and use
**Product → Run** with automatic signing. The app and its WidgetKit
extension must both have access to the App Group
`group.io.github.mohdfareed.CarDashboard`. For the simulator, run these
commands from the repository root.

```sh
./Scripts/check.sh              # Check Swift formatting, lint and spelling
./Scripts/check.sh --fix        # Apply available fixes and recheck
./Scripts/build.sh              # Compile the app and both test targets
./Scripts/test.sh               # Run both test targets on iPhone Duo
./Scripts/run.sh                # Build and launch on an available iPhone
./Scripts/run.sh "iPhone Duo"   # Choose a simulator by name
```

Run prefers an already booted iPhone simulator. You can also pass a device
UDID to select a specific simulator when several share the same name.

### Verification

Run `fastlane check`, `fastlane build` or `fastlane test` from the repository
root to invoke the same scripts. Check uses Xcode’s `swift-format` and
`typos`. Review the diff after `--fix`, especially changes to identifiers.
Edit lanes in [.fastlane/Fastfile](.fastlane/Fastfile). Fastlane writes its
latest report to `build/report.xml`.

Open `Tests.xcresult` in Xcode for individual test results.
Each test run saves it beside `xcodebuild.log` in a new `build/tests.*` folder.
The adjacent `screenshots/` folder contains named PNG files from the same run.
Swift Testing covers synthetic CX responses, trip calculations, session
isolation and Home Screen widget rendering. XCUIAutomation checks both Duo
layouts, dashboard tile editing and simulated diagnostics. Hardware pairing
requires a physical iPhone and CX.

### Continuous integration

[Verify](.github/workflows/verify.yml) runs `fastlane check` and `fastlane test`
on pull requests to `main` and pushes to `main`. It uses Xcode 27.3 and an
iPhone Duo using the runner’s preinstalled iOS 27 runtime. Test artifacts
are kept for seven days.

The [main branch ruleset](.github/main.ruleset.json) requires the GitHub
Actions check `iOS verification` with a bypass for the maintainer. GitHub
requires a separate ruleset import to enforce it. The bypass allows merging
without waiting for tests. It doesn't skip the workflow.

### Internal TestFlight

[Internal TestFlight](.github/workflows/deploy.yml) follows a successful
`Verify` push run on `main`. To retry an upload, run **Internal TestFlight**
manually on `main`. Both paths check the latest push verification for that
commit. A PR result or a manually run verification doesn't qualify.

1. Register the bundle ID and team in [App.xcconfig](CarDashboard/App.xcconfig)
   with Apple and create the matching app record in App Store Connect.
   Enable the same App Group on that ID and the extension ID ending in
   `.Widget`.
2. Create an internal TestFlight group with automatic distribution and add
   testers. Complete any required export compliance questions.
3. In GitHub, restrict the `testflight` environment to the `main` branch.
   Add an App Store Connect team API key with cloud signing and upload access
   as environment secrets `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_PRIVATE_KEY`
   (the full multiline contents of the downloaded .p8 file).

`fastlane archive` uses a local ad hoc signature to carry the app and widget
permissions through export without a developer certificate. `fastlane upload`
uses Xcode cloud signing and uploads an internal-only build. Xcode manages
the build number during upload, incrementing it when needed. Change
`MARKETING_VERSION` in [App.xcconfig](CarDashboard/App.xcconfig) only for a
new release version. Check processing and distribution in
App Store Connect before confirming installation in TestFlight.

### App icon

The [Figma component](https://www.figma.com/design/5LJHGNLUzMT69D01qUabWU/Car-Dashboard?node-id=2-2)
is the source of truth for artwork and colors. Builds use the exported files
in Git. Figma changes sync manually.

1. Edit the main component in Figma. Select the **Dial** and **Needle**
   frames and export both as SVG using their existing export settings.
   Each transparent 1024 × 1024 frame preserves the layer’s position.
2. Replace `Dial.svg` and `Needle.svg` in [AppIcon.icon/Assets](CarDashboard/Resources/AppIcon.icon/Assets)
   with the unchanged exports. In Finder, use **Show Package Contents** on
   [AppIcon.icon](CarDashboard/Resources/AppIcon.icon).
   - Also copy the files to their respective asset under [Assets.xcassets](CarDashboard/Resources/Assets.xcassets).
3. The background is outside both exports. If it changed, match the Figma
   fill in Icon Composer. Check the material effects and appearance variants.
4. The About page uses the same vector layers through relative symlinks in the asset
   catalog. Match any background change in `Views/AppIcon.swift` too.
   Run `./Scripts/run.sh` and check About and the Home Screen. Commit the
   updated `.icon` document with its assets.

### Zed

Install the Swift extension and `xcode-build-server`, then run
`sh Scripts/setup.sh` once per checkout. It generates a local
`buildServer.json` and builds all three targets for SourceKit.

Use **task: spawn** for **Check**, **Build**, **Test on iPhone Duo**, **Run**,
**Run on iPhone Duo** or **Open in Xcode**. Choose **Debug App** in
the debugger to launch with LLDB.
