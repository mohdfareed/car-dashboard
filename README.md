# Car Dashboard

Car Dashboard is a native iPhone app for monitoring live vehicle data and
reading diagnostic trouble codes through an OBD-II adapter.
It requires iOS 27.0 or later.

## Using the app

Open the app to connect to an **OBDLink CX**. The dashboard keeps the last
car and shows **Last seen** with the age of its readings while disconnected.
Tap the car name or open **Settings → Vehicle** to switch saved cars offline.
A verified connection selects the matching car automatically.

**Try Simulation** starts a separate demo car. Tap its name to choose
City, Highway or Idle, try warning lights or end the simulation. Leaving the
app ends the demo and restores your car. Simulation never updates a real
car’s history, alarms or tile layout.

**Settings → Units** follows your phone or a chosen unit system. Override
temperature, distance or pressure individually. Choose **Off** to follow General.
Units, appearance and fuel price apply to all cars.

**Dashboard tiles** show readings inside the app. Use **Edit Dashboard**
to choose and arrange them. **Calculated → Cost to fill** uses the fuel
level, tank capacity and price in **Settings → Fuel Price**. Dashboard
engine speeds use thousands of RPM, including at idle (800 RPM is 0.8k).
Diagnostics and VoiceOver give the full reading.

**Trip** pairs distance with cost. **Trip fuel** pairs fuel used with average
economy. Matching engine banks share one tile. Tap a paired tile to switch
between its charts, or open either reading in Diagnostics. When two saved
tiles combine, the first one keeps its place.

Orange indicates an approaching limit and red highlights a reading that
needs attention. Fuel and range follow the same fuel limit. The visual
warning starts five percentage points or 5 °C before a configured limit.
The [US Camry V6 tachometer](https://www.groovecar.com/stock/images/stills/2010/toyota/camry/le-v6-4dr-sedan-6a/2010-toyota-camry-le-v6-4dr-sedan-6a-062-large.jpg)
shows its first red tick around 6,300 RPM. The Camry profile marks that
zone and uses orange from 6,000 RPM. These display cues don't send
notifications. Follow the instruments in your car.

The large **Vehicle Overview** Home Screen widget shows your last readings
and when they were recorded. It pairs estimated range with fuel level and
trip distance with cost. Set a fuel price to estimate the cost of filling
the tank when its capacity and fuel level are known. Changing the price
updates both estimates. Tap any reported warning signs to open Diagnostics.
These are last-known readings. Missing signs do not confirm a fault-free car.

In full color the widget follows **Theme** and **Gauge Color** in Settings.
iOS controls the colors in tinted mode.

To preview the widget, tap **Try Simulation** and go Home. The labeled preview
expires after five minutes or when you return to the app or get a live reading.
The widget returns to your last real summary or **No car connected**.
iOS schedules refreshes.

### Connecting to a 2010 Toyota Camry 3.5L V6

1. While parked, plug in the CX and turn the ignition on. Close other apps
   connected to the adapter.
2. Allow Bluetooth. Tap the vehicle name and select your CX. Accept pairing within
   [five minutes of powering on the adapter](https://support.obdlink.com/support/solutions/articles/43000746707-obdlink-cx-adapter-notes).
3. Wait for **Live**. A dash means there is no current reading. Check the
   profile under **Settings → Vehicle**. The app recognizes the US 2010 Camry
   V6 by VIN. If needed, choose **2010 Toyota Camry V6 (US)** manually.

**Vehicle** shows the VIN and computer IDs during a connection. Local VIN
matching restores that car’s model, dashboard, alarm preferences, limits,
driving average, tire settings and reminders. The app saves the latest
readings, warnings and diagnostic results for offline viewing. New trips
start with fresh readings. Without a verified VIN, the app uses the fallback
model and keeps the trip separate. **Forget Vehicle** deletes the selected
car’s history. **Forget Adapter** removes the paired device from the app.

The saved CX reconnects automatically, including while you use another
app or lock the phone. Background reads cover engine speed, road speed,
fuel use and fuel level where supported. Additional reads follow enabled
notifications. A fresh stop in Park can trigger a tire scan. **Keep Screen On**
only affects the visible dashboard.

After a Bluetooth dropout, the app asks iOS to wait for the saved adapter.
If a reply overflows or the adapter can’t restore normal engine reads, the
app reconnects once with fewer diagnostics. Engine readings, gear and
transmission temperature can continue. **Settings → Vehicle → Retry All
Readings** starts a fresh connection with all compatible checks enabled.
The [CX can wake on connection](https://www.scantool.net/scantool/downloads/678/obdlink_frpm_e.pdf#page=68),
so the app avoids repeated attempts while parked. Background polling stops
after repeated missed replies or 30 seconds without signs of engine or
vehicle movement. An idle Bluetooth link can remain until you leave range.

iOS can delay or suspend background work. Gaps in readings are skipped.
After force-quitting, open the app again. If the CX connected before ignition,
turn on the ignition and choose **Retry Connection** in Vehicle if needed.

Use the car’s instruments for driving. In **Diagnostics → Trouble Codes**, tap
**Read Codes** to request a standard freeze frame for a stored fault.
After a scan, tap **Share** to choose where to send the report. It includes
the vehicle profile, codes, emissions readiness and any freeze frame.
The report excludes the VIN. The app never clears codes.

### Vehicle check

Open **Settings → Vehicle Check** to see which readings, diagnostics and
alarms the app can use. An indicator reporting “off” counts as a working
signal. Saved and simulated data are labeled separately.

While parked, tap **Run Check** for a one-minute recording. Start before
pairing to troubleshoot connection issues. With a live connection the
app also checks compatible parked readings using the same serialized
reader. The odometer, oil temperature, service counter and switch checks
require fresh zero speed and Park. The instrument cluster and a single
filtered body message can supply clues about oil pressure, doors and
seat belts. **Unverified** means a possible signal was found. These checks
never activate warnings. To verify background updates, switch apps briefly
during the check.

Use **Finish & Save** to end early. **Saved Checks** keeps five local reports.
Open a report to run a follow-up with the same test ID. Swipe to delete
or share the JSONL file for offline replay. Reports can include times,
speeds, faults and selected diagnostic replies. See the
[privacy policy](CarDashboard/Resources/Privacy.md).

### Alarms

**Diagnostics → Warnings** shows active signs and available readings. The
Dashboard and Home Screen widget share the same signs. In **Settings →
Alarms**, each switch controls a local notification. All start off.
In Simulation, open **Vehicle → Choose Lights** to try individual indicators
together. **Check Engine Light** also simulates a fault code. Simulation
never posts notifications.

- **Sensor alarms** follow reported indicators. **Vehicle Check** covers
  [all 15 warning categories in the US 2010 Camry manual, p. 535](https://cdn.dealereprocess.org/cdn/servicemanuals/toyota/2010-camry.pdf#page=554).
  The V6 reader decodes check engine, ABS and brake, plus the slip indicator
  and skid control buzzer. A missing signal stays unavailable. Only supported
  inputs appear in notification settings.
- **Low fuel, tire pressure, charging voltage and oil reminders** can also
  use app rules. These rules work independently of the corresponding
  vehicle lights. A pressure measurement alone can’t tell us whether the
  vehicle’s tire monitoring system has a fault.
- **Generated alarms** use available readings. The Camry profile starts at
  15% fuel, 105 °C coolant and 30 seconds of running voltage outside
  12–15.5 V. These are app advisories. Voltage alone cannot diagnose a
  battery or alternator. Adjust limits in **Settings → Alarms**.
  Oil and transmission temperatures require personal limits.
- **Low tire pressure** compares a parked scan with the selected car’s
  target. In **Diagnostics → Tire pressure → Wheel Size**, choose the
  factory size or select a pressure manually from the driver’s door label.
  The [US Camry V6 manual, pp. 491–493](https://www.carmanualsonline.info/toyota-camry-2010-xv40-8-g-owners-manual/50)
  lists 30 psi (210 kPa) for 16-inch wheels and 32 psi (220 kPa) for
  17-inch wheels. The door label takes priority. Alerts name assigned
  wheels or use sensor numbers.

Small fluctuations and missing samples don't rearm notifications. Recognized
vehicles remember issued notifications across connections. Background work
is limited to trip data, parked tire scans and enabled alarm inputs. iOS
can delay readings and widget updates. Follow the vehicle’s instruments.

### Oil reminders

In **Diagnostics → Maintenance**, choose an interval and confirm **Mark Oil
Changed Today** after an oil change. This resets only the app’s calendar
for the selected car. It checks for a reminder when connected,
starting two weeks before the due date. No mileage entry is needed.

The oil counter in **Vehicle Check** is experimental. The
[OBDb definition](https://github.com/OBDb/Toyota-Camry/blob/51ba9b0e9e649944152f39ed8fc03c000c22598c/signalsets/v3/default.json#L729-L732)
is unverified on the 2010 Camry. Only enable it after comparing the reading
with your records. For a matching VIN the app then checks it once per
connection in Park with the app open. The mileage reminders use the
[US Camry instrument thresholds](https://www.carmanualsonline.info/toyota-camry-2010-xv40-8-g-owners-manual/44)
of about 4,500 and 5,000 miles since reset. A counter reset never records
an oil change. Neither option writes to the vehicle.

### Camry diagnostics

Select the Camry profile or start Simulation. In **Edit Dashboard**, add
**Gear selector**, **Tire pressure** or **Transmission fluid**. The selector
shows P/R/N/D. **Diagnostics → Warnings** shows any available ABS,
brake, slip and skid control buzzer readings. A missing reply leaves the
indicator’s state unknown. Live support depends on the car.

The CX briefly pauses engine polling for a tire scan at zero speed in Park.
If pressures are incomplete, it retries once after a minute with the engine
running and Park confirmed again. After movement, the next stop in Park
permits another scan. This works in the foreground and during background trips.
Switching off the ignition can interrupt the scan. While parked, use
**Diagnostics → Tire pressure → Read Tires** to refresh or to request a
reading if the car doesn't report its selector. Match the numbered sensors
to **Wheel Positions** only after verifying them. Recheck after rotating
tires. A partial scan shows only fresh readings and preserves the last
complete set for the matching VIN. Use the same **Tire pressure** screen
to review the last scan and change the matches offline. **Use Sensor
Numbers** clears the matches for that car and keeps its readings.

### Fuel price

In **Settings → Fuel Price**, enter a custom price per liter or US gallon,
or turn on **Use Local Average**. Switching it off restores your custom
price. Both the app and widget use the selected price for trip and fill costs.

Automatic pricing uses approximate location in the foreground. Apple Maps
identifies the area and the app selects the most specific available
[EIA weekly regular gasoline average](https://www.eia.gov/petroleum/gasdiesel/)
for a U.S. city, state or [region](https://www.eia.gov/petroleum/weekly/includes/padds.php).
These are estimates in US dollars. Use a custom price for a specific station,
another fuel grade or areas outside the US.

The app checks at launch and when returning after six hours. Choose **Update
Now** after traveling or to grant location access again. Settings shows
**Current** after a successful lookup, **Saved** when using the last average
and **Outdated** once the survey is two weeks old. Estimates keep using that
price until a refresh succeeds or you turn off **Use Local Average**.
Custom prices appear as **Manual**.

### Trips and range

Choose **Edit Dashboard → Calculated** to add supported measurements.
A trip covers the current connection. Tap a trip reading to reset it.
When standard fuel level is unavailable, the Camry profile reads the
instrument cluster. This feeds the dashboard, range, costs, alarms and widget.

Distance needs speed. Fuel used needs fuel rate. The Camry profile can
estimate fuel use from mass airflow if the car omits fuel rate. This
assumes gasoline at a 14.7 air–fuel ratio and 745 g/L. Fuel blends, cold
starts and coasting affect accuracy.

The [US Camry manual](https://cdn.dealereprocess.org/cdn/servicemanuals/toyota/2010-camry.pdf#page=506)
lists a 70 L tank. Fuel remaining needs a tank capacity and a reported
fuel level. The generic profile assumes no capacity. **Estimated range** starts
with the first fuel level and the [EPA combined rating of 23 mpg](https://www.fueleconomy.gov/FEG/noframes/26423.shtml).
The rating carries the weight of one liter. After nine liters measured with
speed and fuel use together, driving history carries 90% of the weight.
The app follows fuel use between level readings and smooths small gauge
changes. Resetting a trip keeps the driving average. No reserve is deducted.
Use the car’s gauge for refueling.

The [privacy policy](CarDashboard/Resources/Privacy.md) appears in Settings → About.

## Architecture

SwiftUI observes a shared vehicle session. Both sources supply readings
in the same units. Display conversions happen at the view boundary.

```mermaid
flowchart LR
    CX[OBDLink CX] -->|Core Bluetooth| Adapter[Adapter connection]
    Adapter --> OBD[OBD-II reader]
    Profile[Vehicle profile] -->|Optional reads| OBD
    OBD --> Session[Vehicle session]
    Simulation --> Session
    Session <-->|Per-car settings and readings| SwiftData
    Session --> Dashboard
    Session --> Diagnostics
    Session --> Store[Widget store]
    Store -->|Dated readings| Widget[Vehicle Overview]
```

The [adapter connection](CarDashboard/Sources/OBD/AdapterConnection.swift)
remembers the paired device and handles retries. The OBDLink CX is the only
hardware adapter implemented. [Vehicle profiles](CarDashboard/Core/VehicleProfile.swift)
define VIN matches, specifications and limits. The [OBD source](CarDashboard/Sources/OBD/OBDSession.swift)
combines the engine’s advertised readings with optional requests for that
vehicle, adapter and engine address. It supplies capabilities and decoded
readings to [VehicleSession](CarDashboard/Core/VehicleSession.swift).
The dashboard, diagnostics, alarms and widget share these inputs with
simulation. Keep request codes and transport details in their source.

The [reader](CarDashboard/Sources/OBD) handles 11-bit CAN responses, discovers
supported parameters and prioritizes dashboard readings. Commands to the CX
are serialized and spaced at least 100 ms apart. It uses standard
OBD-II services 01, 02, 03, 07, 09 and 0A. Service 09 checks for supported
identifiers once per connection. Profile matching uses the
[US VIN check digit](https://www.law.cornell.edu/cfr/text/49/565.15)
and [Toyota’s Camry engine and plant codes](https://static.nhtsa.gov/odi/tsbs/2018/MC-10141610-9999.pdf#page=3).
The Camry profile adds read-only
service 21 requests on CAN. On K-line it first reads [2115 for pressures and
2116 for temperatures](https://priuschat.com/threads/obdii-codes.73944/),
then tries [Toyota TPMS Method 1](https://www.scangauge.com/toyota-tpms/)
if pressures are unavailable. The CX uses [Toyota fast initialization timing](https://priuschat.com/threads/obdii-codes.73944/page-2)
at 9,600 baud. After a targeted cluster or brake read it reapplies the
[diagnostic receive filter](https://www.scantool.net/scantool/downloads/682/obdlink_frpm_f.pdf#page=14)
before continuing. No third-party packages or network requests are required.

[Camry signal definitions](https://github.com/OBDb/Toyota-Camry/blob/ec3122d30aaaf34ec173dda20a03ff37bdb50b76/signalsets/v3/default.json)
by [OBDb](https://github.com/OBDb) contributors, adapted to Swift in
[CamrySignals.swift](CarDashboard/Sources/OBD/CamrySignals.swift).
These definitions and adaptations are licensed under
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
See [OBDb’s request to get in touch before launch](https://github.com/OBDb/Toyota-Camry#get-in-touch).
The parked body check compares a [later Toyota layout from opendbc](https://github.com/commaai/opendbc/blob/master/opendbc/dbc/generator/toyota/_toyota_2017.dbc#L370-L377).
A buckle switch can't establish passenger occupancy.

## Development

**Dependencies:**

- Xcode 27.3 with the iOS 27.3 Simulator runtime for iPhone Duo
- typos for spelling checks (`brew install typos-cli`)
- xcode-build-server v1.3.0 (optional, `brew install xcode-build-server`)
- Fastlane 2.243.0 (optional, `brew install fastlane`)

Open `CarDashboard.xcodeproj` and select the shared `CarDashboard` scheme.
Open [DashboardGallery.swift](CarDashboard/Previews/DashboardGallery.swift)
in Xcode’s canvas to compare every tile at both sizes, warning and missing
readings, and the Home Screen widget with fixed sample data. The other
files in that folder preview individual components and screens.
The widget target also has a WidgetKit timeline preview.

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

### Live readings over USB

Keep the CX paired with the iPhone. Connect one unlocked iPhone to the
Mac with a data cable, trust the Mac and enable [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
Use the same Mac for the next build to reuse the local build cache.

```sh
./Scripts/phone.sh          # Build and sign Debug locally, without installing
./Scripts/phone.sh --check  # Check the USB connection without installing
./Scripts/phone.sh --run    # Build, install, launch and stream readings
```

`--run` replaces the app with the same bundle ID, including a TestFlight
copy. It streams the recorder’s filtered events to the terminal without
starting a saved test. Press Control-C to stop. Repeat after a code change.
Keep the terminal private because live readings can include speed and faults.
Use **Settings → Vehicle Check → Run Check** for a saved, replayable file.

### Verification

For offline diagnosis on a Mac, put a copy in the Git-ignored
`build/captures/` folder. Keep the original on your phone in case you clear
`build/`. From the repository root, substitute your recording’s filename
in `./Scripts/replay.sh build/captures/CX-example.jsonl`. Pass multiple paths
or `build/captures/*.jsonl` to replay several tests with one compilation.
The tool compiles the app’s Swift decoders and feeds recorded responses
to the reader in order. It never connects to Bluetooth. It prints coverage,
first decoded values, discovery steps and failed or incomplete exchanges.
It skips withheld identity, mileage and monitored data. It cannot reproduce iOS pairing or radio timing.
Recreate failures with synthetic frames before adding regression tests.

Run `fastlane check`, `fastlane build` or `fastlane test` from the repository
root to invoke the same scripts. Check uses Xcode’s `swift-format` and
`typos`. Review the diff after `--fix`, especially changes to identifiers.
Edit lanes in [.fastlane/Fastfile](.fastlane/Fastfile). Fastlane writes its
latest report to `build/report.xml`.

Open `Tests.xcresult` in Xcode for individual test results.
Each test run saves it beside `xcodebuild.log` in a new `build/tests.*` folder.
The adjacent `screenshots/` folder contains the folded and unfolded dashboards.
Swift Testing covers synthetic CX responses, trip and range calculations,
SwiftData history across launches, session isolation and the Home Screen widget.
XCUIAutomation checks launch, both Duo layouts, removing a tile and opening
Diagnostics. For visual review, open the [tile and widget gallery](CarDashboard/Previews/DashboardGallery.swift)
in Xcode. Hardware pairing requires a physical iPhone and CX.

### Continuous integration

[Continuous Integration](.github/workflows/verify.yml) checks pull requests
to `main` and pushes to `main` or `verify/direct`. It runs `fastlane check` and
`fastlane test` with Xcode 27.3 and an iOS 27.3 iPhone Duo. When the
runtime is missing, CI compiles the test targets during the download.
Test artifacts are kept for seven days.

The [main branch ruleset](.github/main.ruleset.json) requires the GitHub
Actions check `iOS verification` with a bypass for the maintainer. GitHub
requires a separate ruleset import to enforce it. The bypass allows merging
without waiting for tests. It doesn't skip the workflow.

For an approved direct push, first push the finished commit to the temporary
`verify/direct` branch. Once **iOS verification** passes there, fast-forward
`main` to the same commit and remove the temporary branch. The `main` run
links to the original tests when the exact commit already passed. A new
merge commit, missing proof or a newer failure triggers the full suite.
PRs and manual CI runs always run the tests. To force a fresh check on
`main`, choose **Re-run all jobs** on the push run.

### Continuous deployment

[Continuous Deployment](.github/workflows/deploy.yml) runs only on request.
After **Continuous Integration** passes on the latest push to `main`, open
**Actions → Continuous Deployment → Run workflow** and select `main`.
The **Internal TestFlight** job builds and uploads that commit. The gate
checks the latest `main` push and the original successful **Build and test**
step for that SHA. A PR result or a manual verification alone doesn't qualify.

1. Register the bundle ID and team in [App.xcconfig](App.xcconfig)
   with Apple and create the matching app record in App Store Connect.
   Enable the same App Group on that ID and the extension ID ending in
   `.Widget`.
2. Create an internal TestFlight group with automatic distribution and add
   testers. Complete any required export compliance questions.
3. In GitHub, restrict the `testflight` environment to the `main` branch.
   Create a dedicated [App Store Connect team API key](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/)
   with **Admin** access for [Xcode cloud signing](https://developer.apple.com/videos/play/wwdc2021/10204/).
   App Manager can upload builds but lacks the signing permission this workflow
   needs. Team keys cover every app on the team. Store `ASC_KEY_ID`,
   `ASC_ISSUER_ID` and `ASC_PRIVATE_KEY` (the full multiline `.p8` contents)
   only in the `testflight` environment.

`fastlane archive` uses a local ad hoc signature to carry the app and widget
permissions through export without a developer certificate. `fastlane upload`
uses Xcode cloud signing and uploads an internal-only build. Xcode manages
the build number during upload, incrementing it when needed. Change
`MARKETING_VERSION` in [App.xcconfig](App.xcconfig) only for a
new release version. Check processing and distribution in
App Store Connect before confirming installation in TestFlight.

### App icon

The [Figma component](https://www.figma.com/design/5LJHGNLUzMT69D01qUabWU/Car-Dashboard?node-id=15-43)
is the source of truth for artwork and colors. Builds use the exported files
in Git. Figma changes sync manually.

1. Edit **Car Dashboard — D** in Figma. Hide **Background** and **Needle**,
   select the whole component and export it as `Dial.svg`. Show **Needle**,
   hide **Dial** and export the same component as `Needle.svg`. Restore all
   three layers. Both transparent exports must retain the 1024 × 1024 canvas.
2. Replace `Dial.svg` and `Needle.svg` in [AppIcon.icon/Assets](CarDashboard/Resources/AppIcon.icon/Assets)
   with the unchanged exports. In Finder, use **Show Package Contents** on
   [AppIcon.icon](CarDashboard/Resources/AppIcon.icon).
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
