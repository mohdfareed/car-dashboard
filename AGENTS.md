# Working on Car Dashboard

Start with [Development](README.md#development) and [app.json](app.json).
Work from this checkout alone. Use `Scripts/setup.sh --tools-only` for a
fresh CLI checkout. Check the source and Xcode settings before editing.

## Local changes

- Inspect staged, unstaged and untracked changes. Preserve the owner's work and
  leave your edits unstaged. The owner handles commits, pushes and GitHub
  changes unless explicitly delegated. Confirm costly or permanent changes.
- Use GitHub CLI over HTTPS. For delegated commits use the developer's Git
  identity, `git commit --no-gpg-sign` and one recognized agent co-author
  trailer. Ask before pushing unless already authorized.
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
  Preserve the existing app and widget IDs, shared App Group and
  `cardashboard://diagnostics` link. Keep the version and build from the
  bundle visible in Settings → About. Update the manifest with scheme changes.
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
- Match vehicles locally by validated VIN. SwiftData stores per-car settings,
  totals, wheel positions and the last readings. Only restore snapshots offline.
  Keep full VINs in memory and out of widgets, reports and logs. Simulation
  uses its own profile and must never update real history or vehicle settings.
- Define specs and VIN matches in `Core/VehicleProfile.swift`. Declare source
  capabilities with `VehicleCapabilities`. Keep optional OBD reads in
  `Sources/OBD/VehicleRequests.swift` and Toyota commands in the Camry reader.
  `VehiclePolling` requires a matching engine. Views use `session.offers` for
  eligibility and `session.supported` for detected readings. Keep the OBDb
  attribution in About and the README.
  Never infer wheel positions from sensor numbers.
- Restore the CX diagnostic filter explicitly after targeted module reads.
  A bare `ATCRA` can flood the next reply. Use the Camry cluster for
  `.fuel` only when standard fuel level is not advertised. Never substitute
  a missing or invalid response with zero.
  The experimental oil temperature check is for parked Vehicle Check only.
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
- Sensor alarms use the reported indicators in `WarningLights` or engine
  readiness. Omit unknown keys. Keep parked switch probes in Vehicle Check
  and out of live alerts. Generated alarms use measured values and profile
  limits. Keep Dashboard and widget signs independent of local notification
  preferences. An oil reminder reset needs confirmation and affects only
  the app’s calendar for the current saved vehicle.
- Keep diagnostics read-only unless explicitly asked to change vehicle state.
  Use synthetic or anonymized test data. Keep raw captures, vehicle identifiers
  and location history out of Git.
- For connection tests, keep identity replies out of the recorder before
  writing to disk. Vehicle Check uses the same serialized reader. Gate
  comparisons on fresh zero speed and Park. Keep monitored frames and mileage
  out of exports. Link follow-ups with the test ID, never a VIN.
  Replay private exports from `build/captures/` with
  `./Scripts/replay.sh`. Use synthetic fixtures for tests and attachments.
- Use `Scripts/build.sh --device` to build for hardware. Only run
  `Scripts/run.sh --device` on request. It replaces the installed copy.
  Keep the Debug USB trace on the same filtered event path as recordings,
  without rotating the owner's saved tests.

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

- Add a test for a specific failure a driver could encounter. Prefer small
  examples with known results for calculations, decoding, reconnects,
  saved data, privacy and alerts. Avoid copying formulas, settings or UI
  wording into tests. Use `TestStorage` for isolated preferences and files.
- Keep the Duo UI test to launch, both layouts and a short interaction.
  Review visual changes in SwiftUI previews. Verify one-off build settings
  in the built app when they change.
- Check affected code with `Scripts/build.sh --check`. Review automatic
  fixes. Run `Scripts/build.sh --test` for affected app integrations.
  Keep the log, result bundle and Duo screenshots together.
- Reuse verified results, running simulators and incremental builds.
  For scripts, workflows or docs, validate only what changed. Skip
  unrelated builds, tests and demos. On failure, retry the affected step.
- Show UI changes with `Scripts/run.sh --headless "iPhone Duo"` and
  `Scripts/run.sh --screenshot "iPhone Duo"` or existing UI test captures.
  Label simulated readings. Say what still needs a phone, adapter or car.
- Follow the [direct push procedure](README.md#continuous-integration).
  Never bypass the required check. Verify the original run when CI reuses it.
- Release only on request. Use [standalone internal TestFlight](README.md#continuous-deployment)
  via `Scripts/deploy.sh --testflight`. Keep `standalone: true` and
  `internal_only: true`. Report pending CI with its link and stop.
  Never substitute an older build or use a private store for this app.
- Keep signing secrets in the protected `testflight` environment. Only
  the separate signing job may use them. Never sign PR artifacts. Review
  changes to the shared workflow pin. Report upload, Apple processing and
  actual installation separately. Public release needs explicit approval.
