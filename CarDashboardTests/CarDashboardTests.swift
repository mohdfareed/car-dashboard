//
//  CarDashboardTests.swift
//  CarDashboardTests
//
//  Created by Mohammed Fareed on 12/26/26.
//

import Testing
import UIKit

@testable import CarDashboard

struct CarDashboardTests {

    @Test @MainActor
    func primaryIconLoads() throws {
        let image = try #require(AppIcon.image)
        #expect(image.size.width > 0)
        #expect(image.size.width == image.size.height)
    }
}
