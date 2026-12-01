import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Intentionally excludes the password, 2FA code and SAP setup buffers.
public struct StoreAccount: Codable, Equatable {
    public let email: String
    public let name: String
    public let dsid: String
    public let passwordToken: String
    public let storefront: String
    public let pod: String?
    public let guid: String
    public let authenticationURL: URL
    public let cookies: [StoreCookie]

    public init(email: String, name: String, dsid: String, passwordToken: String,
                storefront: String, pod: String?, guid: String, authenticationURL: URL,
                cookies: [StoreCookie] = []) {
        self.email = email; self.name = name; self.dsid = dsid
        self.passwordToken = passwordToken; self.storefront = storefront
        self.pod = pod; self.guid = guid; self.authenticationURL = authenticationURL
        self.cookies = cookies
    }

    public func replacingStorefront(_ corrected: String) -> StoreAccount {
        StoreAccount(email: email, name: name, dsid: dsid, passwordToken: passwordToken,
                     storefront: corrected, pod: pod, guid: guid,
                     authenticationURL: authenticationURL, cookies: cookies)
    }

    public func validate(identity: MachineIdentity) throws {
        guard guid == identity.guid, !dsid.isEmpty, dsid.allSatisfy({ $0.isASCII && $0.isNumber }),
              !passwordToken.isEmpty else { throw AuthenticationError.invalidSession }
        _ = try AuthenticationEndpoint.validate(authenticationURL)
        if let pod = pod, !pod.isEmpty, !pod.allSatisfy({ $0.isASCII && $0.isNumber }) {
            throw AuthenticationError.invalidSession
        }
    }
}

public struct StoreCookie: Codable, Equatable {
    public let name: String
    public let value: String
    public let domain: String
    public let path: String
    public let expires: Date?
    public let secure: Bool
    public let httpOnly: Bool

    public init(_ cookie: HTTPCookie) {
        name = cookie.name; value = cookie.value; domain = cookie.domain; path = cookie.path
        expires = cookie.expiresDate; secure = cookie.isSecure; httpOnly = cookie.isHTTPOnly
    }

    public func cookie(now: Date = Date()) -> HTTPCookie? {
        let host = domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        guard (host == "apple.com" || host == "itunes.apple.com" || host.hasSuffix(".itunes.apple.com")),
              expires == nil || expires! > now else { return nil }
        var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: value, .domain: domain, .path: path]
        if secure { properties[.secure] = "TRUE" }
        if httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if let expires = expires { properties[.expires] = expires }
        return HTTPCookie(properties: properties)
    }
}

public protocol StoreAccountPersistence {
    func load() throws -> StoreAccount?
    func save(_ account: StoreAccount) throws
    func clear() throws
}

public enum AuthenticationEndpoint {
    private static let financePath = "/WebObjects/MZFinance.woa/wa/authenticate"
    private static let nativeHost = "auth.itunes.apple.com"
    private static let buyHost = "buy.itunes.apple.com"
    private static let nativePaths: Set<String> = ["/auth/v1/native", "/auth/v1/native/", "/auth/v1/native/fast", "/auth/v1/native/fast/"]

    public static func validate(_ url: URL) throws -> URL {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              components.scheme?.lowercased() == "https", let host = components.host?.lowercased(),
              components.user == nil, components.password == nil, components.fragment == nil,
              components.port == nil || components.port == 443 else { throw AuthenticationError.invalidRedirect }

        let path = components.percentEncodedPath
        if host == nativeHost, nativePaths.contains(path) { return url }
        if host == buyHost || pod(in: url) != nil, path == financePath || path == financePath + "/" { return url }
        throw AuthenticationError.invalidRedirect
    }

    static func usesDeviceProof(_ url: URL) -> Bool {
        url.host?.lowercased() == nativeHost && (try? validate(url)) != nil
    }

    static func pod(in url: URL) -> String? {
        guard let host = url.host?.lowercased(), host.hasPrefix("p"), host.hasSuffix("-" + buyHost) else { return nil }
        let value = host.dropFirst().dropLast(buyHost.count + 1)
        guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return String(value)
    }

    static func fromBag(_ data: Data) throws -> URL {
        guard let root = try? ApplePlist.dictionary(data) else { throw SAPError.invalidBag }
        let entries = root["urlBag"] as? [String: Any] ?? root
        guard let address = entries["authenticateAccount"] as? String, let url = URL(string: address) else {
            throw SAPError.invalidBag
        }
        return try initial(url)
    }

    public static func initial(_ url: URL) throws -> URL {
        let validated = try validate(url)
        if validated.host?.lowercased() == nativeHost { return validated }
        guard var components = URLComponents(url: validated, resolvingAgainstBaseURL: true) else {
            throw AuthenticationError.invalidRedirect
        }
        components.percentEncodedPath = financePath + "/"
        guard let normalized = components.url else { throw AuthenticationError.invalidRedirect }
        return normalized
    }

    public static func redirect(from base: URL, location: String) throws -> URL {
        let text = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let url = URL(string: text, relativeTo: base)?.absoluteURL else {
            throw AuthenticationError.invalidRedirect
        }
        return try initial(url)
    }
}
