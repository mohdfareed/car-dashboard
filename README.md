# Car Dashboard

Car Dashboard is a native iPhone app for monitoring live vehicle data and
reading diagnostic trouble codes through an OBD-II adapter.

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

### App icon

The [Figma component](https://www.figma.com/design/5LJHGNLUzMT69D01qUabWU/Car-Dashboard?node-id=2-2)
is the source of truth for artwork and colors. Builds use the exported files
in Git. Figma changes sync manually.

1. Edit the main component in Figma. Select the **Dial** and **Needle**
   frames and export both as SVG using their existing export settings.
   Each transparent 1024 × 1024 frame preserves the layer’s position.
2. Replace `Dial.svg` and `Needle.svg` in [AppIcon.icon/Assets](CarDashboard/Resources/AppIcon.icon/Assets)
   with the unchanged exports. In Finder, use **Show Package Contents** on
   [AppIcon.icon](CarDashboard/AppIcon.icon).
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
