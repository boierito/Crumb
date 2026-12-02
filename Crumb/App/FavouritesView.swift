import SwiftUI
import PartyUI

struct FavouritesView: View {
    var embedded = false
    @EnvironmentObject var appData: AppData
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    var body: some View {
        NavigationStack {
            List {
                Section {
                    if appData.favourites.isEmpty {
                        CrumbIdentityRow(title: "No Favourites Yet".localized, detail: "No Favourites Description".localized, symbol: "star")
                        if embedded {
                            Button { appData.selectedTab = .search } label: {
                                Label("Go to search".localized, systemImage: "magnifyingglass")
                            }
                        }
                    } else {
                        ForEach(appData.favourites) { favourite in
                            Button {
                                Haptic.shared.play(.soft)
                                if embedded { appData.openAppSelection(favourite.appLink, country: favourite.catalogCountry ?? appData.accountCountry) }
                                else { appData.appLink = favourite.appLink; dismiss() }
                            } label: { FavouriteAppCell(favourite: favourite) }
                            .buttonStyle(CrumbRowPressStyle())
                        }
                        .onDelete { indexSet in
                            let snapshot = appData.favourites
                            let selected = indexSet.compactMap { index in
                                snapshot.indices.contains(index) ? snapshot[index] : nil
                            }
                            withAnimation(CrumbMotion.listChange(reduceMotion: reduceMotion)) {
                                for favourite in selected {
                                    appData.favourites = FavouritesStore.remove(favourite)
                                }
                            }
                        }
                    }
                }
            }
            .crumbScreen("Favourites".localized, largeTitle: embedded)
            .toolbar {
                if !embedded {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close".localized) { dismiss() }
                    }
                }
                if !appData.favourites.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) { EditButton() }
                }
            }
        }
    }
}

struct FavouriteAppCell: View {
    let favourite: FavouriteApp
    
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                CrumbGlyph(symbol: "star.fill")
                VStack(alignment: .leading, spacing: 4) {
                    Text(favourite.appName)
                        .font(.headline)
                    Text(favourite.bundleId)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text(Self.dateFormatter.string(from: favourite.dateAdded))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    FavouritesView()
        .environmentObject(AppData.shared)
}
