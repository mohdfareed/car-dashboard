//
//  CarDashboardUITests.swift
//  CarDashboardUITests
//
//  Created by Mohammed Fareed on 12/26/26.
//

import Foundation
import Testing
import XCUIAutomation

@MainActor
struct CarDashboardUITests {
    @Test func launch() async throws {
        #if targetEnvironment(simulator)
            let hinge = XCUIDevice.shared.hinge
            let originalAngle = hinge?.angle

            defer {
                if let originalAngle { hinge?.angle = originalAngle }
            }

            hinge?.angle = 0
        #endif

        let app = XCUIApplication()
        app.launch()

        try #require(app.wait(for: .runningForeground, timeout: 10))
        let icon = app.images["appIcon"]
        try #require(icon.waitForExistence(timeout: 5))

        #expect(!icon.label.isEmpty)
        #expect(icon.isHittable)

        #if targetEnvironment(simulator)
            guard let hinge else { return }
            let window = app.windows.firstMatch
            let closed = window.frame
            #expect(closed.contains(icon.frame))

            hinge.angle = .pi
            let deadline = ContinuousClock.now + .seconds(10)
            while ContinuousClock.now < deadline {
                let frame = window.frame
                if frame.width * frame.height > closed.width * closed.height && icon.isHittable {
                    break
                }
                try await Task.sleep(for: .milliseconds(250))
            }

            let opened = window.frame
            #expect(opened.width * opened.height > closed.width * closed.height)
            #expect(icon.isHittable)
            #expect(opened.contains(icon.frame))
        #endif
    }
}
