# Car Dashboard

Car Dashboard is a native iPhone app for monitoring live vehicle data and
reading diagnostic trouble codes through an OBD-II adapter.

## Dependencies

- Xcode 27.3 with the iOS 27.3 Simulator runtime
- xcode-build-server v1.3.0 (optional, for Zed editor integration)
- Fastlane (optional, for TestFlight delivery)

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
./Scripts/build.sh              # Compile the app and both test targets
./Scripts/run.sh                # Build and launch on an available iPhone
./Scripts/run.sh "iPhone Duo"   # Choose a simulator by name
```

Run prefers an already booted iPhone simulator. You can also pass a device
UDID to select a specific simulator when several share the same name.

### App icon

Keep the Icon Composer document [AppIcon.icon](CarDashboard/AppIcon.icon)
and its SVGs together in Git. The [Assets folder](CarDashboard/AppIcon.icon/Assets)
inside the document is the only copy of the exported artwork.

1. In Figma, export each foreground layer as an SVG from a transparent
   1024 × 1024 frame. Keep the background and corner mask out of the export.
2. For an existing layer, overwrite its SVG in
   `CarDashboard/AppIcon.icon/Assets/` using the same filename. In Finder,
   use **Show Package Contents** to reach it. For a new layer, drag the SVG
   into Icon Composer and save the document.
3. Check the background and appearances in Icon Composer. Run
   `./Scripts/run.sh` to verify the icon in the app and on the Home Screen.
   Commit the entire `.icon` document, including `icon.json` and its assets.

### Zed

Install the Swift extension and `xcode-build-server`, then run
`sh Scripts/setup.sh` once per checkout. It generates a local
`buildServer.json` and builds all three targets for SourceKit.

Use **task: spawn** for **Build**, **Run**, **Run on iPhone Duo** or
**Open in Xcode**. Choose **Debug App** in the debugger to launch with LLDB.
