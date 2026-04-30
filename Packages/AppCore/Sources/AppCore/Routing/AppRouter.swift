import Combine
import Foundation

public enum AppRoute: Hashable, Sendable {
    case landing
    case intake
    case scanning
    case interview
    case reviewAndSend
    case success
}

public final class AppRouter: ObservableObject {
    @Published public private(set) var path: [AppRoute] = []

    public init() {}

    public func push(_ route: AppRoute) {
        path.append(route)
    }

    public func pop() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    public func reset() {
        path.removeAll()
    }
}
