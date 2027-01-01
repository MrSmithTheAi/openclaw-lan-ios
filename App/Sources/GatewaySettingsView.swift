import SwiftUI
import OpenClawLANCore

/// Settings for the gateway address.
struct GatewaySettingsView: View {
    @AppStorage("gatewayHost") private var host: String = ""
    @AppStorage("gatewayPort") private var port: Int = 18789
    @AppStorage("gatewayUseTLS") private var useTLS: Bool = true
    @AppStorage("gatewaySharedSecret") private var sharedSecret: String = ""
    @AppStorage("gatewayTLSPin") private var tlsPin: String = ""
    @AppStorage("gatewayBootstrapToken") private var bootstrapToken: String = ""

    @State private var setupCodeText: String = ""
    @State private var setupCodeMessage: String?

    var body: some View {
        Form {
            Section {
                TextField("Paste a setup code", text: $setupCodeText, axis: .vertical)
                    .font(.footnote.monospaced())
                    .lineLimit(2...5)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Use setup code") { applySetupCode() }
                    .disabled(setupCodeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let setupCodeMessage {
                    Text(setupCodeMessage)
                        .font(.footnote)
                        .foregroundStyle(setupCodeMessage.hasPrefix("Setup code applied")
                            ? Color.green
                            : Color.red)
                }
            } header: {
                Text("Setup code")
            } footer: {
                Text("Get one by running 'openclaw qr' on the gateway host. The code carries the address, a pairing token, and the TLS fingerprint.")
            }

            Section("Gateway") {
                TextField("Host (LAN address or .local name)", text: $host)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Stepper("Port: \(port)", value: $port, in: 1...65535)
                Toggle("Use TLS (wss)", isOn: $useTLS)
                SecureField("Gateway token or password (optional)", text: $sharedSecret)
                TextField("TLS certificate pin (optional)", text: $tlsPin)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section {
                Text("This app only connects to private local addresses. Public hosts and unencrypted LAN connections are refused.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("If your gateway uses a self-signed certificate, enter its SHA-256 fingerprint here, for example CC:F2:87:7B:...:51:B4. A setup code fills this in for you.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Gateway")
    }

    /// Fills the settings from a setup code.
    private func applySetupCode() {
        let text = setupCodeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let code = SetupCode(string: text) else {
            setupCodeMessage = "That is not a valid setup code."
            return
        }
        if code.isExpired() {
            setupCodeMessage = "That setup code has expired. Run 'openclaw qr' again."
            return
        }

        let endpoint = code.endpoint
        host = endpoint.host
        port = endpoint.port
        useTLS = endpoint.usesTLS
        bootstrapToken = endpoint.bootstrapToken ?? ""
        if let pin = endpoint.tlsPin {
            tlsPin = pin.colonSeparated
        }
        setupCodeMessage = "Setup code applied. Save and reconnect."
    }
}
