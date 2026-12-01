import Foundation
import Security
import SwiftUI
import PartyUI
import MapleSAP

extension AppData {
    func startAppleLogin(_ action: AppleSignInAction = .submit) {
        guard !isAuthenticating else { return }
        let input: AppleSignInSubmission
        do {
            input = try signInForm.begin(action)
        } catch {
            signInForm.failed(error)
            authenticationError = authenticationMessage(error)
            return
        }

        isAuthenticating = true
        authenticationError = ""
        authenticationTask = Task {
            defer {
                isAuthenticating = false
                authenticationTask = nil
            }
            do {
                let outcome = try await CrumbSAPSigner.$userInitiated.withValue(true) {
                    try await authenticateAppleAccount(input)
                }
                try Task.checkCancellation()
                switch outcome {
                case .twoFactorRequired:
                    signInForm.requireVerification(for: input)
                    setAuthenticationStage(.twoFactor)
                case .authenticated(let account):
                    setAuthenticationStage(.saving)
                    try KeychainStoreAccount().save(account)
                    applyStoreAccount(account, restored: false)
                }
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                signInForm.failed(error)
                authenticationError = authenticationMessage(error)
                applicationStatus = "Sign-in failed."
                #if DEBUG
                recordDebugEvent("Sign-in failed; error-code=\((error as NSError).code)")
                #endif
            }
        }
    }

    private func authenticateAppleAccount(_ input: AppleSignInSubmission) async throws -> AuthenticationOutcome {
        try Task.checkCancellation()
        let identity = try KeychainMachineIdentity.loadOrCreate()
        let previousAccount = try KeychainStoreAccount().load()
        let transport = AppleAuthenticationTransport.forLogin()
        let authentication = AppleAuthentication(transport: transport, signer: CrumbSAPActionSigner(guid: identity.guid),
                                                 proof: CrumbSAPStoreProof())
        return try await authentication.login(email: input.email, password: input.password, code: input.code,
                                              identity: identity, previousAccount: previousAccount,
                                              progress: setAuthenticationStage, diagnostic: { event in
            #if DEBUG
            recordDebugEvent(event)
            #endif
        })
    }

    func requestNewVerificationCode() {
        guard signInForm.canRequestNewCode, !isAuthenticating, !isCodeResendCoolingDown else { return }
        startAppleLogin(.requestNewCode)
        guard isAuthenticating else { return }
        isCodeResendCoolingDown = true
        codeResendCooldownTask?.cancel()
        codeResendCooldownTask = Task {
            do { try await Task.sleep(nanoseconds: 30_000_000_000) }
            catch { return }
            isCodeResendCoolingDown = false
            codeResendCooldownTask = nil
        }
    }

    func changeAppleAccount() {
        guard !isAuthenticating else { return }
        cancelAppleLogin()
        appleId = ""
    }

    private func clearCodeResendCooldown() {
        codeResendCooldownTask?.cancel()
        codeResendCooldownTask = nil
        isCodeResendCoolingDown = false
    }

    func cancelAppleLogin() {
        authenticationTask?.cancel()
        clearCodeResendCooldown()
        signInForm.cancel()
        authenticationError = ""
        applicationStatus = "Not logged in!".localized
    }

    func restoreStoreAccount() {
        guard !didRestoreStoreAccount else { return }
        didRestoreStoreAccount = true
        do {
            try LegacyCredentials.remove()
            guard let account = try KeychainStoreAccount().load() else { return }
            try account.validate(identity: KeychainMachineIdentity.loadOrCreate())
            applyStoreAccount(account, restored: true)
        } catch {
            authenticationError = "Saved session could not be restored (code \((error as NSError).code)). Sign in again."
        }
    }

    func logoutStoreAccount() {
        guard !isAuthenticating, storeTask == nil, !showStoreVersions else { return }
        do {
            clearCodeResendCooldown()
            try KeychainKBSync().clear()
            try KeychainStoreAccount().clear()
            try LegacyCredentials.remove()
            ipaTool?.close()
            ipaTool = nil
            isAuthenticated = false
            signInForm.cancel(clearEmail: true)
            authenticationError = ""
            hasAppBeenServed = false
            applicationStatus = "Not logged in!".localized
            applicationIcon = "xmark.circle.fill"
        } catch {
            authenticationError = "Could not remove the saved session (code \((error as NSError).code))."
            Alertinator.shared.alert(title: "Log Out".localized, body: authenticationError)
        }
    }

    private func setAuthenticationStage(_ stage: AuthenticationStage) {
        switch stage {
        case .bag, .signing, .deviceProof: applicationStatus = "Preparing sign-in…"
        case .authenticating, .redirect: applicationStatus = "Connecting to Apple…"
        case .retrying: applicationStatus = "Apple is taking longer. Retrying…"
        case .saving: applicationStatus = "Completing sign-in…"
        case .twoFactor: applicationStatus = "Enter your verification code."
        }
        #if DEBUG
        recordDebugEvent("Authentication stage: \(stage.rawValue)")
        #endif
    }
    private func applyStoreAccount(_ account: StoreAccount, restored: Bool) {
        clearCodeResendCooldown()
        signInForm.authenticated(email: account.email)
        ipaTool = IPATool(account: account)
        isAuthenticated = true
        applicationStatus = "Signed in. Choose an app to get started."
        applicationIcon = "checkmark.circle.fill"
        applicationIconColor = .primary
        #if DEBUG
        recordDebugEvent(restored ? "Saved session loaded" : "Sign-in completed")
        #endif
    }

    private func authenticationMessage(_ error: Error) -> String {
        if let error = error as? AuthenticationError { return error.localizedDescription }
        if let error = error as? SignInInputError { return error.localizedDescription }
        if let error = error as? SAPError { return error.localizedDescription }
        return "Sign-in failed (code \((error as NSError).code))."
    }
}

private enum LegacyCredentials {
    static func remove() throws {
        let fm = FileManager.default
        let documents = try fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        let library = try fm.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        for file in [documents.appendingPathComponent("authinfo"), library.appendingPathComponent(".authkey")] {
            if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
        }
        let status = SecItemDelete([kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: "com.certlium.crumb.key"] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SAPError.keychain(status) }
    }
}
