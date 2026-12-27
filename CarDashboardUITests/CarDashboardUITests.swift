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
        let range = app.buttons["toggle.estimatedRange"]
        try #require(range.waitForExistence(timeout: 4))
        range.tap()
        app.buttons["Done"].tap()
        try #require(app.buttons["widget.rpm"].waitForNonExistence(timeout: 4))
        let estimate = app.buttons["widget.estimatedRange"]
        try #require(estimate.waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "Range.png")
        app.buttons["widget.speed"].tap()
        try #require(app.buttons["toggleWidget"].waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "Detail.png")
        app.buttons["Done"].tap()
        app.descendants(matching: .any).matching(identifier: "All").firstMatch.tap()
        try #require(app.buttons["troubleCodes"].waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "All.png")
        app.descendants(matching: .any).matching(identifier: "Settings").firstMatch.tap()
        try #require(app.buttons["vehicle"].waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "Settings.png")
        app.buttons["vehicle"].tap()
        let fault = app.switches["simulateFault"]
        try #require(fault.waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "Source.png")
        fault.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        app.descendants(matching: .any).matching(identifier: "All").firstMatch.tap()
        app.buttons["troubleCodes"].tap()
        #expect(app.staticTexts["P0455"].waitForExistence(timeout: 4))
        let report = app.buttons["diagnosticReport"]
        if !report.isHittable { app.swipeUp() }
        try #require(report.waitForExistence(timeout: 4))
        report.tap()
        let summary = app.staticTexts["diagnosticSummary"]
        try #require(summary.waitForExistence(timeout: 4))
        #expect(summary.label.contains("Freeze frame · P0455"))
        #expect(summary.label.contains("Simulation"))
        Attachment.record(app.screenshot().pngRepresentation, named: "Report.png")
    }

    private func verifySourceChange(_ app: XCUIApplication) throws {
        app.descendants(matching: .any).matching(identifier: "Dashboard").firstMatch.tap()
        app.buttons["connection"].tap()
        let obd = app.buttons["endSimulation"]
        try #require(obd.waitForExistence(timeout: 4))
        obd.tap()
        try #require(app.buttons["retryConnection"].waitForExistence(timeout: 4))
        Attachment.record(app.screenshot().pngRepresentation, named: "Adapter.png")
        app.buttons["Done"].tap()
        let simulation = app.buttons["Try Simulation"]
        try #require(simulation.waitForExistence(timeout: 4))
        #expect(!app.buttons["widget.speed"].exists)
        #expect(!app.buttons["Check engine"].exists)
        Attachment.record(app.screenshot().pngRepresentation, named: "Disconnected.png")
        simulation.tap()
        #expect(app.buttons["widget.speed"].waitForExistence(timeout: 4))
    }
}
