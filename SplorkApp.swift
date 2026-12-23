import SwiftUI

@main
struct SplorkApp: App {
    init() {
        Console.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}