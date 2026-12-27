import SwiftUI

struct AppIcon: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Color.white
            Image(.iconDial).resizable()
            Image(.iconNeedle).resizable()
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.225))
    }
}
