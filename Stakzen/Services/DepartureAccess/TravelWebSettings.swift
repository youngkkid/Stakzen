import Foundation

@MainActor
enum TravelWebSettings {
    static func apply() {
        guard let configured = Bundle.main.object(forInfoDictionaryKey: "WebViewRegistrationURL") as? String,
              let endpoint = httpsURL(configured) else { return }
        DepartureRegistrationSettings.configure(host: endpoint.absoluteString, path: "")
    }

    static func contentURL(_ value: String) -> URL? {
        let candidate = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return nil }
        if URLComponents(string: candidate)?.scheme != nil {
            return httpsURL(candidate)
        }
        return httpsURL("https://" + candidate)
    }

    static func httpsURL(_ value: String) -> URL? {
        let candidate = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: candidate),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else { return nil }
        return components.url
    }
}
