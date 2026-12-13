import Foundation

extension URL {

    /// Runs `body` with access to the file this URL points to.
    ///
    /// Files opened from other apps (e.g. the Files app, or another app's share sheet) arrive as security-scoped
    /// URLs, and the sandbox denies access to them until `startAccessingSecurityScopedResource()` is called.
    /// This is required because the app declares `LSSupportsOpeningDocumentsInPlace`, which means the system hands
    /// over the _original_ document rather than a copy in our Inbox.
    ///
    /// URLs that aren't security-scoped (for example, copies in our own Inbox directory) simply won't need to start
    /// access, and `startAccessingSecurityScopedResource()` returns `false` for them. That's not an error.
    func withSecurityScopedAccess<T>(_ body: (URL) throws -> T) rethrows -> T {
        let didStartAccessing = startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing { stopAccessingSecurityScopedResource() }
        }
        return try body(self)
    }

    var isInAppInbox: Bool {
        do {
            var inboxUrl = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            inboxUrl.appendPathComponent("Inbox", isDirectory: true)
            let inboxPath = inboxUrl.standardized.resolvingSymlinksInPath().path.appending("/")
            let thisPath = standardized.resolvingSymlinksInPath().path
            return thisPath.hasPrefix(inboxPath)
        } catch _ {
            return false
        }
    }
}
