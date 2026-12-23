import Foundation
import Observation
import VAUCore
import VAUNetworking

/// Session-scoped results shared by Home and the detail screen. Tasks, documents
/// and individual appeals remain local to the detail screen.
@Observable
final class DisciplineResultsFeed {
    let endpoints: DisciplineEndpoints
    private(set) var results: [DisciplineResultItem]?
    private(set) var failed = false
    @ObservationIgnored private var updatedAt: Date?
    @ObservationIgnored private var pending: Task<[DisciplineResultItem], Error>?

    init(endpoints: DisciplineEndpoints) {
        self.endpoints = endpoints
    }

    convenience init(environment: AppEnvironment, platformBridge: any PlatformBridge) {
        self.init(endpoints: DisciplineEndpoints(
            environment: environment,
            cookieProvider: { force in
                try await platformBridge.acquirePortalCookieHeader(for: .portalWeb, forceRefresh: force)
            }
        ))
    }

    // A recent result can be shown while the detail screen fetches tasks and appeals.
    var recentResults: [DisciplineResultItem]? {
        guard !failed, let updatedAt, Date().timeIntervalSince(updatedAt) < 5 * 60 else { return nil }
        return results
    }

    @discardableResult
    func load(force: Bool = false) async throws -> [DisciplineResultItem] {
        if let pending { return try await pending.value }
        if !force, let recentResults { return recentResults }
        let request = Task {
            defer { pending = nil }
            do {
                let items = try await endpoints.fetchMyResults()
                results = items
                updatedAt = Date()
                failed = false
                return items
            } catch {
                failed = true
                throw error
            }
        }
        pending = request
        return try await request.value
    }
}
