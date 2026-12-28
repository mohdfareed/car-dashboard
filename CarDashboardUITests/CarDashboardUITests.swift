import Foundation
import Testing
import XCUIAutomation

@MainActor
struct CarDashboardUITests {
    private func launch() throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting"]
        app.launch()
        try #require(app.wait(for: .runningForeground, timeout: 10))
        try #require(app.buttons["widget.speed"].waitForExistence(timeout: 5))
        return app
    }

    @Test func dashboardAndDiagnostics() async throws {
        #if targetEnvironment(simulator)
            let hinge = XCUIDevice.shared.hinge
            let originalAngle = hinge?.angle
            defer {
                if let originalAngle { hinge?.angle = originalAngle }
            }
            hinge?.angle = 0
        #endif

        let app = try launch()
        let window = app.windows.firstMatch
        let speed = app.buttons["widget.speed"]
        let closed = window.frame
        #expect(speed.isHittable)
        #expect(closed.contains(speed.frame))
        #expect(app.buttons["editDashboard"].isHittable)
        Attachment.record(app.screenshot().pngRepresentation, named: "Dashboard.png")

        #if targetEnvironment(simulator)
            if let hinge {
                hinge.angle = .pi
                let deadline = ContinuousClock.now + .seconds(10)
                let rpm = app.buttons["widget.rpm"]
                while ContinuousClock.now < deadline {
                    let frame = window.frame
                    if frame.width * frame.height > closed.width * closed.height && rpm.isHittable
                        && abs(speed.frame.midY - rpm.frame.midY) < 10
                    {
                        break
                    }
                    try await Task.sleep(for: .milliseconds(250))
                }
                let opened = window.frame
                #expect(opened.width * opened.height > closed.width * closed.height)
                #expect(speed.isHittable)
                #expect(opened.contains(speed.frame))
                #expect(abs(speed.frame.midY - rpm.frame.midY) < 10)
                let vehicle = app.buttons["connection"].frame
                let edit = app.buttons["editDashboard"].frame
                #expect(vehicle.minX - opened.minX >= 30)
                #expect(edit.minY - opened.minY >= 18)
                #expect(opened.maxX - edit.maxX >= 30)
                Attachment.record(app.screenshot().pngRepresentation, named: "Unfolded.png")
            }
        #endif
        try editAndInspect(app)
        try verifySourceChange(app)
    }

    private func editAndInspect(_ app: XCUIApplication) throws {
        app.buttons["editDashboard"].tap()
        let remove = app.buttons["toggle.rpm"]
        try #require(remove.waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "DashboardEditor.png")
        remove.tap()
        app.buttons["toggle.voltage"].tap()
        let range = app.buttons["toggle.estimatedRange"]
        try #require(range.waitForExistence(timeout: 4))
        range.tap()
        let tires = app.buttons["toggle.tirePressure"]
        if !tires.isHittable { app.buttons["toggle.estimatedRange"].swipeUp() }
        try #require(tires.waitForExistence(timeout: 4))
        tires.tap()
        app.buttons["Done"].tap()
        try #require(app.buttons["widget.rpm"].waitForNonExistence(timeout: 4))
        let estimate = app.buttons["widget.estimatedRange"]
        try #require(estimate.waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "Range.png")
        let tireTile = app.buttons["widget.tirePressure"]
        try #require(tireTile.waitForExistence(timeout: 4))
        tireTile.tap()
        try #require(app.buttons["wheelPositions"].waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "TirePressure.png")
        app.buttons["Done"].tap()
        app.buttons["widget.speed"].tap()
        try #require(app.buttons["toggleWidget"].waitForExistence(timeout: 4))
        #expect(!app.staticTexts["OBD-II request"].exists)
        #expect(!app.staticTexts["010D"].exists)
        Attachment.record(app.screenshot().pngRepresentation, named: "Detail.png")
        app.buttons["Done"].tap()
        app.descendants(matching: .any).matching(identifier: "Diagnostics").firstMatch.tap()
        try #require(app.buttons["troubleCodes"].waitForExistence(timeout: 4))
        try #require(app.buttons["reading.gear"].waitForExistence(timeout: 4))
        #expect(app.buttons["reading.transmissionTemperature"].exists)
        #expect(app.buttons["reading.tirePressure"].exists)
        #expect(app.buttons["warningLights"].exists)
        Attachment.record(app.screenshot().pngRepresentation, named: "Diagnostics.png")
        app.buttons["emissionsReadiness"].tap()
        let catalyst = app.descendants(matching: .any)["monitor.Catalyst"].firstMatch
        let components = app.descendants(matching: .any)["monitor.Components"].firstMatch
        try #require(catalyst.waitForExistence(timeout: 4))
        try #require(components.waitForExistence(timeout: 4))
        let spacing = components.frame.midY - catalyst.frame.midY
        #expect(spacing > 0 && spacing < 72)
        Attachment.record(app.screenshot().pngRepresentation, named: "Readiness.png")
        app.buttons["Back"].firstMatch.tap()
        try verifyOilReset(app)
        app.descendants(matching: .any).matching(identifier: "Settings").firstMatch.tap()
        try #require(app.buttons["vehicle"].waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "Settings.png")
        app.buttons["vehicle"].tap()
        let fault = app.switches["simulateFault"]
        try #require(fault.waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "Source.png")
        app.buttons["vehicleInformation"].tap()
        let vin = app.descendants(matching: .any)["vehicleVIN"].firstMatch
        try #require(vin.waitForExistence(timeout: 4))
        let calibration = app.descendants(matching: .any)["vehicleCalibration"].firstMatch
        try #require(calibration.exists)
        #expect(
            (calibration.value as? String) == "SAMPLE-01" || calibration.label.contains("SAMPLE-01")
        )
        #expect(!app.buttons["Forget Vehicle"].exists)
        Attachment.record(app.screenshot().pngRepresentation, named: "VehicleInformation.png")
        app.buttons["Back"].firstMatch.tap()
        if !app.switches["simulateWarnings"].isHittable { app.swipeUp() }
        fault.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let warnings = app.switches["simulateWarnings"]
        warnings.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        app.descendants(matching: .any).matching(identifier: "Diagnostics").firstMatch.tap()
        try #require(app.buttons["troubleCodes"].waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "Diagnostics-Warning.png")
        app.buttons["troubleCodes"].tap()
        #expect(app.staticTexts["P0455"].waitForExistence(timeout: 4))
        let share = app.buttons["Share Diagnostic Report"]
        try #require(share.waitForExistence(timeout: 4))
        #expect(share.isHittable)
        let frame = app.staticTexts["Freeze frame · P0455"]
        if !frame.isHittable { app.swipeUp() }
        #expect(frame.waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "TroubleCodes.png")
    }

    private func verifyOilReset(_ app: XCUIApplication) throws {
        app.buttons["maintenance"].tap()
        let mark = app.buttons["markOilChanged"]
        try #require(mark.waitForExistence(timeout: 4))
        let reminder = app.descendants(matching: .any).matching(identifier: "calendarReminder")
            .firstMatch
        mark.tap()
        let confirmation = app.alerts.firstMatch
        try #require(confirmation.waitForExistence(timeout: 4))
        confirmation.buttons["Cancel"].tap()
        try #require(confirmation.waitForNonExistence(timeout: 4))
        #expect(!reminder.exists)
        mark.tap()
        try #require(confirmation.buttons["Reset Reminder"].waitForExistence(timeout: 4))
        confirmation.buttons["Reset Reminder"].tap()
        #expect(reminder.waitForExistence(timeout: 4))
        app.buttons["Back"].firstMatch.tap()
    }

    private func verifySourceChange(_ app: XCUIApplication) throws {
        app.descendants(matching: .any).matching(identifier: "Dashboard").firstMatch.tap()
        try #require(app.buttons["activeWarnings"].waitForExistence(timeout: 4))
        app.buttons["connection"].tap()
        let obd = app.buttons["endSimulation"]
        try #require(obd.waitForExistence(timeout: 4))
        obd.tap()
        try #require(app.buttons["startSimulation"].waitForExistence(timeout: 4))
        #if targetEnvironment(simulator)
            #expect(!app.buttons["retryConnection"].exists)
        #endif
        Attachment.record(app.screenshot().pngRepresentation, named: "Adapter.png")
        app.buttons["Done"].tap()
        let simulation = app.buttons["Try Simulation"]
        try #require(simulation.waitForExistence(timeout: 4))
        #expect(!app.buttons["widget.speed"].exists)
        #expect(!app.buttons["Check engine"].exists)
        #expect(!app.buttons["activeWarnings"].exists)
        Attachment.record(app.screenshot().pngRepresentation, named: "Disconnected.png")
        simulation.tap()
        #expect(app.buttons["widget.speed"].waitForExistence(timeout: 4))
    }
}
