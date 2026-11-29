import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Fixed fields only. Never retain body text, URLs, arbitrary headers or messages.
public enum ResponseDiagnostic {
    public static func response(_ data: Data, status: Int, scope: String, attempt: Int, secrets: [String] = []) -> String {
        let root = try? ApplePlist.dictionary(data)
        let format: String
        if data.isEmpty { format = "empty" }
        else if root != nil { format = "plist" }
        else if String(decoding: data.prefix(128), as: UTF8.self).lowercased().contains("<html") { format = "html" }
        else { format = "other" }
        let raw = (root?["failureType"] as? String) ?? (root?["failureType"] as? NSNumber)?.stringValue ?? ""
        let number = raw.hasPrefix("-") ? String(raw.dropFirst()) : raw
        let failure: String
        if raw.isEmpty { failure = "absent" }
        else if !number.isEmpty, number.count <= 8, number.allSatisfy({ $0.isASCII && $0.isNumber }), !secrets.contains(raw) { failure = raw }
        else { failure = "present-withheld" }
        // scope comes from an internal switch, not a URL or Apple string.
        return "scope=\(scope); attempt=\(attempt); HTTP=\(status); body=\(format); apple-failure=\(failure)"
    }
    public static func category(_ error: Error) -> String {
        if let error = error as? AuthenticationError {
            switch error {
            case .http(let status): return "authentication-http-\(status)"
            case .invalidResponse(let status): return "authentication-invalid-response-\(status)"
            case .network(let code): return "authentication-network-\(code)"
            case .redirectUnavailable(let status): return "authentication-missing-redirect-\(status)"
            case .invalidRedirect: return "authentication-unsafe-redirect"
            case .tooManyRedirects: return "authentication-redirect-limit"
            case .invalidCode: return "authentication-invalid-code"
            case .invalidCredentials: return "authentication-credentials-rejected"
            case .twoFactorRequired: return "authentication-2fa-required"
            case .verificationRejected: return "authentication-2fa-rejected"
            case .accountDisabled: return "authentication-account-disabled"
            case .apple: return "authentication-apple-account-action-or-error"
            case .rateLimited: return "authentication-rate-limited"
            case .retryLater: return "authentication-retry-budget-exceeded"
            case .invalidSession: return "authentication-invalid-session"
            }
        }
        if let error = error as? SAPError {
            switch error {
            case .http(let status): return "sap-http-\(status)"
            case .nativeRuntime(let stage): return "SAP-native-stage-\(stage)"
            case .invalidBag: return "sap-invalid-bag"
            case .invalidEndpoint: return "sap-invalid-endpoint"
            case .emptySignature: return "sap-empty-signature"
            case .invalidCertificate: return "sap-invalid-certificate"
            case .invalidExchange: return "sap-invalid-exchange"
            case .runtimeUnavailable: return "sap-runtime-unavailable"
            default: return "sap-error-\((error as NSError).code)"
            }
        }
        if let error = error as? StoreError {
            switch error {
            case .sessionExpired: return "Apple-sign-in-required"
            case .http(let status): return "HTTP-\(status)"
            case .native(let stage): return "native-stage-\(stage)"
            case .licenseRequired: return "license-required"
            case .paidPurchase: return "automatic-purchase-refused"
            case .unavailable: return "app-version-unavailable"
            case .versionMismatch: return "app-version-mismatch"
            case .apple: return "Apple-Store-response"
            case .retryLater: return "retry-after-over-budget"
            default: return "Store-protocol"
            }
        }
        if error is CancellationError { return "cancelled" }
        return "operation-\((error as NSError).code)"
    }
}
