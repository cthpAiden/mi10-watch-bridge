import SwiftUI

/// The iPhone app is only a container. watchOS apps are installed through the
/// paired iPhone, so the watch app has to ship inside an iOS app.
@main
struct HostApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 16) {
                Text("AW Bridge")
                    .font(.largeTitle)
                    .bold()
                Text("This app is only a shell for installing the watch app.")
                Text("Open the Watch app on the iPhone, scroll down to Available Apps and tap Install next to AW Bridge.")
                    .foregroundColor(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding()
        }
    }
}
