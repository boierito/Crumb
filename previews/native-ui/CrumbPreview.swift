import SwiftUI
import UIKit

@main
struct CrumbPreviewApp: App {
    var body: some Scene {
        WindowGroup { CrumbPreview() }
    }
}

struct CrumbPreview: View {
    @State private var tab = ProcessInfo.processInfo.arguments.first(where: { ["search", "downloads", "favourites", "account", "settings"].contains($0) }) ?? "search"
    @State private var query = "Notes"
    @State private var clean = true

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                List {
                    Section {
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("Nombre, enlace, ID o bundle ID", text: $query)
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .padding(.leading, 15).padding(.trailing, 3).frame(minHeight: 48)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                        .overlay { Capsule().strokeBorder(Color(uiColor: .separator).opacity(0.4)) }
                        .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                        HStack(spacing: 5) {
                            Label("Argentina", systemImage: "globe")
                            Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        .frame(minHeight: 44)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }
                    Section("Resultados") {
                        result("Field Notes", "Example Studio", "note.text", .orange)
                        result("Daybook", "Sample Works", "book.closed.fill", .indigo)
                        result("Pocket Journal", "Example Studio", "bookmark.fill", .teal)
                    }
                }
                .crumbScreen("Buscar", largeTitle: true)
            }.tabItem { Label("Buscar", systemImage: "magnifyingglass") }.tag("search")
            NavigationStack {
                List {
                    Section("En curso") {
                        VStack(alignment: .leading, spacing: 12) {
                            CrumbIdentityRow(title: "Field Notes", detail: "Descargando", symbol: "arrow.down.app")
                            ProgressView(value: 0.61)
                            HStack {
                                Text("36 de 59 MB")
                                Spacer()
                                Text("61 %").monospacedDigit()
                            }.font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
                    }
                    Section("Descargas completadas") {
                        CrumbIdentityRow(title: "Daybook", detail: "Versión 2.4.1", symbol: "shippingbox")
                    }
                }
                .crumbScreen("Descargas", largeTitle: true)
            }.tabItem { Label("Descargas", systemImage: "square.and.arrow.down") }.tag("downloads")
            NavigationStack {
                List {
                    Section {
                        CrumbIdentityRow(title: "Field Notes", detail: "com.example.fieldnotes", symbol: "star.fill")
                        CrumbIdentityRow(title: "Daybook", detail: "com.example.daybook", symbol: "star.fill")
                    }
                }
                .crumbScreen("Favoritos", largeTitle: true)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("Editar") {} } }
            }.tabItem { Label("Favoritos", systemImage: "star") }.tag("favourites")
            NavigationStack {
                List {
                    Section {
                        CrumbIdentityRow(title: "Sesión iniciada", detail: "demo@example.com", symbol: "person.crop.circle.fill")
                        LabeledContent {
                            Text("AR").monospaced()
                        } label: {
                            Label("Región de la cuenta", systemImage: "globe")
                        }
                    }
                    Section {
                        Button("Cerrar sesión", role: .destructive) {}
                    } footer: {
                        Text("Tus favoritos y descargas permanecen en el dispositivo.")
                    }
                }
                .crumbScreen("Cuenta", largeTitle: true)
            }.tabItem { Label("Cuenta", systemImage: "person.crop.circle") }.tag("account")
            NavigationStack {
                List {
                    Section {
                        LabeledContent("Idioma", value: "Español")
                    } header: {
                        Label("Idioma", systemImage: "globe")
                    }
                    Section {
                        Toggle(isOn: $clean) {
                            Text("Limpieza automática")
                            Text("Elimina archivos temporales que ya no se necesitan.")
                        }
                    } header: {
                        Label("Almacenamiento", systemImage: "internaldrive")
                    }
                    Section {
                        CrumbIdentityRow(title: "Crumb", detail: "Versión de prueba visual", symbol: "square.stack")
                        Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    } header: {
                        Label("Acerca de", systemImage: "info.circle")
                    }
                }
                .crumbScreen("Ajustes", largeTitle: true)
            }.tabItem { Label("Ajustes", systemImage: "gearshape") }.tag("settings")
        }
    }

    private func result(_ name: String, _ detail: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(color, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text("Versiones")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
        }
        .padding(.vertical, 8)
    }
}
