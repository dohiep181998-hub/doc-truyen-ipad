import SwiftUI

@main
struct DocTruyenIPadApp: App {
    @StateObject private var library = LibraryStore()
    @StateObject private var settings = ReaderSettings()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(library)
                .environmentObject(settings)
                .preferredColorScheme(settings.theme.preferredColorScheme)
                .onOpenURL { url in
                    library.handleOpenURL(url)
                }
        }
    }
}
