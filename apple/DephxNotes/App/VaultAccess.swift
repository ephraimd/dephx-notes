import Foundation

/// Remembers which folder holds the notes, across launches, without any special entitlement:
/// a folder picked in the Files app is kept as a bookmark; "On This iPad" is the app's Documents folder.
enum VaultAccess {
    private static let bookmarkKey = "vault.bookmark"
    private static let localKey = "vault.local"

    enum Restored {
        case none
        case ready(URL)
        /// The folder was chosen before but can no longer be opened (moved, deleted, permission gone).
        case needsReconnect
    }

    static var localVaultURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static func restore() -> Restored {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: localKey) { return .ready(localVaultURL) }
        guard let data = defaults.data(forKey: bookmarkKey) else { return .none }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else {
            return .needsReconnect
        }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(fresh, forKey: bookmarkKey)
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return .needsReconnect }
        return .ready(url)
    }

    /// Keeps a folder chosen in the Files picker. Access stays open for the life of the app.
    static func remember(pickedFolder url: URL) throws -> URL {
        guard url.startAccessingSecurityScopedResource() else {
            throw CocoaError(.fileReadNoPermission)
        }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: bookmarkKey)
        UserDefaults.standard.set(false, forKey: localKey)
        return url
    }

    static func useLocalFolder() -> URL {
        UserDefaults.standard.set(true, forKey: localKey)
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        return localVaultURL
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: localKey)
    }
}
