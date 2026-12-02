import SwiftUI
import PartyUI

/// Store-style detail page for a search result: artwork, rating, screenshots,
/// description, release notes and the metadata Apple publishes through the
/// public lookup/search JSON.
struct AppDetailView: View {
    let app: ITunesApp
    var onChooseVersion: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var appData: AppData
    @State private var expandedDescription = false
    @State private var lightbox: ScreenshotLightbox?
    @State private var showNotes = false

    private var screenshots: [String] {
        let phone = app.screenshotUrls ?? []
        if !phone.isEmpty { return phone }
        return app.ipadScreenshotUrls ?? []
    }
    private var priceText: String {
        guard let price = app.formattedPrice, !price.isEmpty else { return "Free" }
        return price
    }
    /// Localized names for the ISO 639-1 language codes the app declares
    /// support for; duplicates (e.g. "ZH" listed twice) are removed.
    private var languageNames: [String] {
        guard let codes = app.languageCodesISO2A else { return [] }
        var seen = Set<String>()
        return codes.compactMap { code in
            let key = code.uppercased()
            guard !seen.contains(key) else { return nil }
            seen.insert(key)
            return Locale.current.localizedString(forLanguageCode: code.lowercased()) ?? code
        }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    Divider().padding(.horizontal, 20)
                    ratingAndInfo
                    if !screenshots.isEmpty { screenshotStrip }
                    descriptionSection
                    let notes = ITunesApp.plainText(app.releaseNotes)
                    if !notes.isEmpty { releaseNotesSection(notes) }
                    detailsSection
                    Color.clear.frame(height: 24)
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Link(destination: URL(string: app.trackViewUrl) ?? URL(string: "https://apps.apple.com")!) {
                        Image(systemName: "arrow.up.right.square")
                    }
                    .accessibilityLabel("Open in App Store")
                }
            }
            .fullScreenCover(item: $lightbox) { item in
                ScreenshotLightboxView(urls: screenshots, index: item.index)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            AsyncImage(url: URL(string: app.artworkUrl512 ?? app.artworkUrl100)) { image in
                image.resizable().aspectRatio(contentMode: .fit)
            } placeholder: {
                RoundedRectangle(cornerRadius: 18).fill(Color.secondary.opacity(0.15))
                    .overlay(Image(systemName: "app").foregroundStyle(.secondary))
            }
            .frame(width: 100, height: 100)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.quaternary, lineWidth: 0.5))

            VStack(alignment: .leading, spacing: 5) {
                Text(app.trackName).font(.title3.weight(.semibold)).lineLimit(3)
                Text(app.sellerName ?? app.artistName).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text(priceText).font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                    if let genre = app.primaryGenreName {
                        Text(genre).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private var ratingAndInfo: some View {
        HStack(spacing: 0) {
            if let rating = app.averageUserRating, rating > 0 {
                metric(title: String(format: "%.1f", rating).uppercased(), subtitle: "out of 5")
                divider
                metric(title: compactCount(app.userRatingCount), subtitle: "ratings")
            } else {
                metric(title: "—", subtitle: "no ratings")
                divider
                metric(title: app.contentAdvisoryRating ?? "—", subtitle: "age")
            }
            divider
            metric(title: app.formattedPrice ?? "—", subtitle: "price")
        }
        .padding(.vertical, 14)
    }

    private var divider: some View {
        Rectangle().fill(.quaternary).frame(width: 1, height: 34)
    }

    private func metric(title: String, subtitle: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(subtitle).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var screenshotStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Screenshots").font(.headline).padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(screenshots.prefix(12).enumerated()), id: \.offset) { index, url in
                        Button { lightbox = ScreenshotLightbox(index: index) } label: {
                            AsyncImage(url: URL(string: url)) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(0.12))
                            }
                            .frame(width: 190, height: 412)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.quaternary, lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .padding(.vertical, 16)
    }

    private var descriptionSection: some View {
        let full = app.plainDescription
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Description").font(.headline)
                Spacer()
                if let version = app.version {
                    Text("v\(version)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(full)
                .font(.subheadline)
                .lineLimit(expandedDescription ? nil : 8)
                .fixedSize(horizontal: false, vertical: true)
            if AppDetailView.shouldCollapse(full, lineLimit: 8, charLimit: 700) {
                Button(expandedDescription ? "Show less" : "Show more") {
                    withAnimation(.easeInOut(duration: 0.2)) { expandedDescription.toggle() }
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 18)
    }

    private func releaseNotesSection(_ notes: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What's New").font(.headline)
            Text(notes)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(showNotes ? nil : 5)
                .fixedSize(horizontal: false, vertical: true)
            if AppDetailView.shouldCollapse(notes, lineLimit: 5, charLimit: 300) {
                Button(showNotes ? "Show less" : "Show more") {
                    withAnimation(.easeInOut(duration: 0.2)) { showNotes.toggle() }
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
    }

    /// Only offer an expand toggle when the text really overflows the collapsed
    /// limit; short notes render in full without a second "Show more" button.
    private static func shouldCollapse(_ text: String, lineLimit: Int, charLimit: Int) -> Bool {
        let lines = text.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return lines.count > lineLimit || text.count > charLimit
    }

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Information").font(.headline).padding(.bottom, 8)
            infoRow("Developer", app.sellerName ?? app.artistName)
            if let bundle = app.bundleId { infoRow("Bundle ID", bundle) }
            if let size = app.fileSizeBytes, let bytes = Double(size) {
                infoRow("Size", ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
            }
            if let genre = app.primaryGenreName { infoRow("Category", genre) }
            if let age = app.contentAdvisoryRating { infoRow("Age Rating", age) }
            if let os = app.minimumOsVersion { infoRow("Requires", "iOS \(os) or later") }
            if !languageNames.isEmpty { languageRow(languageNames) }
            if let updated = formattedDate(app.currentVersionReleaseDate) { infoRow("Updated", updated) }
            if let released = formattedDate(app.releaseDate) { infoRow("Released", released) }
            infoRow("App Store ID", "\(app.trackId)")
        }
        .padding(.horizontal, 20)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Text(value).font(.subheadline).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func languageRow(_ names: [String]) -> some View {
        HStack(alignment: .top) {
            Text("Languages").font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Text(names.joined(separator: ", "))
                .font(.subheadline)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            Button {
                Haptic.shared.play(.soft)
                onChooseVersion(app.trackViewUrl)
                dismiss()
            } label: {
                Text("Choose a version")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(appData.isDowngrading || appData.storeRequestCount > 0)
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 6)
        }
        .background(.bar)
    }

    private func formattedDate(_ iso: String?) -> String? {
        guard let iso else { return nil }
        let formatter = ISO8601DateFormatter()
        guard let date = formatter.date(from: iso) else { return nil }
        let out = DateFormatter()
        out.dateStyle = .medium
        out.timeStyle = .none
        return out.string(from: date)
    }

    private func compactCount(_ count: Int?) -> String {
        guard let count, count > 0 else { return "0" }
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1_000 { return String(format: "%.1fK", Double(count) / 1_000) }
        return "\(count)"
    }
}

struct ScreenshotLightbox: Identifiable {
    let index: Int
    var id: Int { index }
}

private struct ScreenshotLightboxView: View {
    let urls: [String]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(urls.enumerated()), id: \.offset) { offset, url in
                    AsyncImage(url: URL(string: url)) { image in
                        image.resizable().scaledToFit()
                    } placeholder: { ProgressView() }
                    .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white)
            }
            .padding(16)
        }
        .statusBarHidden(true)
    }
}

extension ITunesApp {
    /// App Store descriptions arrive either as plain text with embedded line breaks
    /// or as loose HTML. The system HTML importer collapses those breaks into spaces,
    /// so convert to plain text manually and keep paragraph breaks intact.
    var plainDescription: String {
        Self.plainText(description)
    }

    static func plainText(_ raw: String?) -> String {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return "" }

        // Turn line/block boundaries into real newlines before stripping tags.
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "</?(p|div|li|h[1-6]|ul|ol|hr)[^>]*>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<li[^>]*>", with: "\n• ", options: .regularExpression)

        // Strip any remaining tags.
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)

        // Decode the entities Apple commonly leaves in the description.
        let entities: [String: String] = [
            "&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">",
            "&quot;": "\"", "&#39;": "'", "&apos;": "'",
            "&ndash;": "–", "&mdash;": "—", "&hellip;": "…",
            "&copy;": "©", "&reg;": "®", "&trade;": "™",
            "&cent;": "¢", "&pound;": "£", "&euro;": "€"
        ]
        for (key, value) in entities {
            text = text.replacingOccurrences(of: key, with: value)
        }
        if let numeric = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") {
            let mutable = NSMutableString(string: text)
            let matches = numeric.matches(in: text, range: NSRange(text.startIndex..., in: text))
            for match in matches.reversed() {
                let body = (mutable as NSString).substring(with: match.range(at: 2))
                let radix = match.range(at: 1).length > 0 ? 16 : 10
                if let scalar = UInt32(body, radix: radix), let unicode = UnicodeScalar(scalar) {
                    mutable.replaceCharacters(in: match.range, with: String(unicode))
                }
            }
            text = mutable as String
        }

        // Trim each line and collapse runs of blank lines to a single blank line.
        let lines = text.components(separatedBy: .newlines).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var result: [String] = []
        var previousBlank = false
        for line in lines {
            if line.isEmpty {
                if !previousBlank { result.append("") }
                previousBlank = true
            } else {
                result.append(line)
                previousBlank = false
            }
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
