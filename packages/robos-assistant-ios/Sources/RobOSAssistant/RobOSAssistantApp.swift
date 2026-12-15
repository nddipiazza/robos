import Foundation
import RobOSAssistantCore

#if canImport(SwiftUI)
import SwiftUI

@main
struct RobOSAssistantApp: App {
    @StateObject private var coordinator = AssistantCoordinator()

    var body: some Scene {
        WindowGroup {
            RobOSAssistantRootView(coordinator: coordinator)
        }
    }
}
#else
public enum RobOSAssistantLinuxPlaceholder {
    public static let moduleReady = true
}
#endif
