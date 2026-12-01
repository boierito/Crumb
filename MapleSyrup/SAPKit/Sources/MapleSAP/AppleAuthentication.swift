import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AuthenticationError: Error, LocalizedError, Equatable {
    case invalidCode, invalidCredentials, verificationRejected, accountDisabled, deviceVerificationFailed
    case apple(failure: String, message: String)
    case invalidResponse(Int), http(Int), rateLimited, network(Int)
    case invalidRedirect, redirectUnavailable(Int), tooManyRedirects, invalidSession

    public var errorDescription: String? {
        switch self {
        case .invalidCode: return "The verification code must contain exactly six digits."
        case .invalidCredentials: return "Apple rejected the Apple ID or password."
        case .verificationRejected: return "Apple did not complete verification. Enter a fresh 2FA code."
        case .accountDisabled: return "Apple reports that this account is disabled or locked."
        case .apple(let failure, let message): return message.isEmpty ? "Apple rejected sign-in (code \(failure))." : message
        case .invalidResponse(let status): return "Apple returned no usable login response (HTTP \(status)). Try again later or from another network."
        case .http(let status): return "Apple did not return a usable sign-in response (HTTP \(status)). Check your network and try again later."
        case .rateLimited: return "Apple rate limited sign-in. Wait before trying again."
        case .network(let code): return "Authentication network request failed (code \(code)). Check your connection."
        case .redirectUnavailable(let status): return "Apple returned an incomplete sign-in redirect (HTTP \(status)). Sign-in was not confirmed. Try again with the same verification code if it is still valid."
        case .invalidRedirect: return "Apple authentication endpoint or redirect was rejected. No credentials were forwarded."
        case .tooManyRedirects: return "Apple returned too many authentication redirects."
        case .deviceVerificationFailed: return "Apple device verification could not be completed. Try signing in again."
        case .invalidSession: return "The saved Store session is invalid. Sign in again."
        }
    }
}

public enum AuthenticationOutcome { case authenticated(StoreAccount), twoFactorRequired }
public enum AuthenticationStage: String, Sendable {
    case bag = "Resolving Store Bag", signing = "Signing authentication request"
    case deviceProof = "Verifying this device"
    case authenticating = "Contacting Apple", redirect = "Following Store pod", retrying = "Waiting to retry"
    case twoFactor = "Enter the code from your trusted device", saving = "Saving session in Keychain"
}

public protocol ActionSigning {
    func actionSignature(body: Data) async throws -> String
}
extension SAPSession: ActionSigning {}

public protocol StoreProofProvider {
    func currentHeaders(guid: String) async throws -> [String: String]?
    func provision(challenge: String, guid: String) async throws -> [String: String]
    func reset(guid: String) async
}

public enum TwoFactorAuthentication {
    public static func normalize(_ input: String) throws -> String {
        if input.isEmpty { return "" }
        let code = input.filter { !$0.isWhitespace }
        guard code.utf8.count == 6, code.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw AuthenticationError.invalidCode
        }
        return code
    }
}

@MainActor
public struct AppleAuthentication {
    private static let userAgent = "Configurator/2.21 (Macintosh; OS X 15.2; 24C5089c) AppleWebKit/0620.1.16.11.6"
    private let transport: AuthenticationTransport
    private let signer: ActionSigning
    private let proof: StoreProofProvider
    private let pause: (TimeInterval) async throws -> Void

    public init(transport: AuthenticationTransport, signer: ActionSigning, proof: StoreProofProvider,
                pause: @escaping (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.transport = transport
        self.signer = signer
        self.proof = proof
        self.pause = pause
    }

    public func login(email: String, password: String, code: String, identity: MachineIdentity,
                      previousAccount: StoreAccount? = nil, progress: (AuthenticationStage) -> Void = { _ in },
                      diagnostic: (String) -> Void = { _ in }) async throws -> AuthenticationOutcome {
        let code = try TwoFactorAuthentication.normalize(code)
        try Task.checkCancellation()
        progress(.bag)
        let endpoint = try await resolveEndpoint(guid: identity.guid)
        let submission = try LoginPayload(email: email, password: password, code: code, guid: identity.guid)
        progress(.signing)
        let signature = try await signer.actionSignature(body: submission.body)
        guard !signature.isEmpty else { throw SAPError.emptySignature }

        var device = DeviceProof(provider: proof, guid: identity.guid)
        if AuthenticationEndpoint.usesDeviceProof(endpoint) {
            progress(.deviceProof)
            try await device.prepare()
        }

        for _ in 0..<3 {
            let reply = try await authenticate(endpoint: endpoint, submission: submission, signature: signature,
                                               device: &device, progress: progress, diagnostic: diagnostic)
            if AuthenticationEndpoint.usesDeviceProof(reply.endpoint), let action = reply.deviceAction {
                progress(.deviceProof)
                try await device.respond(to: action)
                continue
            }
            try Task.checkCancellation()
            return try reply.outcome(for: submission, identity: identity, previousAccount: previousAccount)
        }
        throw AuthenticationError.deviceVerificationFailed
    }

    private func resolveEndpoint(guid: String) async throws -> URL {
        var url = URLComponents(string: "https://init.itunes.apple.com/bag.xml")!
        url.queryItems = [URLQueryItem(name: "guid", value: guid)]
        var request = URLRequest(url: url.url!)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/xml", forHTTPHeaderField: "Accept")
        for attempt in 0..<3 {
            let reply: WireResponse
            do {
                reply = try await send(request)
            } catch let error as AuthenticationError {
                guard attempt < 2, case .network(let code) = error, Self.isTransientNetwork(code) else { throw error }
                try await pause(Double(attempt + 1) * 0.7)
                continue
            }
            if reply.status == 200 { return try AuthenticationEndpoint.fromBag(reply.body) }
            guard attempt < 2, [408, 429, 500, 502, 503, 504].contains(reply.status) else {
                throw reply.statusError
            }
            try await pause(Double(attempt + 1) * 0.7)
        }
        throw SAPError.invalidBag
    }

    private func authenticate(endpoint: URL, submission: LoginPayload, signature: String, device: inout DeviceProof,
                              progress: (AuthenticationStage) -> Void, diagnostic: (String) -> Void) async throws -> LoginReply {
        for attempt in 1...2 {
            do {
                let reply = try await followStoreRoute(from: endpoint, submission: submission, signature: signature,
                                                       device: &device, progress: progress)
                diagnostic(ResponseDiagnostic.response(reply.body, status: reply.status, scope: "authentication",
                                                        attempt: attempt, secrets: submission.secrets))
                if reply.status == 200 {
                    let result = LoginReply(reply)
                    if result.hasPlist || (AuthenticationEndpoint.usesDeviceProof(result.endpoint) && result.deviceAction != nil) {
                        return result
                    }
                }
                guard [200, 204].contains(reply.status) else { throw reply.statusError }
                throw AuthenticationError.invalidResponse(reply.status)
            } catch let error as AuthenticationError {
                guard attempt == 1, Self.canRetry(error) else { throw error }
                progress(.retrying)
                try await pause(1)
            }
        }
        throw AuthenticationError.invalidResponse(0)
    }

    private func followStoreRoute(from initial: URL, submission: LoginPayload, signature: String,
                                  device: inout DeviceProof, progress: (AuthenticationStage) -> Void) async throws -> WireResponse {
        var endpoint = initial
        for hop in 0...4 {
            try Task.checkCancellation()
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.httpBody = submission.body
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
            request.setValue(signature, forHTTPHeaderField: "X-Apple-ActionSignature")
            request.setValue(submission.storefront, forHTTPHeaderField: "X-Apple-Store-Front")
            if AuthenticationEndpoint.usesDeviceProof(endpoint) {
                for (name, value) in try await device.headers() {
                    request.setValue(value, forHTTPHeaderField: name)
                }
            }
            progress(.authenticating)
            let reply = try await send(request)
            guard (300..<400).contains(reply.status) else { return reply }
            guard [301, 302, 307, 308].contains(reply.status) else { throw AuthenticationError.invalidRedirect }
            let location = reply.header("Location")
            guard !location.isEmpty else { throw AuthenticationError.redirectUnavailable(reply.status) }
            guard hop < 4 else { throw AuthenticationError.tooManyRedirects }
            endpoint = try AuthenticationEndpoint.redirect(from: endpoint, location: location)
            progress(.redirect)
        }
        throw AuthenticationError.tooManyRedirects
    }

    private func send(_ request: URLRequest) async throws -> WireResponse {
        try Task.checkCancellation()
        do {
            let (data, response) = try await transport.send(request)
            guard data.count <= SAPProtocol.maximumBodySize else { throw SAPError.oversizedResponse }
            guard let endpoint = request.url else { throw AuthenticationError.invalidResponse(response.statusCode) }
            return WireResponse(body: data, response: response, endpoint: endpoint)
        } catch let error as URLError {
            if error.code == .cancelled || Task.isCancelled { throw CancellationError() }
            throw AuthenticationError.network(error.code.rawValue)
        }
    }

    private static func canRetry(_ error: AuthenticationError) -> Bool {
        switch error {
        case .invalidResponse(200), .invalidResponse(204), .redirectUnavailable:
            return true
        case .http(let status):
            return status == 403 || status == 404 || (500...599).contains(status)
        default:
            return false
        }
    }

    private static func isTransientNetwork(_ code: Int) -> Bool {
        [NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut, NSURLErrorCannotConnectToHost,
         NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed, NSURLErrorSecureConnectionFailed].contains(code)
    }
}

private struct LoginPayload {
    let email: String
    let code: String
    let body: Data
    let storefront: String?
    let secrets: [String]

    init(email: String, password: String, code: String, guid: String) throws {
        self.email = email
        self.code = code
        storefront = Self.phoneNumberStorefront(email)
        secrets = [password, code, email, guid]
        body = try PropertyListSerialization.data(fromPropertyList: [
            "appleId": email, "attempt": code.isEmpty ? "1" : "2", "guid": guid,
            "password": password + code, "rmp": "0", "why": "signIn"
        ], format: .xml, options: 0)
    }

    static func phoneNumberStorefront(_ appleID: String) -> String? {
        var number = appleID.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "")
        var international = false
        if number.hasPrefix("+") { international = true; number.removeFirst() }
        else if number.hasPrefix("00") { international = true; number.removeFirst(2) }
        guard !number.isEmpty, number.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        if number.count == 13 && number.hasPrefix("861") { return "143465" }
        if number.count == 12 && number.hasPrefix("91") { number.removeFirst(2) }
        else if international { return nil }
        if number.count == 11 && number.hasPrefix("1") { return "143465" }
        if !international && number.count == 11 && number.hasPrefix("0") { number.removeFirst() }
        if number.count == 10, let first = number.first, ("6"..."9").contains(first) { return "143467" }
        return nil
    }

}

private struct WireResponse {
    let body: Data
    let response: HTTPURLResponse
    let endpoint: URL

    var status: Int { response.statusCode }
    var statusError: AuthenticationError { status == 429 ? .rateLimited : .http(status) }

    func header(_ name: String) -> String {
        response.value(forHTTPHeaderField: name)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var cookies: [StoreCookie] {
        let fields = response.allHeaderFields.reduce(into: [String: String]()) {
            $0[String(describing: $1.key)] = String(describing: $1.value)
        }
        return HTTPCookie.cookies(withResponseHeaderFields: fields, for: endpoint)
            .map(StoreCookie.init).filter { $0.cookie() != nil }
    }
}

private struct LoginReply {
    private let wire: WireResponse
    private let plist: [String: Any]?
    var endpoint: URL { wire.endpoint }
    var hasPlist: Bool { plist != nil }

    init(_ wire: WireResponse) {
        self.wire = wire
        plist = try? ApplePlist.dictionary(wire.body)
    }

    var deviceAction: DeviceProof.Action? {
        let header = wire.header("X-Apple-AMD-Action")
        let message = field("customerMessage").trimmingCharacters(in: .whitespacesAndNewlines)
        let action = header.isEmpty && message.hasPrefix("AMD-Action:")
            ? String(message.split(separator: ":").last ?? "") : header
        switch action.uppercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "RP": return .reset
        case "SP":
            let challenge = wire.header("X-Apple-AMD-Data")
            guard !challenge.isEmpty, challenge.utf8.count <= 16_384,
                  let decoded = Data(base64Encoded: challenge), !decoded.isEmpty,
                  decoded.base64EncodedString() == challenge else { return .invalidChallenge }
            return .provision(challenge)
        default: return nil
        }
    }

    func outcome(for submission: LoginPayload, identity: MachineIdentity, previousAccount: StoreAccount?) throws -> AuthenticationOutcome {
        let failure = field("failureType")
        let message = field("customerMessage").trimmingCharacters(in: .whitespacesAndNewlines)
        if message == "Your account is disabled." { throw AuthenticationError.accountDisabled }
        if failure == "-5000" || message == "Your password has changed." { throw AuthenticationError.invalidCredentials }
        if failure == "5020" {
            throw AuthenticationError.apple(failure: failure, message: "Apple rejected the account, password, or verification code. If they are correct, check your account in the system App Store and try again.")
        }
        if !failure.isEmpty {
            let safeCode = failure.utf8.count <= 12 && failure.utf8.allSatisfy { $0 == 45 || (48...57).contains($0) }
            throw AuthenticationError.apple(failure: safeCode && !submission.secrets.contains(failure) ? failure : "",
                                            message: "Apple rejected sign-in. Check your account and try again.")
        }
        if message == "MZFinance.BadLogin.Configurator_message" {
            guard submission.code.isEmpty else { throw AuthenticationError.verificationRejected }
            return .twoFactorRequired
        }
        if message.hasPrefix("AMD-Action") { throw AuthenticationError.deviceVerificationFailed }

        let cookies = wire.cookies
        let dsid = accountID(cookies: cookies)
        let token = field("passwordToken")
        guard !dsid.isEmpty, !token.isEmpty else { throw AuthenticationError.invalidResponse(wire.status) }
        let info = plist?["accountInfo"] as? [String: Any] ?? [:]
        let email = Self.text(info["appleId"])
        let address = info["address"] as? [String: Any] ?? [:]
        let name = [Self.text(address["firstName"]), Self.text(address["lastName"])]
            .filter { !$0.isEmpty }.joined(separator: " ")
        let storefront = [wire.header("X-Set-Apple-Store-Front"),
                          previousAccount?.dsid == dsid ? previousAccount?.storefront ?? "" : "",
                          wire.header("X-Apple-Request-Store-Front")].first { !$0.isEmpty } ?? ""
        let podHeader = wire.header("pod")
        let account = StoreAccount(email: email.isEmpty ? submission.email : email, name: name, dsid: dsid,
                                   passwordToken: token, storefront: storefront,
                                   pod: Self.isNumeric(podHeader) ? podHeader : AuthenticationEndpoint.pod(in: endpoint),
                                   guid: identity.guid, authenticationURL: endpoint, cookies: cookies)
        try account.validate(identity: identity)
        return .authenticated(account)
    }

    private func accountID(cookies: [StoreCookie]) -> String {
        for id in [field("dsPersonId"), wire.header("X-Dsid")] where Self.isNumeric(id) { return id }
        for cookie in cookies {
            for prefix in ["mz_at0-", "mz_at_ssl-"] where cookie.name.hasPrefix(prefix) {
                let id = String(cookie.name.dropFirst(prefix.count))
                if Self.isNumeric(id) { return id }
            }
        }
        return ""
    }

    private func field(_ key: String) -> String { Self.text(plist?[key]) }

    private static func text(_ value: Any?) -> String {
        (value as? String) ?? (value as? NSNumber)?.stringValue ?? ""
    }

    private static func isNumeric(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { (48...57).contains($0) }
    }
}

private struct DeviceProof {
    enum Action {
        case reset, provision(String), invalidChallenge
    }

    let provider: StoreProofProvider
    let guid: String
    private var pending: [String: String]?
    private var isProvisioned = false
    private var didReset = false
    private var didProvision = false

    init(provider: StoreProofProvider, guid: String) {
        self.provider = provider
        self.guid = guid
    }

    mutating func prepare() async throws {
        do {
            pending = try await provider.currentHeaders(guid: guid)
            isProvisioned = pending != nil
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            await provider.reset(guid: guid)
        }
    }

    mutating func headers() async throws -> [String: String] {
        guard isProvisioned else { return [:] }
        let proof: [String: String]?
        if let pending {
            proof = pending
            self.pending = nil
        } else {
            proof = try await provider.currentHeaders(guid: guid)
        }
        guard let otp = proof?["X-Apple-AMD"], !otp.isEmpty,
              let machine = proof?["X-Apple-AMD-M"], !machine.isEmpty else {
            isProvisioned = false
            return [:]
        }
        return ["X-Apple-AMD": otp, "X-Apple-AMD-M": machine]
    }

    mutating func respond(to action: Action) async throws {
        try Task.checkCancellation()
        switch action {
        case .reset:
            guard isProvisioned, !didReset else { throw AuthenticationError.deviceVerificationFailed }
            didReset = true
            await provider.reset(guid: guid)
            pending = nil
            isProvisioned = false
        case .provision(let challenge):
            guard !didProvision else { throw AuthenticationError.deviceVerificationFailed }
            didProvision = true
            pending = try await provider.provision(challenge: challenge, guid: guid)
            isProvisioned = true
        case .invalidChallenge:
            throw AuthenticationError.deviceVerificationFailed
        }
    }
}
