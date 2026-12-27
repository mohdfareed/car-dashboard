# Car Dashboard

Car Dashboard is a native iPhone app for monitoring live vehicle data and
reading diagnostic trouble codes through an OBD-II adapter.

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

Use Xcode 27.2 or later on macOS for the JSON project format
(`project.xcproj`) and the built-in `xcrun xcodeproj` command.
