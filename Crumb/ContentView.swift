import SwiftUI
import PartyUI
import MapleSAP

struct ContentView: View {
    @EnvironmentObject var appData: AppData
    @StateObject private var device = DeviceWorkflow.shared
    @State private var confirmLogout = false

    var body: some View {
        TabView(selection: $appData.selectedTab) {
            AppSearchView(embedded: true)
                .tabItem { Label("Search".localized, systemImage: "magnifyingglass") }.tag(AppTab.search)
            DownloadedAppsView(embedded: true)
                .tabItem { Label("Downloads".localized, systemImage: "square.and.arrow.down") }.tag(AppTab.downloads)
            FavouritesView(embedded: true)
                .tabItem { Label("Favourites".localized, systemImage: "star") }.tag(AppTab.favourites)
            account
                .tabItem { Label("Account".localized, systemImage: "person.crop.circle") }.tag(AppTab.account)
            SettingsView(embedded: true)
                .tabItem { Label("Settings".localized, systemImage: "gearshape") }.tag(AppTab.settings)
        }
        .alert("Could not finish", isPresented:Binding(get:{ !device.setupVisible && !device.installationSetupNeeded && device.signingReview == nil && !device.errorMessage.isEmpty },set:{ if !$0 { device.errorMessage = "" } })) {
            Button("OK") { device.errorMessage = "" }
        } message: { Text(device.errorMessage) }
        .sheet(isPresented:$device.installationSetupNeeded,onDismiss:{ device.installationSetupDismissed() }) {
            NavigationStack { SigningSettingsView().toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { device.installationSetupNeeded = false } } } }
        }
        .sheet(item:$device.signingReview,onDismiss:{ device.signingReviewDismissed() }) { SigningReviewView(review:$0) }
        .sheet(item:$device.signedInstallation) { artifact in
            OTAInstallationView(record:artifact.record,startImmediately:true,source:artifact.source,cleanup:artifact.workspace)
        }
        .sheet(isPresented: $appData.showStoreVersions) { StoreVersionsView() }
        .sheet(item: $appData.downloadReady) { DownloadReadyView(record: $0) }
        .sheet(item: $appData.installationRequest) { OTAInstallationView(record: $0, startImmediately: true) }
        .onAppear { appData.restoreStoreAccount(); appData.restoreDownloadedIPA() }
        .onChange(of: appData.isAuthenticated) { authenticated in
            if authenticated, appData.openVersionsAfterLogin {
                appData.openVersionsAfterLogin = false
                appData.openAppSelection(appData.appLink, country: appData.selectedCatalogCountry)
            }
        }
    }

    private var account: some View {
        NavigationStack {
            List {
                if appData.isAuthenticated {
                    Section {
                        CrumbIdentityRow(title: "Signed in".localized, detail: appData.appleId, symbol: "person.crop.circle.fill")
                        LabeledContent {
                            Text(appData.accountCountry.uppercased()).monospaced()
                        } label: {
                            Label("Account region".localized, systemImage: "globe")
                        }
                    }
                    Section {
                        Button("Sign out", role: .destructive) { confirmLogout = true }
                            .disabled(appData.isAuthenticating || appData.isDowngrading || appData.storeRequestCount > 0 || appData.showStoreVersions)
                    } footer: {
                        Text("Signing out keeps your favourites and downloaded IPAs.")
                    }
                } else {
                    LoginSection
                    Section { NavigationButtons() }
                }
            }
            .crumbScreen("Account".localized, largeTitle: true)
            .alert("Sign out of Apple account?", isPresented: $confirmLogout) {
                Button("Sign out", role: .destructive) {
                    appData.openVersionsAfterLogin = false
                    appData.logoutStoreAccount()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your favourites and downloaded IPAs will stay on this device.")
            }
        }
    }

    private var LoginSection: some View {
        Group {
            Section {
                CrumbIdentityRow(title: "Apple account".localized, detail: "Sign in to your account".localized, symbol: "person.crop.circle")
                VStack {
                    TextField("Apple ID".localized, text: $appData.appleId)
                        .modifier(TextFieldBackground())
                        .disabled(appData.hasSent2FACode || appData.isAuthenticating)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .textContentType(.username)
                    
                    HStack {
                        if appData.showPassword {
                            TextField("Password".localized, text: $appData.password)
                                .textContentType(.password)
                                .modifier(TextFieldBackground())
                                .disabled(appData.hasSent2FACode || appData.isAuthenticating)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        } else {
                            SecureField("Password".localized, text: $appData.password)
                                .textContentType(.password)
                                .modifier(TextFieldBackground())
                                .disabled(appData.hasSent2FACode || appData.isAuthenticating)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                        
                        Button(action: {
                            appData.showPassword.toggle()
                        }) {
                            Image(systemName: appData.showPassword ? "eye" : "eye.slash")
                                .frame(width: 22, height: 22, alignment: .center)
                        }
                        .buttonStyle(TranslucentButtonStyle(useFullWidth: false))
                    }
                }
                if appData.isAuthenticating {
                    HStack(spacing: 12) {
                        ProgressView()
                        VStack(alignment: .leading, spacing: 4) {
                            Text(appData.applicationStatus).font(.subheadline)
                        }
                        Spacer(minLength: 0)
                        Button("Cancel") { appData.cancelAppleLogin() }
                            .buttonStyle(.borderless)
                    }
                    .accessibilityElement(children: .contain)
                }
                if !appData.authenticationError.isEmpty {
                    Text(appData.authenticationError).font(.subheadline).foregroundStyle(.red).textSelection(.enabled)
                }
            } footer: {
                Text("Sign in to choose and download App Store versions.")
            }
            if appData.hasSent2FACode {
                Section {
                    TextField("2FA Code".localized, text: $appData.code)
                        .modifier(TextFieldBackground())
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .disabled(appData.isAuthenticating)
                    VStack(spacing: 10) {
                        Button { appData.requestNewVerificationCode() } label: {
                            Label(appData.isCodeResendCoolingDown ? "Wait before requesting another code" : "Request new code", systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity, minHeight: 28)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(appData.isAuthenticating || appData.isCodeResendCoolingDown || !appData.signInForm.canRequestNewCode)
                        Button { appData.changeAppleAccount() } label: {
                            Label("Change Apple ID", systemImage: "person.crop.circle")
                                .frame(maxWidth: .infinity, minHeight: 28)
                        }
                        .buttonStyle(.bordered)
                        .disabled(appData.isAuthenticating)
                    }
                } header: {
                    HeaderLabel(text: "Verification Code".localized, icon: "key.viewfinder")
                } footer: {
                    Text("Apple decides when to send a code. You can also obtain one in your trusted device’s Apple account settings.")
                }
            }
        }
    }
    
}

extension View {
    func crumbScreen(_ title: String, largeTitle: Bool = false) -> some View {
        listStyle(.insetGrouped)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(largeTitle ? .large : .inline)
    }
}

struct CrumbGlyph: View {
    let symbol: String
    var size: CGFloat = 42

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.43, weight: .medium))
            .foregroundStyle(Color.accentColor)
            .frame(width: size, height: size)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.26))
            .accessibilityHidden(true)
    }
}

struct CrumbIdentityRow: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CrumbGlyph(symbol: symbol, size: 46)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}


enum CrumbMotion {
    static func listChange(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.18)
    }
}

struct CrumbRowPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

#Preview {
    ContentView()
        .environmentObject(AppData.shared)
}
