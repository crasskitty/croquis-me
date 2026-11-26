import SwiftData
import SwiftUI

@main
struct CroquisMeApp: App {
    init() {
        StudioChrome.install()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Studio.madder)
        }
        .modelContainer(for: [Croquis.self, Design.self])
    }
}
