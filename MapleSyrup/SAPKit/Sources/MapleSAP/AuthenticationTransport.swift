import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol AuthenticationTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
    func cookies() async -> [StoreCookie]
    func cookieDiagnostic(for url: URL) async -> String
}

public extension AuthenticationTransport {
    func cookieDiagnostic(for url: URL) async -> String { "cookie-transport=fixture-or-unspecified" }
}

public final class AppleAuthenticationTransport: AuthenticationTransport {
    private final class RedirectDelegate: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private let session: URLSession
    private let cookieStorage: HTTPCookieStorage?

    public convenience init(cookies: [StoreCookie] = []) {
        self.init(cookies: cookies, isLogin: false)
    }

    public static func forLogin() -> AppleAuthenticationTransport {
        AppleAuthenticationTransport(cookies: [], isLogin: true)
    }

    private init(cookies: [StoreCookie], isLogin: Bool) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = isLogin ? 45 : 30
        configuration.timeoutIntervalForResource = isLogin ? 90 : 30
        configuration.urlCache = nil
        configuration.httpCookieAcceptPolicy = isLogin ? .never : .always
        configuration.httpShouldSetCookies = !isLogin
        if isLogin { configuration.httpCookieStorage = nil }
        let storage = configuration.httpCookieStorage
        for cookie in cookies.compactMap({ $0.cookie() }) {
            storage?.setCookie(cookie)
        }
        cookieStorage = storage
        session = URLSession(configuration: configuration, delegate: RedirectDelegate(), delegateQueue: nil)
    }

    deinit { close() }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        if let url = request.url, let cookies = cookieStorage?.cookies(for: url),
           let header = HTTPCookie.requestHeaderFields(with: cookies)["Cookie"], !header.isEmpty {
            request.setValue(header, forHTTPHeaderField: "Cookie")
        }
        #if canImport(FoundationNetworking)
        let (data, response) = try await session.data(for: request)
        guard data.count <= SAPProtocol.maximumBodySize else { throw SAPError.oversizedResponse }
        #else
        let (bytes, response) = try await session.bytes(for: request)
        var data = Data()
        for try await byte in bytes {
            guard data.count < SAPProtocol.maximumBodySize else { throw SAPError.oversizedResponse }
            data.append(byte)
        }
        #endif
        guard let response = response as? HTTPURLResponse else { throw AuthenticationError.invalidResponse(0) }
        if let cookieStorage, let url = response.url {
            let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, entry in
                if let name = entry.key as? String, let value = entry.value as? String { result[name] = value }
            }
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
                .filter { StoreCookie($0).cookie() != nil }
            cookieStorage.setCookies(cookies, for: url, mainDocumentURL: nil)
        }
        return (data, response)
    }

    public func cookies() async -> [StoreCookie] {
        (cookieStorage?.cookies ?? []).map(StoreCookie.init).filter { $0.cookie() != nil }
    }

    public func cookieDiagnostic(for url: URL) async -> String {
        let all = cookieStorage?.cookies?.count ?? 0
        let matched = cookieStorage?.cookies(for: url)?.count ?? 0
        return "cookie-jar-count=\(all); request-cookie-count=\(matched)"
    }

    public func close() { session.invalidateAndCancel() }
}
