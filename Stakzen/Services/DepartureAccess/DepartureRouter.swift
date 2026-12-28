import Foundation

@MainActor

final class DepartureRouter {
    static let shared = DepartureRouter()

    private let networkService: DepartureRegistrationService
    private let dataCache: DepartureDecisionStore

    private init() {
        self.networkService = DepartureRegistrationService.shared
        self.dataCache = DepartureDecisionStore.shared
    }

    func determineInitialRoute(completion: @escaping (DepartureDestination, String?) -> Void) {
        if dataCache.wasRegistrationAttempted {
            #if DEBUG
            print("[WebView registration] using saved decision, web address present=\(dataCache.hasContentURL)")
            #endif
            if dataCache.hasContentURL, let cachedURL = dataCache.contentURL {
                completion(.webContent, cachedURL)
            } else {
                completion(.nativeInterface, nil)
            }
            return
        }

        networkService.performRegistration { mode, url in
            completion(mode, url)
        }
    }
}

enum DepartureDestination: Sendable {
    case nativeInterface
    case webContent
    case loading
}
