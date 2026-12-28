import SwiftUI

struct DepartureLaunchScreen<NativeContent: View>: View {
    let loadingBackground: Color
    @ViewBuilder let nativeContent: () -> NativeContent
    @State private var mode: DepartureDestination = .loading
    @State private var contentURL: URL?

    var body: some View {
        Group {
            switch mode {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(loadingBackground.ignoresSafeArea())
            case .nativeInterface, .webContent:
                if let contentURL {
                    TravelBrowserScreen(url: contentURL.absoluteString)
                } else {
                    nativeContent()
                }
            }
        }
        .task {
            guard case .loading = mode else { return }
            guard !DepartureRegistrationSettings.registrationEndpoint.isEmpty else {
                mode = .nativeInterface
                return
            }
            DepartureRouter.shared.determineInitialRoute { route, returnedURL in
                if case .webContent = route {
                    contentURL = returnedURL.flatMap { TravelWebSettings.contentURL($0) }
                }
                mode = route
            }
        }
    }
}
