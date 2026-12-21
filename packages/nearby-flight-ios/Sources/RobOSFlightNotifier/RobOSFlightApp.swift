import Foundation

#if canImport(SwiftUI)
import SwiftUI

@main
struct RobOSFlightNotifierApp: App {
    @StateObject private var store = FlightStore(defaultHostIp: "192.168.1.25")

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
        }
    }
}
#else
public enum RobOSFlightNotifierLinuxPlaceholder {
    public static let moduleReady = true
}
#endif
