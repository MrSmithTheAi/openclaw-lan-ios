import SwiftUI
import OpenClawLANCore

/// App entry point.
///
/// The model is created in `ChatRootView` rather than here. SwiftUI's `App`
/// protocol is not guaranteed to be main-actor isolated, while `View` is, and
/// `ChatModel` is a `@MainActor` type. Creating it from a `View` keeps the
/// initialization on the main actor under Swift 6 strict concurrency.
@main
struct OpenClawLANApp: App {
    var body: some Scene {
        WindowGroup {
            ChatRootView()
        }
    }
}

/// Hosts the chat screen and owns the model.
struct ChatRootView: View {
    @StateObject private var model = ChatModel(endpoint: ChatModel.storedEndpoint())

    var body: some View {
        ChatView(model: model)
    }
}
