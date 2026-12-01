import SwiftUI

@main
struct DonglemaApp: App {
    @StateObject private var purchaseManager = PurchaseManager()

    init() {
        MediaLoader.cleanupTemporaryFiles()
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(purchaseManager)
                .preferredColorScheme(.light)
        }
    }
}
