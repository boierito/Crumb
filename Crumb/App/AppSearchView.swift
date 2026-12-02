import SwiftUI
import UIKit
import PartyUI
import MapleSAP

struct ITunesSearchResponse: Codable {
    let resultCount: Int
    let results: [ITunesApp]
}
struct ITunesApp: Codable, Identifiable {
    var id: Int { trackId }
    let trackId: Int
    let trackName: String
    let trackViewUrl: String
    let artworkUrl100: String
    let artistName: String
    let primaryGenreName: String?
}

struct AppSearchView: View {
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject var appData: AppData
    @State private var query = ""
    @State private var results: [ITunesApp] = []
    @State private var isSearching = false
    @State private var searchError = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var showRegion = false

    private var directInput: Bool {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return !extractAppId(from: value).isEmpty ||
            (value.contains(".") && !value.contains(" ") && !value.contains(":") && value.split(separator: ".").count >= 3)
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                        TextField("App name, link, ID or bundle ID".localized, text: $query)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                            .submitLabel(directInput ? .go : .search)
                            .onSubmit { if directInput { choose(query) } }
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless).accessibilityLabel("Clear search".localized)
                        }
                    }
                    .padding(.leading, 15)
                    .padding(.trailing, query.isEmpty ? 15 : 3)
                    .frame(minHeight: 48)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                    .overlay { Capsule().strokeBorder(Color(uiColor: .separator).opacity(0.4)) }
                    .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                    Button { showRegion = true } label: {
                        HStack(spacing: 5) {
                            Label(regionName(appData.catalogCountry), systemImage: "globe")
                            Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String.localizedStringWithFormat("Catalog region: %@".localized, regionName(appData.catalogCountry)))
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    if directInput {
                        Button { choose(query) } label: { Label("Choose version", systemImage: "arrow.down.app") }
                            .disabled(appData.isDowngrading || appData.storeRequestCount > 0)
                    }
                } footer: {
                    if appData.catalogCountry != appData.accountCountry {
                        Text("Browsing \(regionName(appData.catalogCountry)). Apple decides download access for your account (\(appData.accountCountry.uppercased())).")
                    }
                }
                if isSearching {
                    HStack(spacing: 12) { ProgressView(); Text("Searching App Store…").foregroundStyle(.secondary) }
                } else if !searchError.isEmpty {
                    Section {
                        Text(searchError).foregroundStyle(.secondary)
                        Button("Try again") { triggerSearch() }
                    }
                } else if results.isEmpty && !directInput {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(query.isEmpty ? "Search App Store" : "No apps found", systemImage: "magnifyingglass")
                            .font(.headline)
                        Text(query.isEmpty ? "Find an app, then choose the version to download or install." : "Try another name or region.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 8)
                }
                if !results.isEmpty {
                    Section("Search results".localized) {
                        ForEach(results) { app in
                            Button { choose(app.trackViewUrl) } label: {
                                HStack(spacing: 12) {
                                    AsyncImage(url: URL(string: app.artworkUrl100)) { image in
                                        image.resizable().aspectRatio(contentMode: .fit)
                                    } placeholder: { Image(systemName: "app").foregroundStyle(.secondary) }
                                    .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12))
                                    .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(app.trackName).font(.headline).foregroundStyle(.primary)
                                        Text(app.artistName).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 8)
                                    if dynamicTypeSize.isAccessibilitySize {
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                            .accessibilityHidden(true)
                                    } else {
                                        Text("Versions".localized)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                                            .accessibilityHidden(true)
                                    }
                                }
                                .padding(.vertical, 8)
                                .padding(.horizontal, 16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CrumbRowPressStyle())
                            .accessibilityHint("Choose version".localized)
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .disabled(appData.isDowngrading || appData.storeRequestCount > 0)
                        }
                    }
                    .transition(.opacity)
                }
                if appData.isDowngrading {
                    Section {
                        Button { appData.selectedTab = .downloads } label: {
                            Label("View download progress", systemImage: "square.and.arrow.down")
                        }
                    }
                }
            }
            .crumbScreen("Search".localized, largeTitle: embedded)
            .toolbar {
                if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            }
            .sheet(isPresented: $showRegion) { CatalogRegionView() }
            .onChange(of: query) { _ in triggerSearch() }
            .onChange(of: appData.catalogCountry) { _ in triggerSearch() }
            .onAppear { if results.isEmpty { triggerSearch() } }
            .onDisappear { searchTask?.cancel(); isSearching = false }
        }
    }
    private func choose(_ input: String) {
        Haptic.shared.play(.light)
        if embedded { appData.openAppSelection(input.trimmingCharacters(in: .whitespacesAndNewlines)) }
        else { appData.appLink = input; dismiss() }
    }
    private func triggerSearch() {
        searchTask?.cancel()
        results = []; searchError = ""; isSearching = false
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, !directInput else { return }
        let country = appData.catalogCountry
        isSearching = true
        searchTask = Task {
            do {
                try await Task.sleep(nanoseconds: 300_000_000)
                var components = URLComponents(string: "https://itunes.apple.com/search")!
                components.queryItems = [URLQueryItem(name: "term", value: term), URLQueryItem(name: "entity", value: "software"), URLQueryItem(name: "limit", value: "25"), URLQueryItem(name: "country", value: country)]
                guard let url = components.url else { throw URLError(.badURL) }
                let (data, response) = try await URLSession.shared.data(from: url)
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }
                let fetchedResults = try JSONDecoder().decode(ITunesSearchResponse.self, from: data).results
                withAnimation(CrumbMotion.listChange(reduceMotion: reduceMotion)) {
                    results = fetchedResults
                    isSearching = false
                }
            } catch {
                guard !Task.isCancelled, (error as? URLError)?.code != .cancelled else { return }
                searchError = "Could not search App Store. Check your connection and try again."
                isSearching = false
            }
        }
    }
}

private func regionName(_ code: String) -> String {
    Locale.current.localizedString(forRegionCode: code.uppercased()) ?? code.uppercased()
}

private struct CatalogRegionView: View {
    @EnvironmentObject var appData: AppData
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    private var countries: [String] {
        Storefront.catalogCountries.sorted { regionName($0).localizedStandardCompare(regionName($1)) == .orderedAscending }
            .filter { query.isEmpty || regionName($0).localizedCaseInsensitiveContains(query) || $0.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    row("", name: "Use account region (\(appData.accountCountry.uppercased()))")
                } footer: {
                    Text("Search and resolve versions in this catalog. You can try downloading with your current account; Apple decides license availability. This does not change your Apple account region.")
                }
                Section("Catalogs") {
                    ForEach(countries, id: \.self) { country in row(country, name: regionName(country)) }
                }
            }
            .searchable(text: $query, prompt: "Country or region")
            .crumbScreen("Catalog region".localized)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
    private func row(_ code: String, name: String) -> some View {
        Button {
            appData.catalogRegion = code
            dismiss()
        } label: {
            HStack {
                Text(name).foregroundStyle(.primary)
                Spacer()
                if code == appData.catalogRegion { Image(systemName: "checkmark") }
            }
        }
    }
}
