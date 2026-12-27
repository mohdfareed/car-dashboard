# Car Dashboard

Car Dashboard is a native iPhone app for monitoring live vehicle data and
reading diagnostic trouble codes through an OBD-II adapter.
It requires iOS 27.0 or later.

## Dependencies

- Xcode 27.3 with the iOS Simulator runtime
- typos for spelling checks (`brew install typos-cli`)
- xcode-build-server v1.3.0 (optional, `brew install xcode-build-server`)
- Fastlane 2.243.0 (optional, `brew install fastlane`)

## Architecture

The SwiftUI dashboard reads vehicle data through a common interface. Each
data source handles its own connection and decoding. For example, a view
can display engine speed in RPM without knowing which command to send or
how to interpret the response.

```mermaid
flowchart LR
    Adapter[OBD-II adapter] --> Source[OBD-II data source]
    Definitions[Signal definitions] --> Source
    Source -->|Decoded readings and codes| Core[Vehicle core]
    Core --> Dashboard[SwiftUI dashboard]
```

The OBD-II design pairs [SwiftOBD2](https://github.com/kkonteh97/SwiftOBD2)
for adapter communication with [OBDb](https://github.com/OBDb) for
vehicle-specific signal definitions.

## Development

Open `CarDashboard.xcodeproj` and select the shared `CarDashboard` scheme,
or run these commands from the repository root.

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
2. Create an internal TestFlight group with automatic distribution and add
   testers. Complete any required export compliance questions.
3. In GitHub, restrict the `testflight` environment to the `main` branch.
   Add an App Store Connect team API key with cloud signing and upload access
   as environment secrets `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_PRIVATE_KEY`
   (the full multiline contents of the downloaded .p8 file).

`fastlane archive` builds an unsigned Release archive. `fastlane upload`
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
3. The background is outside both exports. If it changed, match the Figma
   fill in Icon Composer. Check the material effects and appearance variants.
4. Run `./Scripts/run.sh` and check the app and Home Screen. Commit the
   updated `.icon` document with its assets.

### Zed

Install the Swift extension and `xcode-build-server`, then run
`sh Scripts/setup.sh` once per checkout. It generates a local
`buildServer.json` and builds all three targets for SourceKit.

Use **task: spawn** for **Check**, **Build**, **Test on iPhone Duo**, **Run**,
**Run on iPhone Duo** or **Open in Xcode**. Choose **Debug App** in
the debugger to launch with LLDB.
