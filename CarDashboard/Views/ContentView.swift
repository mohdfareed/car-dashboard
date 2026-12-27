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
