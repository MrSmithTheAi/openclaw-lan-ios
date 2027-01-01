import SwiftUI
import OpenClawLANCore

/// Settings for the gateway address.
struct GatewaySettingsView: View {
    @AppStorage("gatewayHost") private var host: String = ""
    @AppStorage("gatewayPort") private var port: Int = 18789
    @AppStorage("gatewayUseTLS") private var useTLS: Bool = true
    @AppStorage("gatewaySharedSecret") private var sharedSecret: String = ""

    var body: some View {
        Form {
            Section("Gateway") {
                TextField("Host (LAN address or .local name)", text: $host)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Stepper("Port: \(port)", value: $port, in: 1...65535)
                Toggle("Use TLS (wss)", isOn: $useTLS)
                SecureField("Gateway token or password (optional)", text: $sharedSecret)
            }
            Section {
                Text("This app only connects to private local addresses. Public hosts and unencrypted LAN connections are refused.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Gateway")
    }
}

/// App entry point.
@main
struct OpenClawLANApp: App {
    @State private var model: ChatModel

    init() {
        let defaults = UserDefaults.standard
        let host = defaults.string(forKey: "gatewayHost") ?? ""
        let port = defaults.object(forKey: "gatewayPort") as? Int ?? 18789
        let useTLS = defaults.object(forKey: "gatewayUseTLS") as? Bool ?? true
        let secret = defaults.string(forKey: "gatewaySharedSecret") ?? ""

        let endpoint = GatewayEndpoint(
            host: host,
            port: port,
            usesTLS: useTLS,
            sharedSecret: secret.isEmpty ? nil : secret
        )
        _model = StateObject(wrappedValue: ChatModel(endpoint: endpoint))
    }

    var body: some Scene {
        WindowGroup {
            ChatView(model: model)
        }
    }
}
