import Foundation
#if canImport(UIKit)
import UIKit
#endif

struct DepartureRegistrationResponse: Decodable, Sendable {
    let success: Bool
    let app_data: String?

    var contentURL: String? {
        guard success, let urlString = app_data, !urlString.isEmpty else {
            return nil
        }
        return urlString
    }
}

struct DepartureRegistrationRequest: Codable, Sendable {
    let bundle: String
    let push_token: String
    let advertising_id: String
    let appsflyer_id: String
}

@MainActor

final class DepartureRegistrationService {
    static let shared = DepartureRegistrationService()

    private let session: URLSession
    private let registrationGate = DepartureRegistrationGate()

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = HTTPCookieStorage.shared
        configuration.httpShouldSetCookies = true
        configuration.httpCookieAcceptPolicy = .always
        configuration.timeoutIntervalForRequest = DepartureRegistrationSettings.networkTimeout
        configuration.timeoutIntervalForResource = DepartureRegistrationSettings.networkTimeout

        self.session = URLSession(configuration: configuration)
    }

    init(session: URLSession) {
        self.session = session
    }

    private func getBundleIdentifier() -> String {
        Bundle.main.bundleIdentifier ?? ""
    }

    func performRegistration(
        pushToken: String = "",
        advertisingId: String = "",
        appsflyerId: String = "",
        completion: @escaping (DepartureDestination, String?) -> Void
    ) {
        let gate = registrationGate
        guard gate.begin(completion) else { return }
        DepartureSessionStore.restore()
        if let cached = DepartureDecisionStore.shared.contentURL, !cached.isEmpty {
            gate.finish(.webContent, cached)
            return
        }
        if DepartureDecisionStore.shared.wasRegistrationAttempted {
            gate.finish(.nativeInterface, nil)
            return
        }

        let bundle = getBundleIdentifier()
        let requestBody = DepartureRegistrationRequest(
            bundle: bundle,
            push_token: pushToken,
            advertising_id: advertisingId,
            appsflyer_id: appsflyerId
        )

        guard let url = URL(string: DepartureRegistrationSettings.registrationEndpoint) else {
            gate.finish(.nativeInterface, nil)
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        #if canImport(UIKit)
        request.setValue(DepartureRegistrationSettings.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        #endif

        do {
            request.httpBody = try JSONEncoder().encode(requestBody)
        } catch {
            gate.finish(.nativeInterface, nil)
            return
        }

        Task {
            #if DEBUG
            let started = Date()
            #endif
            do {
                let (data, response) = try await session.data(for: request)
                let http = response as? HTTPURLResponse
                #if DEBUG
                print("[WebView registration] HTTP \(http?.statusCode ?? 0) after \(Date().timeIntervalSince(started)) s")
                #endif
                DepartureSessionStore.store(response: http)
                DepartureSessionStore.persist()
                guard let http, (200..<300).contains(http.statusCode) else {
                    let cached = Self.cachedResult()
                    gate.finish(cached.0, cached.1)
                    return
                }
                let registrationData = try JSONDecoder().decode(DepartureRegistrationResponse.self, from: data)
                    #if DEBUG
                    let hasPage = registrationData.contentURL != nil
                    print("[WebView registration] success=\(registrationData.success), web address supplied=\(hasPage)")
                    #endif
                    if let contentURL = registrationData.contentURL {
                        DepartureDecisionStore.shared.saveContentURL(contentURL)
                        gate.finish(.webContent, contentURL)
                    } else {
                        DepartureDecisionStore.shared.wasRegistrationAttempted = true
                        let cached = Self.cachedResult()
                        gate.finish(cached.0, cached.1)
                    }
            } catch {
                #if DEBUG
                let failure = error as NSError
                print("[WebView registration] \(failure.domain) code \(failure.code) after \(Date().timeIntervalSince(started)) s")
                #endif
                let cached = Self.cachedResult()
                gate.finish(cached.0, cached.1)
            }
        }
    }

    private static func cachedResult() -> (DepartureDestination, String?) {
        if let cached = DepartureDecisionStore.shared.contentURL, !cached.isEmpty {
            return (.webContent, cached)
        }
        return (.nativeInterface, nil)
    }

    func verifyURLAvailability(urlString: String, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: urlString) else { completion(false); return }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        Task {
            do {
                let (_, response) = try await session.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 500
                completion(code != 404 && code < 500)
            } catch { completion(false) }
        }
    }
}

@MainActor
final class DepartureRegistrationGate {
    private var started = false
    private var finished = false
    private var result: (DepartureDestination, String?)?
    private var waiters: [(DepartureDestination, String?) -> Void] = []

    /// `true` only for the first caller in this process. Later callers share that result.
    func begin(_ completion: @escaping (DepartureDestination, String?) -> Void) -> Bool {
        if let result, finished {
            let replay = result
            DispatchQueue.main.async { completion(replay.0, replay.1) }
            return false
        }
        waiters.append(completion)
        if started { return false }
        started = true
        return true
    }

    func finish(_ mode: DepartureDestination, _ url: String?) {
        finished = true
        result = (mode, url)
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter(mode, url)
        }
    }
}
