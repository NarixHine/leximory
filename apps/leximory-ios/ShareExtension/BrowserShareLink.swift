import Foundation

/// Hands a web page from the share sheet to the app's browser as `leximory://browse?url=…`.
enum BrowserShareLink {
    static func url(opening page: URL) -> URL? {
        guard isWeb(page) else { return nil }
        // `&`, `=`, `+` and `#` stay encoded so the page's own query survives intact.
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#?/")
        guard let encoded = page.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        var components = URLComponents()
        components.scheme = "leximory"
        components.host = "browse"
        components.percentEncodedQuery = "url=\(encoded)"
        return components.url
    }

    static func page(from url: URL) -> URL? {
        guard url.scheme == "leximory", url.host == "browse",
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
              let page = URL(string: value), isWeb(page) else { return nil }
        return page
    }

    static func isWeb(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else { return false }
        return scheme == "http" || scheme == "https"
    }
}

/// Holds a shared page when the extension cannot bring the app forward itself;
/// the app opens it the next time it becomes active.
enum BrowserShareInbox {
    private static let appGroup = "group.com.leximory.reader"
    private static let key = "browser-share-inbox.v1"
    private static let lifetime: TimeInterval = 24 * 60 * 60

    static func store(_ page: URL, now: Date = .now) {
        UserDefaults(suiteName: appGroup)?.set(["url": page.absoluteString, "date": now.timeIntervalSince1970], forKey: key)
    }

    static func take(now: Date = .now) -> URL? {
        guard let defaults = UserDefaults(suiteName: appGroup), let entry = defaults.dictionary(forKey: key) else { return nil }
        defaults.removeObject(forKey: key)
        guard let value = entry["url"] as? String, let date = entry["date"] as? TimeInterval,
              now.timeIntervalSince1970 - date < lifetime,
              let page = URL(string: value), BrowserShareLink.isWeb(page) else { return nil }
        return page
    }
}
