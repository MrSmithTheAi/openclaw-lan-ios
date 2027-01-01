import SwiftUI
import OpenClawLANCore

/// The main chat screen.
struct ChatView: View {
    @ObservedObject var model: ChatModel

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                sessionPicker
                Divider()
                transcript
                Divider()
                composer
            }
            .navigationTitle("OpenClaw")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    connectionBadge
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            if model.connection.isConnected {
                                await model.disconnect()
                            } else {
                                await model.connect()
                            }
                        }
                    } label: {
                        Image(systemName: model.connection.isConnected ? "bolt.horizontal.circle.fill" : "bolt.horizontal.circle")
                    }
                }
            }
        }
        .task {
            if !model.connection.isConnected {
                await model.connect()
            }
        }
    }

    // MARK: - Pieces

    @ViewBuilder
    private var connectionBadge: some View {
        switch model.connection {
        case .idle:
            Label("Idle", systemImage: "circle.dashed").font(.caption)
        case .connecting:
            Label("Connecting", systemImage: "circle.dotted").font(.caption)
        case .pairingRequired:
            Label("Approval needed", systemImage: "lock.trianglebadge.exclamationmark").font(.caption)
        case .connected(let hello):
            Label(hello.serverVersion, systemImage: "checkmark.shield").font(.caption)
        case .failed:
            Label("Failed", systemImage: "exclamationmark.triangle").font(.caption)
        }
    }

    private var sessionPicker: some View {
        Picker("Session", selection: Binding(
            get: { model.selectedSessionKey ?? "" },
            set: { key in Task { await model.selectSession(key) } }
        )) {
            ForEach(model.sessions) { session in
                Text(session.title).tag(session.key)
            }
        }
        .pickerStyle(.menu)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var transcript: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(model.messages) { message in
                    MessageBubble(message: message)
                }
                if !model.streamingText.isEmpty {
                    MessageBubble(
                        message: ChatMessage(
                            id: "streaming",
                            role: .assistant,
                            text: model.streamingText,
                            isStreaming: true
                        )
                    )
                }
            }
            .padding()
        }
        .overlay {
            if case .pairingRequired(let requestId) = model.connection {
                PairingView(requestId: requestId) {
                    Task { await model.retryAfterPairing() }
                }
            } else if case .failed(let message) = model.connection {
                ContentUnavailableView(
                    "Cannot reach the gateway",
                    systemImage: "wifi.exclamationmark",
                    description: Text(message)
                )
            } else if model.messages.isEmpty && model.connection.isConnected {
                ContentUnavailableView(
                    "No messages yet",
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text("Send a message to start a run.")
                )
            }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message", text: $model.draft, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...6)
                .onSubmit { Task { await model.send() } }
            Button {
                Task { await model.send() }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
            }
            .disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSending)
        }
        .padding()
    }
}

/// One message bubble.
struct MessageBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 4) {
                Text(message.text)
                    .textSelection(.enabled)
                if message.isStreaming {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(10)
            .background(background)
            .foregroundStyle(message.role == .user ? Color.white : Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            if message.role != .user { Spacer(minLength: 40) }
        }
    }

    private var background: Color {
        switch message.role {
        case .user: return .accentColor
        case .assistant: return Color.secondary.opacity(0.12)
        case .system: return Color.orange.opacity(0.15)
        }
    }
}

/// Shown while the Gateway waits for a human to approve this device.
struct PairingView: View {
    let requestId: String?
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.largeTitle)
            Text("Approve this device")
                .font(.headline)
            Text("On the gateway host, run:\n\nopenclaw devices list\nopenclaw devices approve")
                .font(.footnote.monospaced())
                .textSelection(.enabled)
            if let requestId {
                Text("Request ID: \(requestId)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
            Button("Check again", action: onRetry)
                .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }
}
