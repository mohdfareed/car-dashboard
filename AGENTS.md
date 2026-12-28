# Working on Car Dashboard

Read [README.md](README.md) for the app's purpose and development setup.
Check the source and project settings before assuming a design is implemented.

## Local changes

- Inspect both staged and unstaged changes. Preserve the owner's work and
  leave your edits unstaged. The owner handles commits, pushes and GitHub
  changes unless explicitly delegated.
- Keep changes small enough for one person to maintain. Prefer Xcode defaults
  and Apple tools. Introduce dependencies or scripts only for a concrete need.

## Xcode and SwiftUI

- Edit the JSON `project.xcproj` with Xcode or `xcrun xcodeproj`. Use
  synchronized folders and shared schemes so a fresh clone builds without
  per-user Xcode settings.
- Set the minimum iOS version, marketing version and build number in
  [App.xcconfig](App.xcconfig). All targets inherit these settings.
  The app uses [Info.plist](Info.plist) and the widget uses
  [CarDashboardWidget/Info.plist](CarDashboardWidget/Info.plist).
- Use the [development commands](README.md#development) from the repository
  root. Keep Zed tasks thin and share the scripts with terminal users.
- Handle connections and signal decoding in each data source. Give SwiftUI
  views a common model so they stay independent of the adapter.
- Implement hardware transports with `OBDAdapter` in `Sources/OBD`. Give each
  its own saved-device key and opt in only to supported adapter features.
  `AdapterConnection` owns pairing persistence and reconnects.
- Keep the Dashboard, Diagnostics and Settings views in `CarDashboard/Features`.
  Both simulation and OBD-II feed `Core/VehicleSession.swift`. Use
  `Sources/OBD/OBD.swift` for read-only requests and test with synthetic
  frames. Never substitute simulated values for missing live data.
- Match vehicles locally by validated VIN. Save per-car totals and wheel
  positions in SwiftData. Keep full VINs in memory and out of widgets,
  reports and logs. Simulation must never access real driving history.
- Define vehicle specs, VIN matches and optional reads in `Core/VehicleProfile.swift`.
  Keep Toyota commands in the Camry reader. `VehiclePolling` requires a matching
  engine. Views use `session.offers` for eligibility and `session.supported` for
  detected readings. Keep the OBDb attribution in About and the README.
  Never infer wheel positions from sensor numbers.
- Call in-app readings dashboard tiles and WidgetKit views Home Screen
  widgets. Both targets compile `CarDashboardShared/`. `Core/WidgetStore.swift`
  saves a temporary, labeled simulation preview separately from the last
  real vehicle snapshot. Use `preferences.effectivePricePerLiter` for costs.
  Local fuel pricing is opt-in and foreground-only. Keep location out of
  feeds, logs, reports and widgets. Use sample price data in tests.
- Map paired readings to a single `DashboardWidget` and keep both charts
  available in Diagnostics. Compare both tile sizes and widget states in
  `CarDashboard/Previews/DashboardGallery.swift`. Display bands use source
  units and existing alarm limits. They don't schedule notifications.
- Only reconnect to a saved CX in the background. Keep trip polling limited
  to trip inputs, enabled alerts and parked tire checks. Stop polling after
  engine shutdown. Automatic tire scans need fresh zero speed and Park.
  Reconnecting can wake the adapter.
- Sensor alarms reflect reported lamps. Generated alarms use measured values
  and profile limits. Keep Dashboard and widget signs independent of local
  notification preferences. An oil reminder reset needs confirmation and
  affects only the app’s calendar for the current saved vehicle.
- Keep diagnostics read-only unless explicitly asked to change vehicle state.
  Use synthetic or anonymized test data. Keep raw captures, vehicle identifiers
  and location history out of Git.
- For connection tests, keep identity replies out of the recorder before
  writing to disk. Vehicle Discovery uses the same serialized reader. Gate
  comparisons on fresh zero speed and Park. Keep monitored frames and mileage
  out of exports. Link follow-ups with the test ID, never a VIN.
  Replay private exports from `build/captures/` with
  `./Scripts/replay.sh`. Use synthetic fixtures for tests and attachments.

## Design

- Follow Apple's [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/).
  Prefer native SwiftUI controls, Dynamic Type, system spacing, materials
  and motion. Use SF Symbols for interface icons where permitted.
- In the app, use semantic colors and the system tint. Keep fixed color
  values in artwork. Explain the need for any custom styling.
- Use [Apple Design Resources](https://developer.apple.com/design/resources/)
  for Figma templates and icon grids. Edit artwork and colors in
  [Figma first](README.md#app-icon). Never hand-edit exported SVGs.
  Compare fresh exports with `CarDashboard/Resources/AppIcon.icon/Assets`
  and match the background in Icon Composer.

## Verification and delivery

- Run `./Scripts/check.sh` before tests. Use `--fix` only for intentional
  formatting and spelling edits, then review the diff.
- Run `./Scripts/test.sh` for Swift Testing and XCUIAutomation on iPhone Duo.
  The Fastlane lanes call the same scripts. Keep the log and result bundle
  together when diagnosing failures.
- Reuse a running simulator and incremental builds between edits. Prefer
  SwiftUI previews for isolated layout checks. Relaunch only when needed.
- Run checks relevant to the change. Report what passed and what still needs
  a simulator, iPhone, adapter or vehicle. Update the README when build,
  test or distribution commands change.
- Require passing checks on approved changes before TestFlight delivery.
  Never use the owner's bypass for agent changes. Verify that the current
  commit passed CI, including after a direct push or bypassed merge.
  Follow the [direct push procedure](README.md#continuous-integration).
  When main reuses a result, check the original run linked in its summary.
  Keep signing credentials out of Git and untrusted builds. Get approval
  before incurring costs or releasing publicly.
- Distinguish a successful build, an App Store Connect upload and a verified
  installation on the phone when reporting results.
- Keep [internal TestFlight](README.md#continuous-deployment) restricted to
  verified `main` commits. Only the upload step receives Apple credentials.
  Never sign PR artifacts or run the upload lane as a local check.
