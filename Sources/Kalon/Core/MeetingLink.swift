import Foundation

/// The link to join a call, found in an invitation. Its text comes from strangers, so only https addresses of a few
/// known services are ever opened, and only their meeting pages.
struct MeetingLink: Equatable {
    let url: URL, service: String

    static func find(url: String, place: String, notes: String) -> MeetingLink? {
        for text in [url, place, String(notes.prefix(40_000))] {
            for address in addresses(in: text) {
                if let link = MeetingLink(address) { return link }
            }
        }
        return nil
    }
    private static let pattern = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9+.-])https://[^\s<>"']+"#)
    private static func addresses(in text: String) -> [String] {
        guard text.contains("https://") else { return [] }
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).prefix(50).compactMap {
            Range($0.range, in: text).map { String(text[$0]).replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}>")) }
        }
    }

    init?(_ address: String) { self.init(address, unwrap: true) }
    private init?(_ address: String, unwrap: Bool) {
        guard !address.contains("\\"), let parts = URLComponents(string: address), parts.scheme == "https", parts.user == nil, parts.password == nil,
            parts.port == nil || parts.port == 443, let host = parts.encodedHost?.lowercased(),
            // Letters that only look like others would name another machine.
            !host.isEmpty, host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }), !host.contains("xn--")
        else { return nil }
        let path = parts.path
        guard !path.contains("..") else { return nil }
        // Outlook and Google put links into addresses of their own. What is inside is held to the same list.
        let wrapped = host.hasSuffix(".safelinks.protection.outlook.com") ? "url" : host == "www.google.com" && path == "/url" ? "q" : nil
        if unwrap, let wrapped {
            guard let inner = parts.queryItems?.first(where: { $0.name == wrapped })?.value, let found = MeetingLink(inner, unwrap: false) else { return nil }
            self = found
            return
        }
        func under(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        func starts(_ ways: [String]) -> Bool { ways.contains { path.hasPrefix($0) && path.count > $0.count } }
        if host == "meet.google.com", path.range(of: #"^/([a-z]{3}-[a-z]{4}-[a-z]{3}|lookup/[A-Za-z0-9_-]+)/?$"#, options: .regularExpression) != nil {
            service = "Google Meet"
        } else if under("zoom.us") || under("zoomgov.com"), starts(["/j/", "/my/", "/w/", "/s/", "/wc/"]) {
            service = "Zoom"
        } else if ["teams.microsoft.com", "teams.live.com"].contains(host), starts(["/l/meetup-join/", "/meet/"]) {
            service = "Teams"
        } else if under("webex.com"), starts(["/meet/", "/join/"]) || path.hasSuffix("/j.php") {
            service = "Webex"
        } else {
            return nil
        }
        guard let url = parts.url, url.scheme == "https", url.host()?.lowercased() == host else { return nil }
        self.url = url
    }
}
