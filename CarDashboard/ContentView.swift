//
//  ContentView.swift
//  CarDashboard
//
//  Created by Mohammed Fareed on 12/26/26.
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        AppIcon(size: 240)
            .accessibilityLabel("App icon")
            .accessibilityIdentifier("appIcon")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.appBackground)
    }
}

#Preview {
    ContentView()
}
