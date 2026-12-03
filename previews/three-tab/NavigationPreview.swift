import SwiftUI
import UIKit

struct AppVersion: Identifiable, Hashable {
    let id: String
    let date: String
}
struct CatalogApp: Identifiable, Hashable {
    let id: String
    let name: String
    let maker: String
    let category: String
    let symbol: String
    let tone: String
    let about: String
    let versions: [AppVersion]

    static let catalog: [Self] = [
        .init(id: "field", name: "Field Notes", maker: "Field Studio", category: "Productividad", symbol: "note.text", tone: "blue",
              about: "Una libreta para capturar ideas, organizar proyectos y retomar lo que estabas haciendo.",
              versions: [.init(id: "4.8.2", date: "2 dic. 2026"), .init(id: "4.8.1", date: "18 nov. 2026"), .init(id: "4.7.0", date: "27 oct. 2026")]),
        .init(id: "day", name: "Daybook", maker: "North Works", category: "Organización", symbol: "calendar", tone: "indigo",
              about: "Un lugar para tus planes y notas del día.", versions: [.init(id: "2.4.1", date: "22 nov. 2026"), .init(id: "2.3.0", date: "10 oct. 2026")]),
        .init(id: "atlas", name: "Pocket Atlas", maker: "North Works", category: "Referencia", symbol: "map.fill", tone: "teal",
              about: "Mapas y listas para planear tu próximo viaje.", versions: [.init(id: "1.9.3", date: "28 nov. 2026")])
    ]
    static let field = catalog[0]
    static let day = catalog[1]
}

struct Transfer: Identifiable, Hashable {
    let app: CatalogApp
    let version: AppVersion
    var progress: Double
    var id: String { app.id + ":" + version.id }
}

enum LibrarySection: String, CaseIterable, Identifiable {
    case favourites = "Favoritos"
    case files = "Archivos"
    var id: Self { self }
}
enum Destination: String {
    case explore, activity, library
}
enum Panel: Identifiable {
    case versions(CatalogApp, String)
    case profile(Bool)
    case file(Transfer)
    var id: String {
        switch self {
        case .versions(let app, let v): return "versions:" + app.id + ":" + v
        case .profile(let settings): return settings ? "settings" : "profile"
        case .file(let transfer): return "file:" + transfer.id
        }
    }
}
enum Appearance: String, CaseIterable, Identifiable {
    case system = "Sistema", light = "Claro", dark = "Oscuro"
    var id: Self { self }
    var scheme: ColorScheme? {
        switch self { case .system: return nil; case .light: return .light; case .dark: return .dark }
    }
}

@MainActor final class PreviewStore: ObservableObject {
    @Published var tab: Destination = .explore
    @Published var path: [CatalogApp] = []
    @Published var library: LibrarySection = .favourites
    @Published var panel: Panel?
    @Published var query = ""
    @Published var recents = ["Field Notes", "Daybook"]
    @Published var favourites: Set<String> = ["field", "day"]
    @Published var active: [Transfer] = [.init(app: .field, version: CatalogApp.field.versions[1], progress: 0.62)]
    @Published var files: [Transfer] = [.init(app: .day, version: CatalogApp.day.versions[0], progress: 1)]
    @Published var appearance: Appearance = .system
    @Published var showRecents = true
    @Published var showDock = true
    @Published var notice: String?

    var matches: [CatalogApp] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return [] }
        return CatalogApp.catalog.filter {
            $0.name.localizedCaseInsensitiveContains(key) || $0.maker.localizedCaseInsensitiveContains(key)
        }
    }
    func remember() {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        recents.removeAll { $0.caseInsensitiveCompare(key) == .orderedSame }
        recents = Array(([key] + recents).prefix(5))
    }
    func show(_ app: CatalogApp) {
        remember()
        if tab == .explore { path.append(app) }
        else { tab = .explore; path = [app] }
    }
    func toggle(_ app: CatalogApp) {
        if !favourites.insert(app.id).inserted { favourites.remove(app.id) }
    }
    func enqueue(_ app: CatalogApp, _ version: AppVersion) {
        let task = Transfer(app: app, version: version, progress: 0)
        guard !active.contains(where: { $0.id == task.id }), !files.contains(where: { $0.id == task.id }) else {
            notice = "Esa versión ya está en Actividad o en Archivos."
            panel = nil
            return
        }
        active.append(task)
        panel = nil
        notice = "Agregada a Actividad"
    }
    func advance() {
        guard !active.isEmpty else { return }
        for i in active.indices { active[i].progress = min(1, active[i].progress + 0.085) }
        let finished = active.filter { $0.progress >= 1 }
        active.removeAll { $0.progress >= 1 }
        if !finished.isEmpty { files.insert(contentsOf: finished, at: 0) }
    }
    func cancel(_ record: Transfer) { active.removeAll { $0.id == record.id } }
    func openFiles() { library = .files; tab = .library }

    func showScenario(_ scenario: String) {
        switch scenario {
        case "results": query = "Field"
        case "detail": query = "Field"; show(.field)
        case "versions": query = "Field"; show(.field); panel = .versions(.field, "4.8.2")
        case "activity": tab = .activity
        case "favourites": tab = .library; library = .favourites
        case "files": openFiles()
        case "file": openFiles(); if let first = files.first { panel = .file(first) }
        case "profile": panel = .profile(false)
        case "settings": panel = .profile(true)
        default: break
        }
    }
    static func selfTest() {
        let s = PreviewStore()
        s.query = " field "
        precondition(s.matches.map(\.id) == ["field"])
        s.show(.field)
        precondition(s.path.map(\.id) == ["field"] && s.recents.first == "field")
        s.toggle(.field); precondition(!s.favourites.contains("field"))
        s.toggle(.field); precondition(s.favourites.contains("field"))
        s.enqueue(.field, CatalogApp.field.versions[0])
        s.enqueue(.field, CatalogApp.field.versions[0])
        precondition(s.active.filter { $0.id == "field:4.8.2" }.count == 1)
        for _ in 0..<16 { s.advance() }
        precondition(s.active.isEmpty && s.files.contains(where: { $0.id == "field:4.8.2" }))
        s.openFiles(); precondition(s.tab == .library && s.library == .files)
        s.enqueue(.atlasFixture, CatalogApp.catalog[2].versions[0])
        if let item = s.active.first { s.cancel(item) }
        precondition(s.active.isEmpty)
    }
}
private extension CatalogApp { static var atlasFixture: Self { catalog[2] } }

private enum Theme {
    static var accent: Color { .blue }
    static var canvas: Color { Color(uiColor: .systemGroupedBackground) }
    static var surface: Color { Color(uiColor: .secondarySystemGroupedBackground) }
    static var rule: Color { Color(uiColor: .separator).opacity(0.3) }
}

struct AppTile: View {
    let app: CatalogApp
    var size: CGFloat = 48
    var body: some View {
        let tint: Color = app.tone == "blue" ? .blue : app.tone == "teal" ? .teal : .indigo
        Image(systemName: app.symbol)
            .font(.system(size: size * 0.41, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.26))
            .accessibilityHidden(true)
    }
}
struct AppLine: View {
    let app: CatalogApp
    var note: String? = nil
    var body: some View {
        HStack(spacing: 12) {
            AppTile(app: app)
            VStack(alignment: .leading, spacing: 5) {
                Text(app.name).font(.headline)
                Text(note ?? app.maker).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}
struct EmptyLine: View {
    let title: String
    let copy: String
    let symbol: String
    var body: some View { CrumbIdentityRow(title: title, detail: copy, symbol: symbol) }
}

@main struct CrumbNavigationPreviewApp: App {
    var body: some Scene { WindowGroup { PrototypeRoot() } }
}

struct PrototypeRoot: View {
    @StateObject private var store = PreviewStore()
    @State private var configured = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let scenario = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("scene-") }?.replacingOccurrences(of: "scene-", with: "")
    var body: some View {
        TabView(selection: $store.tab) {
            NavigationStack(path: $store.path) {
                ExploreView(store: store)
                    .navigationDestination(for: CatalogApp.self) { app in AppDetail(store: store, app: app) }
            }
            .tabItem { Label("Explorar", systemImage: "magnifyingglass") }.tag(Destination.explore)

            NavigationStack { ActivityScreen(store: store) }
                .tabItem { Label("Actividad", systemImage: "arrow.down.circle") }.tag(Destination.activity)

            NavigationStack { LibraryScreen(store: store) }
                .tabItem { Label("Biblioteca", systemImage: "square.stack") }.tag(Destination.library)
        }
        .environmentObject(store)
        .tint(Theme.accent)
        .preferredColorScheme(store.appearance.scheme)
        .sheet(item: $store.panel) { item in panel(item) }
        .alert("Crumb", isPresented: Binding(
            get: { store.notice != nil && store.panel == nil },
            set: { if !$0 { store.notice = nil } }
        )) { Button("Entendido", role: .cancel) { store.notice = nil } }
        message: { Text(store.notice ?? "") }
        .task {
            if !configured {
                configured = true
                PreviewStore.selfTest()
                print("CRUMB_SELF_TEST_PASS")
                if let scenario { store.showScenario(scenario) }
            }
            guard scenario == nil else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 650_000_000) } catch { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { store.advance() }
            }
        }
    }

    @ViewBuilder private func panel(_ item: Panel) -> some View {
        switch item {
        case .versions(let app, let version):
            VersionsSheet(store: store, app: app, version: version)
                .presentationDetents([.height(485), .large])
                .presentationDragIndicator(.visible)
        case .profile(let settings):
            ProfileScreen(store: store, showSettings: settings)
        case .file(let item):
            FileSheet(store: store, item: item)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

private struct ProfileButton: View {
    @ObservedObject var store: PreviewStore
    var body: some View {
        Button { store.panel = .profile(false) } label: {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 25, weight: .regular))
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Cuenta y ajustes")
    }
}

struct ExploreView: View {
    @ObservedObject var store: PreviewStore
    @FocusState private var queryFocused: Bool
    private var hasQuery: Bool { !store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Nombre de la aplicación", text: $store.query)
                        .focused($queryFocused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .onSubmit { store.remember(); queryFocused = false }
                    if hasQuery {
                        Button { store.query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                .frame(minWidth: 40, minHeight: 44)
                        }.buttonStyle(.plain).accessibilityLabel("Borrar búsqueda")
                    }
                }
                .padding(.leading, 15).padding(.trailing, 8).frame(minHeight: 48)
                .background(Theme.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(Theme.rule) }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            if hasQuery {
                Section("Resultados") {
                    if store.matches.isEmpty {
                        EmptyLine(title: "Sin resultados", copy: "Probá con otro nombre.", symbol: "magnifyingglass")
                    }
                    ForEach(store.matches) { app in result(app) }
                }
            } else {
                if store.showRecents && !store.recents.isEmpty {
                    Section("Recientes") {
                        ForEach(store.recents, id: \.self) { term in
                            Button { store.query = term; queryFocused = false } label: {
                                Label(term, systemImage: "clock").foregroundStyle(.primary)
                            }
                        }
                    }
                }
                Section("Catálogo de prueba") {
                    ForEach(CatalogApp.catalog) { app in result(app) }
                }
            }
        }
        .crumbScreen("Explorar", largeTitle: true)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { ProfileButton(store: store) } }
        .safeAreaInset(edge: .bottom, spacing: 0) { ActivityDock(store: store) }
        .scrollDismissesKeyboard(.interactively)
    }

    private func result(_ app: CatalogApp) -> some View {
        Button {
            queryFocused = false
            store.show(app)
        } label: {
            HStack(spacing: 0) {
                AppLine(app: app)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint("Abrir ficha")
    }
}

struct AppDetail: View {
    @ObservedObject var store: PreviewStore
    let app: CatalogApp
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: 15) {
                        AppTile(app: app, size: 72)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(app.name).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                            Text(app.maker).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button { store.toggle(app) } label: {
                            Image(systemName: store.favourites.contains(app.id) ? "star.fill" : "star")
                                .font(.title3).frame(width: 44, height: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(store.favourites.contains(app.id) ? "Quitar de Favoritos" : "Guardar en Favoritos")
                    }
                    if let latest = app.versions.first {
                        Button { store.panel = .versions(app, latest.id) } label: {
                            Label("Elegir versión", systemImage: "square.stack").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent).controlSize(.large)
                    }
                }
                .padding(.vertical, 9)
            }
            Section("Historial de versiones") {
                ForEach(app.versions) { version in
                    Button { store.panel = .versions(app, version.id) } label: {
                        HStack {
                            Text(version.id).monospacedDigit().foregroundStyle(.primary)
                            Spacer()
                            Text(version.date).font(.subheadline).foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            Section("Acerca de") {
                Text(app.about).foregroundStyle(.secondary)
                LabeledContent("Categoría", value: app.category)
            }
        }
        .crumbScreen("Ficha")
        .safeAreaInset(edge: .bottom, spacing: 0) { ActivityDock(store: store) }
    }
}

struct VersionsSheet: View {
    @ObservedObject var store: PreviewStore
    let app: CatalogApp
    @State var version: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section { AppLine(app: app) }
                Section("Versiones disponibles") {
                    ForEach(app.versions) { item in
                        Button { version = item.id } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.id).font(.headline).foregroundStyle(.primary)
                                    Text(item.date).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if item.id == version {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
                                }
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(item.id == version ? .isSelected : [])
                    }
                }
            }
            .crumbScreen("Elegir versión")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button {
                    if let selected = app.versions.first(where: { $0.id == version }) { store.enqueue(app, selected) }
                } label: {
                    Label("Agregar a Actividad", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(.bar)
            }
        }
    }
}

struct ActivityDock: View {
    @ObservedObject var store: PreviewStore
    var body: some View {
        if store.showDock, let task = store.active.first {
            Button { store.tab = .activity } label: {
                HStack(spacing: 11) {
                    AppTile(app: task.app, size: 32)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.app.name).font(.caption.weight(.semibold)).foregroundStyle(.primary)
                        ProgressView(value: task.progress)
                    }
                    Text(task.progress, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Image(systemName: "chevron.up").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }.padding(.horizontal, 15).padding(.vertical, 8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15))
                .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(Theme.rule) }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 17).padding(.vertical, 6)
            .accessibilityLabel("Ver actividad de " + task.app.name)
            .accessibilityValue(Text(task.progress, format: .percent.precision(.fractionLength(0))))
        }
    }
}

struct ActivityScreen: View {
    @ObservedObject var store: PreviewStore
    var body: some View {
        List {
            Section("En curso") {
                if store.active.isEmpty { EmptyLine(title: "No hay tareas en curso", copy: "Al elegir una versión, el progreso aparece acá.", symbol: "arrow.down.circle") }
                ForEach(store.active) { item in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            AppLine(app: item.app, note: "Versión " + item.version.id)
                            Button { store.cancel(item) } label: {
                                Image(systemName: "xmark.circle").foregroundStyle(.secondary).frame(width: 44, height: 44)
                            }.buttonStyle(.borderless).accessibilityLabel("Cancelar tarea")
                        }
                        ProgressView(value: item.progress)
                        HStack {
                            Text("En curso")
                            Spacer()
                            Text(item.progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 7)
                }
            }
            if !store.files.isEmpty {
                Section("Completadas") {
                    ForEach(store.files) { item in
                        HStack {
                            AppLine(app: item.app, note: "Versión " + item.version.id)
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
                        }
                    }
                    Button { store.openFiles() } label: { Label("Ir a Archivos", systemImage: "folder") }
                }
            }
        }
        .crumbScreen("Actividad", largeTitle: true)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { ProfileButton(store: store) } }
    }
}

struct LibraryScreen: View {
    @ObservedObject var store: PreviewStore
    var body: some View {
        List {
            Section {
                Picker("Vista de Biblioteca", selection: $store.library) {
                    ForEach(LibrarySection.allCases) { section in Text(section.rawValue).tag(section) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 7, leading: 0, bottom: 7, trailing: 0))
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            if store.library == .favourites {
                Section {
                    if store.favourites.isEmpty { EmptyLine(title: "Sin favoritos", copy: "Guardá una app desde su ficha.", symbol: "star") }
                    ForEach(CatalogApp.catalog.filter { store.favourites.contains($0.id) }) { app in
                        Button { store.show(app) } label: { AppLine(app: app) }.buttonStyle(.plain)
                    }
                } header: { Text("Apps guardadas") }
            } else {
                Section("En este dispositivo") {
                    if store.files.isEmpty { EmptyLine(title: "Sin archivos", copy: "Las tareas completadas aparecen acá.", symbol: "folder") }
                    ForEach(store.files) { item in
                        Button { store.panel = .file(item) } label: {
                            HStack {
                                AppLine(app: item.app, note: "Versión " + item.version.id)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .crumbScreen("Biblioteca", largeTitle: true)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { ProfileButton(store: store) } }
        .safeAreaInset(edge: .bottom, spacing: 0) { ActivityDock(store: store) }
    }
}

struct FileSheet: View {
    @ObservedObject var store: PreviewStore
    let item: Transfer
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    AppLine(app: item.app, note: "Versión " + item.version.id)
                    LabeledContent("Estado", value: "Guardado")
                    LabeledContent("Origen", value: "Datos de prueba")
                }
                Section {
                    Button {
                        store.panel = nil
                        store.show(item.app)
                    } label: {
                        Label("Ver ficha de la app", systemImage: "arrow.forward")
                    }
                }
            }
            .crumbScreen("Archivo")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
    }
}

struct ProfileScreen: View {
    @ObservedObject var store: PreviewStore
    @State var showSettings: Bool
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    CrumbIdentityRow(title: "Cuenta de prueba", detail: "demo@example.com", symbol: "person.crop.circle.fill")
                    LabeledContent("Región", value: "Argentina")
                }
                Section {
                    Button { showSettings = true } label: {
                        Label("Ajustes", systemImage: "gearshape")
                    }
                } footer: { Text("La vista de prueba no usa una cuenta real.") }
            }
            .crumbScreen("Cuenta", largeTitle: true)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .navigationDestination(isPresented: $showSettings) { SettingsScreen(store: store) }
        }
    }
}

struct SettingsScreen: View {
    @ObservedObject var store: PreviewStore
    var body: some View {
        List {
            Section("Apariencia") {
                Picker("Tema", selection: $store.appearance) {
                    ForEach(Appearance.allCases) { item in Text(item.rawValue).tag(item) }
                }
            }
            Section("Navegación") {
                Toggle("Mostrar búsquedas recientes", isOn: $store.showRecents)
                Toggle("Indicador de actividad", isOn: $store.showDock)
            }
            Section("Acerca de") {
                CrumbIdentityRow(title: "Crumb", detail: "Vista de prueba · navegación renovada", symbol: "square.stack")
            }
        }
        .crumbScreen("Ajustes")
    }
}
