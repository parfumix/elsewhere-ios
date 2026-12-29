import SwiftUI

@main
struct ElsewhereApp: App {
    @State private var field = Field()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(field)
                .preferredColorScheme(.dark)
                .statusBarHidden()
        }
    }
}
