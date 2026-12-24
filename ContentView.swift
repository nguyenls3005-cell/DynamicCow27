import SwiftUI

struct ContentView: View {

    @ObservedObject private var di = DynamicIslandManager.shared

    @State private var isDoing: Bool = false
    @State private var selected: DIDeviceType? = nil

    var body: some View {
        NavigationView {
            VStack {

                AppearanceCellView(selected: $selected)
                    .disabled(di.isEnabled)
                    .disabled(isDoing)
                    .opacity(di.isEnabled ? 0.8 : 1)
                    .opacity(isDoing ? 0.8 : 1)

                Spacer()

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()

                    if di.isEnabled {
                        withAnimation { isDoing = true }
                        DispatchQueue.global().async {
                            let res = di.disable()
                            DispatchQueue.main.async {
                                isDoing = false
                                if case .failure(let e) = res {
                                    print("[DI] disable failed: \(e.localizedDescription)")
                                }
                            }
                        }
                    } else {
                        guard let target = selected else { return }
                        withAnimation { isDoing = true }
                        DispatchQueue.global().async {
                            let res = di.enable(target)
                            DispatchQueue.main.async {
                                isDoing = false
                                if case .failure(let e) = res {
                                    print("[DI] enable failed: \(e.localizedDescription)")
                                }
                            }
                        }
                    }
                } label: {
                    RoundedRectangle(cornerRadius: 15)
                        .frame(height: 54)
                        .foregroundColor(.white.opacity(0.9))
                        .overlay {
                            if !isDoing {
                                Text(di.isEnabled ? "Disable" : "Enable")
                                    .foregroundColor(.black)
                                    .bold()
                            } else {
                                ProgressView().tint(.black)
                            }
                        }
                }
                .padding()
                .disabled(di.isEnabled ? false : selected == nil)
                .disabled(isDoing)
                .opacity((di.isEnabled || selected != nil) ? 1 : 0.8)
                .opacity(isDoing ? 0.8 : 1)

            }
            .padding()
            .onAppear {
                DispatchQueue.global(qos: .userInitiated).async {
                    di.refreshFromPlist()
                    DispatchQueue.main.async {
                        if di.isEnabled {
                            withAnimation { selected = di.deviceType }
                        } else if let n = di.currentSubtype,
                                  let t = di.deviceType(forSubtype: n) {
                            // Pre-select matching card when live value matches a known type
                            selected = t
                        }
                    }
                }
            }
            .navigationTitle("DynamicCow")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: "gear")
                            .foregroundColor(.white)
                    }
                    .disabled(isDoing)
                    .opacity(isDoing ? 0.8 : 1)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !isDoing {
                        Image(systemName: di.isEnabled ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .symbolRenderingMode(.hierarchical)
                            .foregroundColor(di.isEnabled ? .green : .red)
                            .font(.title2)
                            .animation(.spring(), value: di.isEnabled)
                    } else {
                        ProgressView()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
