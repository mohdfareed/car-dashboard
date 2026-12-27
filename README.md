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

1. Open [Car Dashboard in Figma](https://www.figma.com/design/efPtASI780Cxo9FSiTVMCv/Car-Dashboard?node-id=1-2)
   and edit the vectors inside **Gauge**.
   Keep the frame transparent and 1024 × 1024.
2. Select **Gauge** and choose **Export Gauge** as SVG. Replace
   [Gauge.svg](CarDashboard/AppIcon.icon/Assets/Gauge.svg) with the export.
   The navy background in Figma is a preview. Change the app background in
   [AppIcon.icon](CarDashboard/AppIcon.icon) using Icon Composer.
3. Run `./Scripts/run.sh` and return to the simulator Home Screen to check
   the icon. Commit the updated artwork with the app.

Builds use the files in Git. Figma edits only reach the app after export and rebuild.

### Zed

Install the Swift extension and `xcode-build-server`, then run
`sh Scripts/setup.sh` once per checkout. It generates a local
`buildServer.json` and builds all three targets for SourceKit.

Use **task: spawn** for **Build**, **Run**, **Run on iPhone Duo** or
**Open in Xcode**. Choose **Debug App** in the debugger to launch with LLDB.
