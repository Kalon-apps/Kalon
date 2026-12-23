import Foundation

/// Requests to other computers. They say only "Kalon": nothing about the person or the Mac.
enum Net {
    static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 15)
        request.setValue("Kalon", forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        return request
    }
    /// An error page is an answer too, but not the one that was asked for.
    static func check(_ response: URLResponse) throws {
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 { throw URLError(.badServerResponse) }
    }
}
