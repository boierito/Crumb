import XCTest
import Foundation
@testable import MapleSAP

final class AuthenticationFixtureTests: XCTestCase {
    private final class Transport: AuthenticationTransport {
        let status: Int
        let body: Data
        let headers: [String: String]
        var requests: [URLRequest] = []
        init(_ status: Int, body: Data = Data(), headers: [String: String] = [:]) {
            self.status = status; self.body = body; self.headers = headers
        }
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            requests.append(request)
            return (body, HTTPURLResponse(url: request.url!, statusCode: status,
                httpVersion: "HTTP/1.1", headerFields: headers)!)
        }
        func cookies() async -> [StoreCookie] { [] }
    }
    private struct Signer: ActionSigning {
        func actionSignature(body: Data) async throws -> String { "synthetic-fixture" }
    }
    private final class Persistence: StoreAccountPersistence {
        var saved: StoreAccount?
        func load() throws -> StoreAccount? { saved }
        func save(_ account: StoreAccount) throws { saved = account }
        func clear() throws { saved = nil }
    }

    private func check(_ transport: Transport, expected: AuthenticationError,
                       count: Int, file: StaticString = #filePath, line: UInt = #line) async throws {
        let store = Persistence()
        let auth = AppleAuthentication(transport: transport, signer: Signer(), persistence: store, sleep: { _ in })
        let identity = try MachineIdentity(hardwareID: Data([0, 1, 2, 3, 4, 5]))
        let endpoint = URL(string: "https://buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/authenticate/")!
        do {
            _ = try await auth.login(email: "fixture@example.invalid", password: "synthetic", identity: identity, endpoint: endpoint)
            XCTFail("Unexpected session", file: file, line: line)
        } catch let error as AuthenticationError {
            XCTAssertEqual(error, expected, file: file, line: line)
        }
        XCTAssertNil(store.saved, file: file, line: line)
        XCTAssertEqual(transport.requests.count, count, file: file, line: line)
        XCTAssertTrue(transport.requests.allSatisfy { $0.url == endpoint }, file: file, line: line)
    }

    func testExplicitDenialStops() async throws {
        try await check(Transport(403), expected: .http(403), count: 1)
    }
    func testEmptyResponseDoesNotCreateSession() async throws {
        try await check(Transport(204), expected: .http(204), count: 3)
    }
    func testMissingRedirectDoesNotInventDestination() async throws {
        try await check(Transport(301), expected: .redirectUnavailable(301), count: 3)
    }
    func testRejectUntrustedRedirect() async throws {
        try await check(Transport(302, headers: ["Location": "https://example.invalid/auth"]),
            expected: .invalidRedirect, count: 1)
    }
    func testRejectNonNumericPod() throws {
        let url = URL(string: "https://invalid-buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/authenticate/")!
        XCTAssertThrowsError(try AuthenticationEndpoint.validate(url))
    }
}
