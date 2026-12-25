import Foundation

public enum FetchResult: Sendable, Equatable {
    case notModified
    case fresh(Data, etag: String?)
}

/// One conditional GET. A protocol so tests never touch the network.
public protocol HTTPFetcher: Sendable {
    func fetch(_ url: URL, etag: String?) async throws -> FetchResult
}

public struct URLSessionFetcher: HTTPFetcher {
    public init() {}
    public func fetch(_ url: URL, etag: String?) async throws -> FetchResult {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        if let etag { req.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 304 { return .notModified }
        guard (200..<300).contains(status) else { throw BrewError.badResponse(url: url.absoluteString, status: status) }
        return .fresh(data, etag: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "ETag"))
    }
}

/// An old saved body, used because asking for a new one failed.
struct StaleCopy: Sendable {
    var savedAt: Date?
    var error: any Error
}

/// The saved copy was not used, because the caller needs the catalog as it is now and the server could not be asked.
public struct NotFresh: Error, LocalizedError, Sendable {
    public var url: String
    public var reason: String
    public var errorDescription: String? {
        "\(url) could not be read just now (\(reason)), and a saved copy is not enough to change anything by."
    }
}

/// Homebrew API bodies saved with their ETag. A body younger than `maxAge` is used without asking
/// (formulae.brew.sh sends `max-age=600`); an older one is revalidated with `If-None-Match`; when
/// the network fails, the saved body is used rather than failing.
public struct APICache: Sendable {
    public var dir: URL
    public var fetcher: any HTTPFetcher
    public var maxAge: TimeInterval
    public var now: @Sendable () -> Date
    /// For the moment something is about to be installed: the server is asked every time, however young the saved copy
    /// is, and when it does not answer with the body or "not modified" the read fails with `NotFresh`. The saved copy
    /// never stands in: what a cask needs can change between the plan and the yes.
    public var mustBeFresh = false

    public init(dir: URL, fetcher: any HTTPFetcher, maxAge: TimeInterval = 600, now: @escaping @Sendable () -> Date = Date.init) {
        self.dir = dir
        self.fetcher = fetcher
        self.maxAge = maxAge
        self.now = now
    }

    /// The body for `url`, decoded. A new body is saved only after `decode` accepts it, so an
    /// error page (a captive portal's HTML, a truncated download) never replaces a good copy;
    /// the saved copy is used instead when there is one.
    public func get<T>(_ url: URL, key: String, decode: (Data) throws -> T) async throws -> T {
        try await load(url, key: key, decode: decode).value
    }

    /// Like `get`, and says when the saved copy had to stand in for a failed request.
    func load<T>(_ url: URL, key: String, decode: (Data) throws -> T) async throws -> (value: T, stale: StaleCopy?) {
        let body = dir.appendingPathComponent(key + ".json")
        let tag = dir.appendingPathComponent(key + ".etag")
        let saved = try? Data(contentsOf: body)
        let savedValue = saved.flatMap { try? decode($0) }
        if !mustBeFresh, let savedValue, let age = modified(body).map({ now().timeIntervalSince($0) }), age >= 0, age < maxAge {
            return (savedValue, nil)
        }
        let etag = savedValue == nil ? nil : (try? String(contentsOf: tag, encoding: .utf8))
        do {
            switch try await fetcher.fetch(url, etag: etag) {
            case .notModified:
                guard let savedValue else { throw BrewError.badResponse(url: url.absoluteString, status: 304) }
                touch(body)
                return (savedValue, nil)
            case .fresh(let data, let newTag):
                let value = try decode(data)
                save(data, etag: newTag, body: body, tag: tag)
                return (value, nil)
            }
        } catch {
            if mustBeFresh {
                let why = (error as? BrewError)?.description ?? error.localizedDescription
                throw NotFresh(url: url.absoluteString, reason: why)
            }
            if let savedValue { return (savedValue, StaleCopy(savedAt: modified(body), error: error)) }
            throw error
        }
    }

    private func save(_ data: Data, etag: String?, body: URL, tag: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: body, options: .atomic)
        if let etag { try? Data(etag.utf8).write(to: tag, options: .atomic) } else { try? FileManager.default.removeItem(at: tag) }
        touch(body)
    }

    private func touch(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: now()], ofItemAtPath: url.path)
    }

    private func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}
