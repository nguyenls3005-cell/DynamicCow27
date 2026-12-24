import SwiftUI

struct AppearanceCellView: View {

    @Binding var selected: DIDeviceType?
    @ObservedObject private var di = DynamicIslandManager.shared

    var body: some View {
        List {
            // MARK: Primary layouts
            Section {
                HStack(spacing: 10) {
                    primaryCard(.iPhoneAir, title: "iPhone Air")
                    Spacer()
                    primaryCard(.iPhone18Pro, title: "iPhone 18 Pro\nPro Max")
                }
                .padding(.vertical, 4)
            } header: {
                Text("Dynamic Island")
            } footer: {
                Text("Choose between the iPhone Air and the iPhone 18 Pro / Pro Max layout.")
                    .padding(.top, 2)
            }

            // MARK: Other subtypes
            Section {
                ForEach(DIDeviceType.otherCases) { device in
                    Button {
                        withAnimation {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            selected = device
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.label)
                                    .foregroundColor(.primary)
                                Text("key \(device.subtype) · \(device.canvasWidth)×\(device.canvasHeight)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: selected == device ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(selected == device ? .white : .secondary)
                                .font(.title3)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Other subtypes")
            } footer: {
                Text("Other Dynamic Island / resolution keys. Selecting one also writes the matching IOKit canvas (unless “Don’t fix status bar” is on).")
            }

            // MARK: Don't fix status bar
            Section {
                Toggle(isOn: Binding(
                    get: { di.dontFixStatusBar },
                    set: { di.setDontFixStatusBar($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Don’t fix status bar")
                        Text("When on, only the MobileGestalt subtype key is changed — no IOKit resolution file is written.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .disabled(di.isEnabled)
            } header: {
                Text("Options")
            } footer: {
                Text(di.dontFixStatusBar
                     ? "Subtype only (no canvas / status-bar fix)."
                     : "Default: write subtype + IOKit canvas (fix status bar).")
            }
        }
        .listStyle(.insetGrouped)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private func primaryCard(_ type: DIDeviceType, title: String) -> some View {
        VStack(alignment: .center, spacing: 10) {
            Image(systemName: "iphone.gen3")
                .font(.system(size: 100))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white.opacity(0.7))

            Text(title)
                .multilineTextAlignment(.center)
                .font(.subheadline)

            Image(systemName: selected == type ? "checkmark.circle.fill" : "circle")
                .foregroundColor(selected == type ? .white : .secondary)
                .font(.title)
                .padding([.horizontal, .top], 4)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                selected = type
            }
        }
    }
}
