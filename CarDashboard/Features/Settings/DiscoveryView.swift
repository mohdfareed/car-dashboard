import SwiftUI

/// All sources use the same status rows. A received warning is a working signal,
/// regardless of whether that warning is on or off.
struct FeatureChecklist: View {
    let sections: [FeatureSection]

    var body: some View {
        ForEach(sections, id: \.title) { section in
            Section(section.title) {
                ForEach(section.rows.indices, id: \.self) { index in
                    let item = section.rows[index]
                    row(item.name, item.status)
                }
            }
        }
    }

    private func row(_ title: String, _ status: FeatureStatus) -> some View {
        LabeledContent {
            Text(status.rawValue)
        } label: {
            Label {
                Text(title)
            } icon: {
                switch status {
                case .received, .configured:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .saved:
                    Image(systemName: "clock")
                case .simulated:
                    Image(systemName: "play.circle")
                case .noReply, .partial, .unverified:
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                case .unavailable:
                    Image(systemName: "minus.circle").foregroundStyle(.secondary)
                default:
                    Image(systemName: "circle.dashed").foregroundStyle(.secondary)
                }
            }
        }
    }
}
