import SwiftUI

@main
struct ToricAlignApp: App {
    @StateObject private var store = CaseStore()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .persistentSystemOverlays(.hidden)
        }
    }
}
