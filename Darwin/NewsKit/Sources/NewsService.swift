import Foundation

public struct NewsChannelLogoCollection {
    public enum Theme {
        case mask
    }

    public func url(for theme: Theme) -> URL? { nil }
}

public struct NewsChannel {
    public let id: String
    public let name: String
    public let logo: NewsChannelLogoCollection
}

public struct NewsArticle {
    public let id: String
    public let title: String
    public let url: URL
    public let thumbnailURL: URL?
    public let publishDate: Date
    public let channel: NewsChannel
}

/// The local weather provider has no news articles. Empty article lookups
/// complete without a network request; article IDs require a news service.
public final class NewsService: @unchecked Sendable {
    public static let shared = NewsService()
    public var storeFrontID: String { "" }

    public func fetchArticles(for identifiers: [String]) async throws -> [NewsArticle] {
        guard identifiers.isEmpty else {
            throw NSError(domain: NSURLErrorDomain, code: NSURLErrorResourceUnavailable)
        }
        return []
    }
}
