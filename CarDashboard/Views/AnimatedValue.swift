import SwiftUI

/// Keep the formatting stable and roll only the changing digits.
struct AnimatedValue: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String
    let value: Double?

    init(_ text: String, value: Double?) {
        self.text = text
        self.value = value
    }

    var body: some View {
        Text(text)
            .contentTransition(
                reduceMotion || value == nil ? .identity : .numericText(value: value ?? 0)
            )
            .animation(reduceMotion || value == nil ? nil : .smooth(duration: 0.2), value: text)
    }
}
