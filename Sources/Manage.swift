import SwiftUI
import AppKit

// MARK: Backup management (folder, ZIP, rename, export, import)

extension Model {
    var folderMissing: Bool { !Core.exists(backupFolder) }

    func reloadBackups() { backups = Core.loadBackups() }

    func revealFolder() {
        if folderMissing { try? FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true) }
        NSWorkspace.shared.activateFileViewerSelecting([backupFolder])
    }

    func reveal(_ b: Backup) { NSWorkspace.shared.activateFileViewerSelecting([Core.location(b)]) }

    /// Switches the backups folder; with `move`, the existing backups go along.
    func setBackupFolder(_ url: URL, move: Bool) {
        let target = url.standardizedFileURL
        guard target != backupFolder.standardizedFileURL else { return }
        if !move { backupFolder = target; reloadBackups(); return }
        run("Moving backups…") {
            let errors = Core.moveBackups(to: target)
            return { m in
                m.backupFolder = target
                m.reloadBackups()
                if !errors.isEmpty { m.message = Message(title: "Some backups weren't moved", text: errors.prefix(12).joined(separator: "\n")) }
            }
        }
    }

    func compress(_ b: Backup) {
        run("Compressing…") {
            let err = Core.compress(b)
            return { m in m.reloadBackups(); if let e = err { m.message = Message(title: "Couldn't compress the backup", text: e) } }
        }
    }

    func expand(_ b: Backup) {
        run("Expanding…") {
            let err = Core.expand(b)
            return { m in m.reloadBackups(); if let e = err { m.message = Message(title: "Couldn't expand the backup", text: e) } }
        }
    }

    func rename(_ b: Backup, to name: String) {
        if let e = Core.rename(b, to: name) { message = Message(title: "Couldn't rename the backup", text: e) }
        reloadBackups()
    }

    func exportWithPanel(_ b: Backup) {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = "Export Here"; p.message = "Choose where to save a ZIP copy of this backup."
        guard p.runModal() == .OK, let dir = p.url else { return }
        run("Exporting…") {
            let res = Core.export(b, to: dir)
            return { m in
                switch res {
                case .success(let u): NSWorkspace.shared.activateFileViewerSelecting([u])
                case .failure(let e): m.message = Message(title: "Couldn't export the backup", text: e.message)
                }
            }
        }
    }

    func importWithPanel() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = true; p.allowsMultipleSelection = true
        p.allowedContentTypes = [.zip, .folder]
        p.prompt = "Import"; p.message = "Choose Prefsafe backups: .zip files or backup folders."
        guard p.runModal() == .OK else { return }
        let urls = p.urls
        run("Importing…") {
            var ok = 0, errors: [String] = []
            for u in urls {
                switch Core.importBackup(u) { case .success: ok += 1; case .failure(let e): errors.append(e.message) }
            }
            let ok2 = ok, errors2 = errors
            return { m in
                let ok = ok2, errors = errors2
                m.reloadBackups()
                var t = "\(ok) backup(s) imported into \(m.backupFolder.path.replacingOccurrences(of: Core.home.path, with: "~"))."
                if !errors.isEmpty { t += "\n\n" + errors.joined(separator: "\n") }
                m.message = Message(title: errors.isEmpty ? "Import complete" : "Import finished with problems", text: t)
            }
        }
    }

    func chooseFolderPanel() -> URL? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = backupFolder.deletingLastPathComponent()
        p.prompt = "Use This Folder"; p.message = "Choose where Prefsafe keeps your backups (an external drive or a synced folder works too)."
        return p.runModal() == .OK ? p.url : nil
    }
}

/// Default backup names are timestamps; show those as a readable date, custom names as they are.
func displayName(_ b: Backup) -> String {
    b.folder.range(of: #"^\d{4}-\d\d-\d\d \d\d\.\d\d\.\d\d"#, options: .regularExpression) != nil
        ? b.created.formatted(date: .abbreviated, time: .shortened) : b.folder
}

/// The same actions in the sidebar's context menu and in the backup's ⋯ menu.
struct BackupMenuItems: View {
    @EnvironmentObject var m: Model
    let backup: Backup
    var body: some View {
        Button("Show in Finder") { m.reveal(backup) }
        Button("Rename…") { m.renaming = backup }
        if backup.zipped {
            Button("Expand ZIP to Folder") { m.expand(backup) }
        } else {
            Button("Compress to ZIP") { m.compress(backup) }
        }
        Button("Export a Copy…") { m.exportWithPanel(backup) }
        Divider()
        Button("Delete Backup…", role: .destructive) { m.deleting = backup }
    }
}

/// Rename and delete dialogs, attached once to the main window.
struct BackupDialogs: ViewModifier {
    @EnvironmentObject var m: Model
    @Binding var page: Page?
    @State private var newName = ""

    func body(content: Content) -> some View {
        content
            .alert("Rename Backup", isPresented: Binding(get: { m.renaming != nil }, set: { if !$0 { m.renaming = nil } })) {
                TextField("Name", text: $newName)
                Button("Rename") {
                    if let b = m.renaming {
                        m.rename(b, to: newName)
                        let n = newName.trimmingCharacters(in: .whitespaces)
                        if let nb = m.backups.first(where: { $0.folder == n }) { page = .backup(nb.folder) }
                    }
                    m.renaming = nil
                }
                Button("Cancel", role: .cancel) { m.renaming = nil }
            } message: {
                Text("This renames the backup's \(m.renaming?.zipped == true ? "ZIP file" : "folder") on disk.")
            }
            .onChange(of: m.renaming?.id) { _, _ in newName = m.renaming?.folder ?? "" }
            .confirmationDialog("Delete this backup?", isPresented: Binding(get: { m.deleting != nil }, set: { if !$0 { m.deleting = nil } })) {
                Button("Move Backup to Trash", role: .destructive) {
                    if let b = m.deleting { m.deleteBackup(b); page = .mac }
                    m.deleting = nil
                }
                Button("Cancel", role: .cancel) { m.deleting = nil }
            } message: {
                Text("“\(m.deleting.map(displayName) ?? "")” will be moved to the Trash.")
            }
    }
}

// MARK: Settings window

struct SettingsView: View {
    @EnvironmentObject var m: Model
    @State private var pendingFolder: URL?

    var folderText: String { m.backupFolder.path.replacingOccurrences(of: Core.home.path, with: "~") }

    var body: some View {
        Form {
            Section {
                LabeledContent("Backup folder") {
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(folderText).font(.system(.callout, design: .monospaced))
                            .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        HStack {
                            if m.backupFolder != Core.defaultBackupRoot {
                                Button("Use Default") { ask(Core.defaultBackupRoot) }
                            }
                            Button("Show in Finder") { m.revealFolder() }
                            Button("Change…") { if let u = m.chooseFolderPanel() { ask(u) } }
                        }
                    }
                }
                if m.folderMissing {
                    Label("This folder doesn't exist right now (an unplugged drive?). It's created with the next backup.", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
            } header: { Text("Where") }

            Section {
                Toggle("Save new backups as ZIP archives", isOn: $m.zipBackups)
                Text("A ZIP is smaller and easier to move or share. Prefsafe restores from ZIPs directly, and you can switch any backup between ZIP and folder later.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Include caches and logs", isOn: $m.includeCaches)
            } header: { Text("How") }

            Section {
                LabeledContent("Backups") {
                    Text("\(m.backups.count) · \(fmtSize(m.backups.reduce(0) { $0 + ($1.archiveSize ?? $1.size) }))").monospacedDigit()
                }
                HStack {
                    Spacer()
                    Button("Import Backup…") { m.importWithPanel() }
                }
            } header: { Text("Your backups") }

            Section {
                HStack {
                    Text("Prefsafe is free. If it saved you time, you can buy me a coffee.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("☕ Buy Me a Coffee") { openCoffee() }
                }
            } header: { Text("Support") }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .confirmationDialog("Move your existing backups too?", isPresented: Binding(get: { pendingFolder != nil }, set: { if !$0 { pendingFolder = nil } })) {
            Button("Move \(m.backups.count) Backups") { if let u = pendingFolder { m.setBackupFolder(u, move: true) }; pendingFolder = nil }
            Button("Leave Them Where They Are") { if let u = pendingFolder { m.setBackupFolder(u, move: false) }; pendingFolder = nil }
            Button("Cancel", role: .cancel) { pendingFolder = nil }
        } message: {
            Text("New backups will go to \(pendingFolder?.path.replacingOccurrences(of: Core.home.path, with: "~") ?? ""). Backups left in the old folder won't show in Prefsafe until you switch back or import them.")
        }
    }

    func ask(_ u: URL) {
        if m.backups.isEmpty { m.setBackupFolder(u, move: false) } else { pendingFolder = u }
    }
}
