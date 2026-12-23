import SwiftUI

struct AppearanceCellView: View {

    @Binding var checkedAir: Bool
    @Binding var checkedPro: Bool

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    VStack(alignment: .center, spacing: 10) {
                        Image(systemName: "iphone.gen3")
                            .font(.system(size: 120))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.white.opacity(0.7))

                        Text("iPhone Air")
                            .multilineTextAlignment(.center)

                        Image(systemName: checkedAir ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(checkedAir ? .white : .secondary)
                            .font(.title)
                            .padding([.horizontal, .top])
                    }
                    .onTapGesture {
                        withAnimation {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            checkedPro = false
                            self.checkedAir = true
                        }
                    }

                    Spacer()

                    VStack(alignment: .center, spacing: 10) {
                        Image(systemName: "iphone.gen3")
                            .font(.system(size: 120))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.white.opacity(0.7))

                        Text("iPhone 18 Pro\nPro Max")
                            .multilineTextAlignment(.center)

                        Image(systemName: checkedPro ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(checkedPro ? .white : .secondary)
                            .font(.title)
                            .padding([.horizontal, .top])
                    }
                    .onTapGesture {
                        withAnimation {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            checkedAir = false
                            self.checkedPro = true
                        }
                    }
                }
                .padding()
            } header: {
                Text("Layout")
            } footer: {
                Text("Choose between the iPhone Air and the iPhone 18 Pro / Pro Max layout before start.")
                    .padding(.top)
            }
        }
        .listStyle(.insetGrouped)
        .listRowSeparator(.hidden)
        .scrollDisabled(true)
    }
}