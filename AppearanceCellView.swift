import SwiftUI

struct AppearanceCellView: View {

    @Binding var selected: DIDeviceType?
    @ObservedObject private var di = DynamicIslandManager.shared

    /// Currently chosen “other” subtype (nil = using one of the two primary cards)
    private var otherSelection: DIDeviceType? {
        guard let s = selected, !s.isPrimary else { return nil }
        return s
    }

    var body: some View {
        List {
            // MARK: Live status from MobileGestalt
            Section {
                HStack {
                    Text("Current subtype")
                    Spacer()
                    Text(di.currentSubtypeLabel)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            } header: {
                Text("MobileGestalt")
            } footer: {
                Text("Read live from com.apple.MobileGestalt.plist. Updates after Enable / Disable.")
            }

            // MARK: Primary layout — same look as original DynamicCow
            Section {
                HStack(spacing: 10) {
                    primaryCard(
                        .iPhoneAir,
                        title: "iPhone Air",
                        isOn: selected == .iPhoneAir
                    )
                    Spacer()
                    primaryCard(
                        .iPhone18Pro,
                        title: "iPhone 18 Pro\nPro Max",
                        isOn: selected == .iPhone18Pro
                    )
                }
                .padding(.vertical, 4)
            } header: {
                Text("Layout")
            } footer: {
                Text("Choose between the iPhone Air and the iPhone 18 Pro / Pro Max layout before start.")
                    .padding(.top, 2)
            }

            // MARK: Other subtypes — picker row like “Device artwork (subtype)”
            Section {
                HStack {
                    Text("Device artwork (subtype)")
                        .foregroundColor(.primary)
                    Spacer()
                    Menu {
                        Button {
                            if let s = selected, !s.isPrimary {
                                selected = nil
                            }
                        } label: {
                            labelRow("None", checked: otherSelection == nil)
                        }
                        Divider()
                        ForEach(DIDeviceType.otherCases) { device in
                            Button {
                                withAnimation {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    selected = device
                                }
                            } label: {
                                labelRow(
                                    "\(device.subtype) (\(device.label))",
                                    checked: selected == device
                                )
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(otherMenuTitle)
                                .foregroundColor(.accentColor)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.accentColor)
                        }
                    }
                }
            } footer: {
                Text("Tap to pick another Dynamic Island / resolution key. Selecting one also writes the matching IOKit canvas unless “Don’t fix status bar” is on.")
            }

            // MARK: Options
            Section {
                Toggle(isOn: Binding(
                    get: { di.dontFixStatusBar },
                    set: { di.setDontFixStatusBar($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Don’t fix status bar")
                        Text("When on, only the MobileGestalt subtype key is changed — no IOKit resolution file.")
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
        .onAppear {
            DispatchQueue.global(qos: .userInitiated).async {
                di.refreshFromPlist()
            }
        }
    }

    private var otherMenuTitle: String {
        if let o = otherSelection {
            return "\(o.subtype) (\(o.label))"
        }
        return "None"
    }

    @ViewBuilder
    private func labelRow(_ title: String, checked: Bool) -> some View {
        HStack {
            Text(title)
            if checked {
                Spacer()
                Image(systemName: "checkmark")
            }
        }
    }

    @ViewBuilder
    private func primaryCard(_ type: DIDeviceType, title: String, isOn: Bool) -> some View {
        VStack(alignment: .center, spacing: 10) {
            Image(systemName: "iphone.gen3")
                .font(.system(size: 120))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white.opacity(0.7))

            Text(title)
                .multilineTextAlignment(.center)

            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .foregroundColor(isOn ? .white : .secondary)
                .font(.title)
                .padding([.horizontal, .top])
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
