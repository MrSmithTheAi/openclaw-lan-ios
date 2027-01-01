import SwiftUI
import OpenClawLANCore

/// Settings for the gateway address.
struct GatewaySettingsView: View {
    @AppStorage("gatewayHost") private var host: String = ""
    @AppStorage("gatewayPort") private var port: Int = 18789
    @AppStorage("gatewayUseTLS") private var useTLS: Bool = true
    @AppStorage("gatewaySharedSecret") private var sharedSecret: String = ""
    @AppStorage("gatewayTLSPin") private var tlsPin: String = ""

    var body: some View {
        Form {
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
                Text("If your gateway uses a self-signed certificate, enter its SHA-256 fingerprint here, for example CC:F2:87:7B:...:51:B4. Find it with: openssl x509 -in ~/.openclaw/gateway/tls/gateway-cert.pem -noout -fingerprint -sha256")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Gateway")
    }
}
