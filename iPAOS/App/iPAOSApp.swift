import SwiftUI

@main
struct iPAOSApp: App {
    @StateObject private var runtime = AgentRuntime()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(runtime)
                .onOpenURL { url in
                    runtime.handleCallback(url)
                }
        }
    }
}
