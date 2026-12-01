import XCTest
@testable import MapleSAP
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor
final class AppleAuthenticationTests: XCTestCase {
    private let native = "https://auth.itunes.apple.com/auth/v1/native/fast?pod=7"
    private let finance = "https://p25-buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/authenticate"
    private let email = "sample@example.com"

    func testEachTwoFactorSubmissionResolvesBagAndSignsOnce() async throws {
        let transport = Fixture([
            bag(native),
            Reply(plist: ["customerMessage": "MZFinance.BadLogin.Configurator_message"]),
            bag(finance),
            Reply(200, headers: ["X-Apple-Request-Store-Front": "143441-1,29"], plist: credentials)
        ])
        let signer = Signer()
        let login = makeLogin(transport, signer: signer)
        let identity = try identity()

        guard case .twoFactorRequired = try await login.login(email: email, password: "sample-password", code: "", identity: identity) else {
            return XCTFail("Expected a two-factor challenge")
        }
        guard case .authenticated(let account) = try await login.login(email: email, password: "sample-password", code: "123456", identity: identity) else {
            return XCTFail("Expected a Store account")
        }

        XCTAssertEqual(transport.requests.map { $0.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.percentEncodedPath } }, ["/bag.xml", "/auth/v1/native/fast", "/bag.xml",
                                                                  "/WebObjects/MZFinance.woa/wa/authenticate/"])
        XCTAssertEqual(transport.requests.first?.url?.query, "guid=010203040506")
        XCTAssertEqual(transport.requests.first?.value(forHTTPHeaderField: "Accept"), "application/xml")
        XCTAssertEqual(signer.bodies.count, 2)
        let password = try XCTUnwrap(ApplePlist.dictionary(signer.bodies[0]))
        let code = try XCTUnwrap(ApplePlist.dictionary(signer.bodies[1]))
        XCTAssertEqual(password["attempt"] as? String, "1")
        XCTAssertEqual(password["password"] as? String, "sample-password")
        XCTAssertEqual(code["attempt"] as? String, "2")
        XCTAssertEqual(code["password"] as? String, "sample-password123456")
        XCTAssertEqual(account.storefront, "143441-1,29")
        XCTAssertEqual(account.pod, "25")
    }

    func testRedirectsAndTransientRetryReuseSignatureAndRefreshNativeProof() async throws {
        let proof = Proof()
        proof.current = ["first", "second"]
        let transport = Fixture([
            bag(native),
            Reply(302, headers: ["Location": finance + "?Pod=25"]),
            Reply(204),
            Reply(302, headers: ["Location": finance + "?Pod=25"]),
            Reply(plist: credentials)
        ])
        let signer = Signer()
        var pauses: [TimeInterval] = []
        let login = makeLogin(transport, signer: signer, proof: proof, pause: { pauses.append($0) })

        guard case .authenticated(let account) = try await login.login(email: email, password: "sample-password", code: "", identity: identity()) else {
            return XCTFail("Expected a Store account")
        }
        let requests = Array(transport.requests.dropFirst())
        XCTAssertEqual(requests.count, 4)
        XCTAssertEqual(signer.bodies.count, 1)
        XCTAssertTrue(requests.allSatisfy { $0.httpMethod == "POST" && $0.httpBody == signer.bodies.first })
        XCTAssertTrue(requests.allSatisfy { $0.value(forHTTPHeaderField: "X-Apple-ActionSignature") == "fixture-signature" })
        XCTAssertEqual(requests.map { $0.value(forHTTPHeaderField: "X-Apple-AMD") }, ["first", nil, "second", nil])
        XCTAssertEqual(account.authenticationURL.absoluteString, finance + "/?Pod=25")
        XCTAssertEqual(account.storefront, "")
        XCTAssertEqual(pauses, [1])
    }

    func testResetAndHeaderOnlyProvisioningHaveIndependentRecovery() async throws {
        let proof = Proof()
        proof.current = ["stale"]
        let challenge = Data("challenge".utf8).base64EncodedString()
        let transport = Fixture([
            bag(native),
            Reply(plist: ["customerMessage": "AMD-Action::RP"]),
            Reply(200, headers: ["X-Apple-AMD-Action": "SP", "X-Apple-AMD-Data": challenge]),
            Reply(200, headers: ["X-Dsid": "123456", "Set-Cookie": "mz_at0-123456=value; Path=/; Secure"],
                  plist: ["passwordToken": "fixture-token"])
        ])
        let signer = Signer()

        guard case .authenticated(let account) = try await makeLogin(transport, signer: signer, proof: proof)
            .login(email: email, password: "sample-password", code: "", identity: identity()) else {
            return XCTFail("Expected a Store account")
        }
        XCTAssertEqual(proof.resetCount, 1)
        XCTAssertEqual(proof.challenges, [challenge])
        XCTAssertEqual(signer.bodies.count, 1)
        XCTAssertEqual(transport.requests.dropFirst().map { $0.value(forHTTPHeaderField: "X-Apple-AMD") },
                       ["stale", nil, "provisioned"])
        XCTAssertEqual(account.dsid, "123456")
        XCTAssertEqual(account.cookies.map(\.name), ["mz_at0-123456"])
    }

    func testUnreadableProofIsResetAndLoginContinues() async throws {
        let proof = Proof()
        proof.failRead = true
        let transport = Fixture([bag(native), Reply(plist: credentials)])

        _ = try await makeLogin(transport, proof: proof).login(email: email, password: "sample-password", code: "", identity: identity())

        XCTAssertEqual(proof.resetCount, 1)
        XCTAssertNil(transport.requests.last?.value(forHTTPHeaderField: "X-Apple-AMD"))
    }

    func testCredentialAndRateLimitResponsesAreNotRetried() async throws {
        for (reply, expected) in [(Reply(plist: ["failureType": "-5000"]), AuthenticationError.invalidCredentials),
                                  (Reply(429), .rateLimited),
                                  (Reply(plist: ["customerMessage": "MZFinance.BadLogin.Configurator_message"]), .verificationRejected)] {
            let transport = Fixture([bag(native), reply])
            do {
                _ = try await makeLogin(transport).login(email: email, password: "sample-password", code: "123456", identity: identity())
                XCTFail("Expected Apple to reject the request")
            } catch let error as AuthenticationError {
                XCTAssertEqual(error, expected)
            }
            XCTAssertEqual(transport.requests.count, 2)
        }
    }

    func testUntrustedRedirectIsRejectedBeforeForwardingCredentials() async throws {
        let transport = Fixture([bag(native), Reply(302, headers: ["Location": finance.replacingOccurrences(of: "p25-", with: "foreign-")])])
        do {
            _ = try await makeLogin(transport).login(email: email, password: "sample-password", code: "", identity: identity())
            XCTFail("Expected the route to be rejected")
        } catch let error as AuthenticationError {
            XCTAssertEqual(error, .invalidRedirect)
        }
        XCTAssertEqual(transport.requests.count, 2)
    }

    func testCancellationDuringRetryStopsTheSubmission() async throws {
        let transport = Fixture([bag(native), Reply(204)])
        do {
            let login = makeLogin(transport, pause: { _ in throw CancellationError() })
            _ = try await login.login(email: email, password: "sample-password", code: "", identity: identity())
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(transport.requests.count, 2)
    }

    private var credentials: [String: Any] { ["dsPersonId": "123456", "passwordToken": "fixture-token"] }

    private func identity() throws -> MachineIdentity {
        try MachineIdentity(hardwareID: Data([1, 2, 3, 4, 5, 6]))
    }

    private func bag(_ url: String) -> Reply {
        Reply(plist: ["authenticateAccount": url])
    }

    private func makeLogin(_ transport: Fixture, signer: Signer? = nil, proof: Proof? = nil,
                           pause: @escaping (TimeInterval) async throws -> Void = { _ in XCTFail("Unexpected retry") }) -> AppleAuthentication {
        AppleAuthentication(transport: transport, signer: signer ?? Signer(), proof: proof ?? Proof(), pause: pause)
    }

    private struct Reply {
        let status: Int
        let headers: [String: String]
        let plist: [String: Any]?
        init(_ status: Int = 200, headers: [String: String] = [:], plist: [String: Any]? = nil) {
            self.status = status
            self.headers = headers
            self.plist = plist
        }
    }

    private final class Fixture: AuthenticationTransport {
        var requests: [URLRequest] = []
        var replies: [Reply]

        init(_ replies: [Reply]) { self.replies = replies }

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            requests.append(request)
            guard !replies.isEmpty else {
                XCTFail("Unexpected request")
                throw URLError(.badServerResponse)
            }
            let reply = replies.removeFirst()
            let response = try XCTUnwrap(HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: reply.status,
                                                        httpVersion: nil, headerFields: reply.headers))
            guard let plist = reply.plist else { return (Data(), response) }
            let body = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            return (body, response)
        }

        func cookies() async -> [StoreCookie] { [] }
    }

    private final class Signer: ActionSigning {
        var bodies: [Data] = []

        func actionSignature(body: Data) async throws -> String {
            bodies.append(body)
            return "fixture-signature"
        }
    }

    private final class Proof: StoreProofProvider {
        var current: [String] = []
        var failRead = false
        var resetCount = 0
        var challenges: [String] = []

        func currentHeaders(guid: String) async throws -> [String: String]? {
            if failRead { throw SAPError.invalidState }
            guard !current.isEmpty else { return nil }
            return ["X-Apple-AMD": current.removeFirst(), "X-Apple-AMD-M": "machine"]
        }

        func provision(challenge: String, guid: String) async throws -> [String: String] {
            challenges.append(challenge)
            return ["X-Apple-AMD": "provisioned", "X-Apple-AMD-M": "machine"]
        }

        func reset(guid: String) async { resetCount += 1 }
    }
}
