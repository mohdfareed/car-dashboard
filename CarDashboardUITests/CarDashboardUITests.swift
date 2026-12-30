import Foundation
import Testing
import XCUIAutomation

@MainActor
struct CarDashboardUITests {
    @Test func dashboardAndDiagnostics() async throws {
        #if targetEnvironment(simulator)
            let hinge = XCUIDevice.shared.hinge
            let originalAngle = hinge?.angle
            defer {
                if let originalAngle { hinge?.angle = originalAngle }
            }
            hinge?.angle = 0
        #endif

        let app = XCUIApplication()
        app.launchArguments = ["-UITesting"]
        app.launch()
        let speed = app.buttons["widget.speed"]
        let edit = app.buttons["editDashboard"]
        try #require(speed.waitForExistence(timeout: 10))
        #expect(speed.isHittable && edit.isHittable)
        Attachment.record(app.screenshot().pngRepresentation, named: "Dashboard.png")

        #if targetEnvironment(simulator)
            if let hinge {
                let window = app.windows.firstMatch
                let folded = window.frame
                hinge.angle = .pi
                let deadline = ContinuousClock.now + .seconds(10)
                while ContinuousClock.now < deadline {
                    let frame = window.frame
                    if frame.width * frame.height > folded.width * folded.height
                        && speed.isHittable && edit.isHittable
                    {
                        break
                    }
                    try await Task.sleep(for: .milliseconds(200))
                }
                let opened = window.frame
                try #require(opened.width * opened.height > folded.width * folded.height)
                #expect(speed.isHittable && edit.isHittable)
                Attachment.record(app.screenshot().pngRepresentation, named: "Unfolded.png")
            }
        #endif

        edit.tap()
        let remove = app.buttons["toggle.speed"]
        try #require(remove.waitForExistence(timeout: 4))
        remove.tap()
        app.buttons["Done"].tap()
        try #require(edit.waitForExistence(timeout: 4))
        #expect(speed.waitForNonExistence(timeout: 4))

        app.descendants(matching: .any).matching(identifier: "Diagnostics").firstMatch.tap()
        #expect(app.buttons["troubleCodes"].waitForExistence(timeout: 4))
    }
}
