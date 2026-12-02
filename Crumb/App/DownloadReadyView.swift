import SwiftUI

struct DownloadReadyView: View {
    let record: DownloadRecord
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    CrumbIdentityRow(
                        title: record.appName,
                        detail: String.localizedStringWithFormat("Version %@".localized, record.version),
                        symbol: "checkmark.circle.fill"
                    )
                }
                Section {
                    Button { dismiss(); DeviceWorkflow.shared.install(record) } label: { Label("Install now", systemImage: "arrow.down.app") }
                    if let url = record.exportableFileURL {
                        ShareLink(item: url) { Label("Export IPA", systemImage: "square.and.arrow.up") }
                    } else {
                        Text("The encrypted original stays private. Decrypt before exporting.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .crumbScreen("Download complete".localized)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }

        }
    }
}
