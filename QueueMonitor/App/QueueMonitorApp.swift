import SwiftUI

/// Entry point. One window, resizable — the dashboard needs to be dragged
/// around a 13-inch screen, so no `windowResizability(.contentSize)` here.
@main
struct QueueMonitorApp: App {
    var body: some Scene {
        WindowGroup("Queue Monitor") {
            ContentView()
        }
        .defaultSize(width: 620, height: 520)
    }
}
