import Foundation

/// Requests to other computers. They say only "dbar": nothing about the person or the Mac.
enum Net {
    static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 15)
        request.setValue("dbar", forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        return request
    }
}
