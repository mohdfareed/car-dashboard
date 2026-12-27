//
//  ContentView.swift
//  CarDashboard
//
//  Created by Mohammed Fareed on 12/26/26.
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        AppIcon(size: 80)
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.appBackground)
    }
}

#Preview {
    ContentView()
}
