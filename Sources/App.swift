import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct PrefsafeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = Model()
    var body: some Scene {
        WindowGroup("Prefsafe") {
            ContentView().environmentObject(model).frame(minWidth: 940, minHeight: 620)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Buy Me a Coffee…") { openCoffee() }
            }
            CommandGroup(after: .newItem) {
                Button("Import Backup…") { model.importWithPanel() }.keyboardShortcut("o")
                Button("Show Backups Folder") { model.revealFolder() }
            }
        }
        Settings {
            SettingsView().environmentObject(model)
        }
    }
}

/// Prefsafe is free; this is where people can say thanks (same page as the Alleyoop Figma plugin).
let coffeeURL = URL(string: "https://ko-fi.com/dobotibi")!
func openCoffee() { NSWorkspace.shared.open(coffeeURL) }

func fmtSize(_ s: Int64) -> String { ByteCountFormatter.string(fromByteCount: s, countStyle: .file) }
func total(_ items: [Item]) -> Int64 { items.reduce(0) { $0 + $1.size } }

let dateFmt: DateFormatter = {
    let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .medium; return f
}()

struct AppGroup: Identifiable { var id: String { name }; let name: String; let items: [Item] }

/// Order: Photoshop, Illustrator, InDesign; then apps still installed; then apps that only left
/// files behind; then Creative Cloud & licensing; then everything else.
func grouped(_ items: [Item], installed: [String: Bool] = [:], keepPinned: Bool = false) -> [AppGroup] {
    var byName = Dictionary(grouping: items, by: \.group)
    if keepPinned { for p in Core.pinned where byName[p] == nil { byName[p] = [] } }
    func rank(_ n: String) -> Int {
        if let i = Core.pinned.firstIndex(of: n) { return i }
        if n == Core.otherGroup { return 6 }
        if n == Core.licensingGroup { return 5 }
        return installed[n] == true ? 3 : 4
    }
    // Your-account items first, then system-wide ones.
    return byName.map { AppGroup(name: $0.key, items: $0.value.filter { !$0.system } + $0.value.filter(\.system)) }
        .sorted { a, b in
            let ra = rank(a.name), rb = rank(b.name)
            return ra != rb ? ra < rb : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
}

// MARK: Model

@MainActor
final class Model: ObservableObject {
    struct Message: Identifiable { let id = UUID(); let title: String; let text: String; var coffee = false }

    @Published var items: [Item] = []
    @Published var selected = Set<String>()
    @Published var includeCaches = UserDefaults.standard.bool(forKey: "includeCaches") {
        didSet { UserDefaults.standard.set(includeCaches, forKey: "includeCaches") }
    }
    @Published var zipBackups = UserDefaults.standard.bool(forKey: "zipBackups") {
        didSet { UserDefaults.standard.set(zipBackups, forKey: "zipBackups") }
    }
    /// Where backups are kept (Settings › Backup folder).
    @Published var backupFolder: URL = Core.defaultBackupRoot {
        didSet {
            Core.backupRoot = backupFolder
            if backupFolder == Core.defaultBackupRoot { UserDefaults.standard.removeObject(forKey: "backupFolder") }
            else { UserDefaults.standard.set(backupFolder.path, forKey: "backupFolder") }
        }
    }
    @Published var renaming: Backup?
    @Published var deleting: Backup?
    @Published var installed: [String: Bool] = [:]
    @Published var backups: [Backup] = []
    @Published var busy: String?
    @Published var message: Message?

    var userItems: [Item] { items.filter { !$0.system } }
    var systemItems: [Item] { items.filter(\.system) }
    /// Known apps with no files anywhere and no app bundle (Photoshop, Illustrator, InDesign are always listed above).
    var notFound: [String] {
        guard busy == nil, !items.isEmpty else { return [] }
        let found = Set(items.map(\.group))
        return Core.appGroups.filter { !found.contains($0) && installed[$0] != true && !Core.pinned.contains($0) }
    }
    var selectedItems: [Item] { items.filter { selected.contains($0.id) } }
    var toBackup: [Item] { selectedItems.filter { includeCaches || !$0.isCache } }
    var backedUp: Set<String> { Set(backups.flatMap { $0.items.map(\.id) }) }

    private var preselected = false

    init() {
        if let p = UserDefaults.standard.string(forKey: "backupFolder") { backupFolder = URL(fileURLWithPath: p, isDirectory: true) }
        Core.backupRoot = backupFolder
        refresh()
    }

    func refresh() {
        run("Looking for Adobe files…") {
            let items = Core.scan()
            let inst = Core.installedMap(groups: Core.appGroups + [Core.licensingGroup])
            let backups = Core.loadBackups()
            return { m in
                m.items = items; m.installed = inst; m.backups = backups
                m.selected = m.selected.intersection(items.map(\.id))
                // First scan: everything worth keeping (your settings, not caches) is ready to back up.
                if !m.preselected { m.selected = Set(items.filter { !$0.system && !$0.isCache }.map(\.id)); m.preselected = true }
            }
        }
    }

    func backup() {
        let list = toBackup, zip = zipBackups
        run(zip ? "Backing up and compressing…" : "Backing up…") {
            let (b, r) = Core.backup(list, zip: zip)
            let backups = Core.loadBackups()
            return { m in
                m.backups = backups
                m.report(title: b == nil ? "Backup failed" : "Backup complete", coffee: b != nil,
                         ok: "\(r.done) items saved to:\n\(b.map { Core.location($0).path.replacingOccurrences(of: Core.home.path, with: "~") } ?? "")", r)
            }
        }
    }

    func delete() {
        let list = selectedItems
        run("Removing…") {
            let r = Core.delete(list)
            return { m in
                var ok = "\(r.done) items removed."
                if list.contains(where: { !$0.system }) { ok += "\nUser-level items are in the Trash." }
                if list.contains(where: \.system) { ok += "\nSystem-wide items were moved to a “Removed system items” entry under Backups. Restart your Mac to stop any Adobe background services that were still running." }
                m.report(title: "Done", ok: ok, r)
                m.refresh()
            }
        }
    }

    func restore(_ b: Backup, _ list: [Item]) {
        run("Restoring…") {
            let r = Core.restore(b, items: list)
            return { m in
                m.report(title: "Restore complete", coffee: true, ok: "\(r.done) items copied back to their original location.", r)
                m.refresh()
            }
        }
    }

    func deleteBackup(_ b: Backup) {
        do { try Core.deleteBackup(b) } catch { message = Message(title: "Couldn't delete the backup", text: error.localizedDescription) }
        backups = Core.loadBackups()
    }

    func report(title: String, coffee: Bool = false, ok: String, _ r: OpResult) {
        var text = ok
        if !r.errors.isEmpty {
            text += "\n\n\(r.errors.count) problem(s):\n" + r.errors.prefix(12).joined(separator: "\n")
            if r.errors.count > 12 { text += "\n…and \(r.errors.count - 12) more" }
            if r.errors.contains(where: { $0.localizedCaseInsensitiveContains("not permitted") }) {
                text += "\n\nTip: turn on Full Disk Access for this app in System Settings › Privacy & Security, then try again."
            }
        }
        // Like Alleyoop: the coffee offer shows up only after something worked.
        message = Message(title: r.cancelled ? "Partly cancelled" : title, text: text,
                          coffee: coffee && !r.cancelled && r.errors.isEmpty && r.done > 0)
    }

    func run(_ label: String, _ work: @escaping @Sendable () -> @MainActor @Sendable (Model) -> Void) {
        busy = label
        Task.detached {
            let apply = work()
            await MainActor.run { self.busy = nil; apply(self) }
        }
    }

    /// Visible Adobe apps that are running right now.
    var runningWarning: String {
        let names = NSWorkspace.shared.runningApplications
            .filter { ($0.bundleIdentifier ?? "").lowercased().hasPrefix("com.adobe") && $0.activationPolicy == .regular }
            .compactMap(\.localizedName)
        return names.isEmpty ? "" : "\n\nWarning: \(names.joined(separator: ", ")) is running. Quit it first, or it may overwrite the change."
    }
}
