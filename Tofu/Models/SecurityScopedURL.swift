import Foundation

extension URL {

    /// Create a security-scoped URL object from a URL already granted with read-write access.
    ///
    /// - Returns: A `SecurityScopedURL` object wrapping the given URL.
    public func securityScoped() -> SecurityScopedURL {
        return SecurityScopedURL(inheritingExistingScopeOf: self)
    }

    /// Returns a version of the URL that is standardized and has its symbolic links resolved. Calling this may hit the disk.
    public func normalized() -> URL {
        return self.standardizedFileURL.resolvingSymlinksInPath()
    }
}

public enum SecurityScopedURLError: Error {
    case invalidUrl
    case accessDenied
    case bookmarkResolutionFailed(_ underlyingError: Error)
}

public final class SecurityScopedURL: NSObject, Sendable {

    /// Create a security-scoped URL object from a file URL already granted with read-write access. This URL will not
    /// have managed scope - it's up to the caller to manage that directly if needed.
    ///
    /// - Parameter url: The URL that's already been granted access.
    public init(inheritingExistingScopeOf url: URL) {
        assert(url.isFileURL, "Requires a file URL")
        self.url = url
        SecurityScopedURL.noteAccessingAlreadyScopedURL(url)
        self.wasGivenStaleBookmarkData = false
    }
    
    /// Create a security-scoped URL object from a file URL passed to us as already accessible by the system (i.e.,
    /// file pickers, drag-and-drop, and so on). This method will attempt to handle the inconsistencies between the
    /// various platforms and environments (iOS, Catalyst, Mac-native, etc) by falling back to a "wrapped" URL style
    /// (i.e., equivalent to intialising the object with `.init(inheritingExistingScopeOf:)`) if the system indicates
    /// that `startAccessingSecurityScopedResource()` failed.
    ///
    /// - Note: Only use this initialiser if you're confident that the system has granted access to the given URL. This
    ///         initialiser will *not* throw an error if the URL isn't actually accessible.
    ///
    /// - Parameter url: The URL.
    /// - Throws: Throws if an invalid URL was passed (i.e., not a file URL).
    public init(accessingSystemProvidedURL url: URL) throws {
        guard url.isFileURL else { throw SecurityScopedURLError.invalidUrl }
        guard SecurityScopedURL.attemptToAccess(url: url, failureBehavior: .inheritExistingScope) else {
            throw SecurityScopedURLError.accessDenied
        }
        self.url = url
        self.wasGivenStaleBookmarkData = false
    }

    /// Attempt to create a security-scoped URL object by explicitly requesting access to the given URL.
    ///
    /// This should only be used when attempting to get access to a persisted URL that wasn't persisted using
    /// security-scoped bookmark data. URLs that already have access granted to them should use `init(inheritingExistingScopeOf:)`.
    ///
    /// - Parameter url: The URL to attempt to gain access to.
    /// - Throws: Throws if an invalid URL was passed (i.e., not a file URL), or if requesting access to the URL
    ///           from the system fails.
    public init(explicitlyRequestingAccessTo url: URL) throws {
        guard url.isFileURL else { throw SecurityScopedURLError.invalidUrl }
        guard SecurityScopedURL.attemptToAccess(url: url, failureBehavior: .fail) else {
            throw SecurityScopedURLError.accessDenied
        }
        self.url = url
        self.wasGivenStaleBookmarkData = false
    }

    /// Attempts to initialise a security-scoped URL with read-write access using the given bookmark data.
    ///
    /// - Parameter bookmarkData: The bookmark data.
    /// - Returns: A `SecurityScopedURL` object managing access to the URL from the given bookmark-
    /// - Throws: Throws if resolving the bookmark failed or if access to the URL was denied.
    public init(bookmarkData: Data) throws {
        var isStale: Bool = false
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let resolvedURL = try URL(resolvingBookmarkData: bookmarkData, options: [.withoutUI, .withoutMounting],
                                  relativeTo: nil, bookmarkDataIsStale: &isStale)
        #else
        let resolvedURL = try URL(resolvingBookmarkData: bookmarkData, options: [.withoutUI, .withoutMounting, .withSecurityScope],
                                  relativeTo: nil, bookmarkDataIsStale: &isStale)
        #endif

        guard SecurityScopedURL.attemptToAccess(url: resolvedURL, failureBehavior: .inheritExistingScope) else {
            throw SecurityScopedURLError.accessDenied
        }

        self.url = resolvedURL
        self.wasGivenStaleBookmarkData = isStale
    }

    private override init() { abort() }

    public override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? SecurityScopedURL else { return false }
        return (other.url == self.url)
    }

    deinit {
        SecurityScopedURL.noteNoLongerAccessing(self)
    }

    /// The security-scoped URL. This value may be different to the original (pre-scoped) URL if the original
    /// value contained symbolic links.
    public let url: URL

    /// Returns `true` if the object was initialised with stale bookmark data.
    public let wasGivenStaleBookmarkData: Bool

    /// Attempt to generate security-scoped bookmark data from the URL.
    ///
    /// - Returns: The bookmark data, or `nil` if bookmark creation failed.
    public func generateBookmarkData() throws -> Data {
        #if os(iOS)
        return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        return try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
    }

    //MARK: - URL tracking

    private enum AccessFailureBehavior {
        case fail
        case inheritExistingScope
    }

    // We have to deal with two kinds of URLs - ones that are given to us with access already granted (from open
    // panels, etc), and ones that are created from bookmark data which need us to explicitly deal with access.
    // We need to manage them differently, but we want the rest of our codebase to not actually care.
    // TODO: Move this to NIOLockedValueBox?
    private nonisolated(unsafe) static var _unsafe_urlCache = [URL: (bookmarked: Int, wrapped: Int)]()
    private nonisolated(unsafe) static let urlCacheLock: os_unfair_lock_t = {
        var lock: os_unfair_lock_t
        lock = UnsafeMutablePointer<os_unfair_lock_s>.allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        return lock
    }()

    private static func attemptToAccess(url: URL, failureBehavior: AccessFailureBehavior) -> Bool {
        // If we already started access to the URL, there's no need to do anything but increment our count.
        // Otherwise, we try to start accessing the resource.
        os_unfair_lock_lock(urlCacheLock)
        defer { os_unfair_lock_unlock(urlCacheLock) }

        if var counts = _unsafe_urlCache[url] {
            NSLog("\(url) bookmarked count incremented (total now \(counts.bookmarked + counts.wrapped + 1))")
            if counts.bookmarked > 0 {
                counts.bookmarked += 1
            } else {
                counts.wrapped += 1
            }
            _unsafe_urlCache[url] = counts
        } else if url.startAccessingSecurityScopedResource() {
            NSLog("Started access to \(url)")
            _unsafe_urlCache[url] = (bookmarked: 1, wrapped: 0)
        } else if failureBehavior == .inheritExistingScope {
            NSLog("Inheriting existing scope of \(url) after startAccessingSecurityScopedResource() failed")
            _unsafe_urlCache[url] = (bookmarked: 0, wrapped: 1)
        } else {
            NSLog("Failed to grant access to \(url)")
            return false
        }

        return true
    }

    private static func noteAccessingAlreadyScopedURL(_ url: URL) {
        os_unfair_lock_lock(urlCacheLock)
        defer { os_unfair_lock_unlock(urlCacheLock) }

        if var counts = _unsafe_urlCache[url] {
            NSLog("\(url) wrapped count incremented (total now \(counts.bookmarked + counts.wrapped + 1))")
            counts.wrapped += 1
            _unsafe_urlCache[url] = counts
        } else {
            NSLog("Started access to \(url)")
            _unsafe_urlCache[url] = (bookmarked: 0, wrapped: 1)
        }
    }

    private static func noteNoLongerAccessing(_ scopedUrl: SecurityScopedURL) {
        os_unfair_lock_lock(urlCacheLock)
        defer { os_unfair_lock_unlock(urlCacheLock) }

        // If we're tracking a URL, we decrement its count until we hit zero, then stop accessing the resource.
        guard var counts = _unsafe_urlCache[scopedUrl.url] else { return }
        // We should decrement our wrapped count first.
        if counts.wrapped > 0 {
            counts.wrapped -= 1
        } else if counts.bookmarked > 0 {
            counts.bookmarked -= 1
        }

        NSLog("\(scopedUrl.url) count decremented (total now \(counts.wrapped + counts.bookmarked))")
        if counts.wrapped == 0 && counts.bookmarked == 0 {
            NSLog("\(scopedUrl.url) no longer needed - removing access")
            scopedUrl.url.stopAccessingSecurityScopedResource()
            _unsafe_urlCache.removeValue(forKey: scopedUrl.url)
        } else {
            _unsafe_urlCache[scopedUrl.url] = counts
        }
    }
}
