import SwiftUI

@main
struct RejiCamApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true } // reji sırasında ekran kapanmasın
        }
    }
}
