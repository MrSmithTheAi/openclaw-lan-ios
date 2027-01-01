import SwiftUI
import OpenClawLANCore

/// App entry point.
@main
struct OpenClawLANApp: App {
    @StateObject private var model = ChatModel(endpoint: ChatModel.storedEndpoint())

    var body: some Scene {
        WindowGroup {
            ChatView(model: model)
        }
    }
}
