import SwiftUI
import AppKit

func itemsText(_ n: Int) -> String { n == 1 ? "1 item" : "\(n) items" }

// MARK: Look

/// The amber of the icon's slider knobs; used for selection only.
let amber = Color(red: 0.96, green: 0.62, blue: 0.11)

/// Solid, high-contrast main action (graphite in light mode, white in dark mode).
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16).padding(.vertical, 8)
            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(scheme == .dark ? Color.white : Color(white: 0.12)))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.3)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold)).tracking(0.6)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 14).padding(.bottom, 2)
    }
}

struct Pill: View {
    let text: String; var color: Color = .secondary
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.13), in: Capsule())
            .foregroundStyle(color)
    }
}

struct Check: View {
    let state: Int   // 0 none, 1 some, 2 all
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: state == 2 ? "checkmark.square.fill" : state == 1 ? "minus.square.fill" : "square")
                .font(.system(size: 15))
                .foregroundStyle(state == 0 ? Color.secondary.opacity(0.6) : amber)
        }
        .buttonStyle(.plain)
    }
}

func checkState(_ items: [Item], _ sel: Set<String>) -> Int {
    let n = items.filter { sel.contains($0.id) }.count
    return n == 0 ? 0 : n == items.count ? 2 : 1
}

func toggle(_ items: [Item], in sel: inout Set<String>) {
    if checkState(items, sel) == 2 { sel.subtract(items.map(\.id)) } else { sel.formUnion(items.map(\.id)) }
}

// MARK: Shell

enum Page: Hashable { case mac, backup(String) }   // backup by its name on disk (stays put when zipped/unzipped)

struct ContentView: View {
    @EnvironmentObject var m: Model
    @State private var page: Page? = .mac

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                Label("This Mac", systemImage: "laptopcomputer").tag(Page.mac)
                Section("Backups") {
                    if m.backups.isEmpty {
                        Text("None yet").foregroundStyle(.tertiary)
                    }
                    ForEach(m.backups) { b in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(displayName(b)).lineLimit(1).truncationMode(.middle)
                                Text(b.kind == nil ? "\(itemsText(b.items.count)) · \(fmtSize(b.archiveSize ?? b.size))" : b.title)
                                    .font(.caption).foregroundStyle(b.kind == nil ? Color.secondary : Color.orange)
                            }
                            Spacer(minLength: 0)
                            if b.zipped { Pill(text: "ZIP") }
                        }
                        .padding(.vertical, 1)
                        .tag(Page.backup(b.folder))
                        .contextMenu { BackupMenuItems(backup: b) }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 320)
            .safeAreaInset(edge: .bottom) { SidebarFooter() }
        } detail: {
            Group {
                switch page {
                case .backup(let name):
                    if let b = m.backups.first(where: { $0.folder == name }) {
                        BackupView(backup: b).id(b.id)
                    } else { MacView(page: $page) }
                default: MacView(page: $page)
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .disabled(m.busy != nil)
        .overlay {
            if let b = m.busy {
                VStack(spacing: 12) { ProgressView(); Text(b).font(.callout) }
                    .padding(.horizontal, 28).padding(.vertical, 22)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 20, y: 8)
            }
        }
        .modifier(BackupDialogs(page: $page))
        .alert(item: $m.message) { msg in
            msg.coffee
                ? Alert(title: Text(msg.title), message: Text(msg.text + "\n\nPrefsafe is free. If it saved you some time, you can buy me a coffee."),
                        primaryButton: .default(Text("OK")),
                        secondaryButton: .default(Text("☕ Buy Me a Coffee"), action: openCoffee))
                : Alert(title: Text(msg.title), message: Text(msg.text), dismissButton: .default(Text("OK")))
        }
    }
}

struct PageHeader<Actions: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let actions: Actions
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 22, weight: .semibold))
                Text(subtitle).foregroundStyle(.secondary)
            }
            Spacer()
            actions
        }
        .padding(.horizontal, 28).padding(.top, 22).padding(.bottom, 14)
    }
}

// MARK: Groups and files

struct ItemRow: View {
    let item: Item
    let checked: Bool
    let toggle: () -> Void
    var location: URL? = nil   // where the file is shown in Finder (defaults to its live location)
    var body: some View {
        HStack(spacing: 8) {
            Check(state: checked ? 2 : 0, action: toggle)
            Text(item.displayPath)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1).truncationMode(.middle)
                .help(item.displayPath)
            if item.system {
                Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                    .help("System-wide: needs your administrator password")
            }
            if item.isCache { Pill(text: "cache/log") }
            Spacer()
            Text(fmtSize(item.size)).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([location ?? Core.url(item)]) }
        }
    }
}

struct AppCard: View {
    let group: AppGroup
    let installed: Bool?
    @Binding var selection: Set<String>
    @Binding var expanded: Set<String>
    var location: ((Item) -> URL)? = nil
    var open: Bool { expanded.contains(group.name) }

    var status: (String, Color)? {
        if group.name == Core.otherGroup { return nil }
        switch installed {
        case true?: return ("Installed", .green)
        case false?: return (group.items.isEmpty ? "Not installed" : "Leftovers", .secondary)
        default: return nil
        }
    }

    var body: some View {
        Card {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Check(state: checkState(group.items, selection)) { toggle(group.items, in: &selection) }
                        .disabled(group.items.isEmpty)
                    Text(group.name).font(.system(size: 14, weight: .semibold))
                    if let (t, c) = status { Pill(text: t, color: c) }
                    Spacer()
                    Text(group.items.isEmpty ? "No settings found" : "\(itemsText(group.items.count)) · \(fmtSize(total(group.items)))")
                        .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .opacity(group.items.isEmpty ? 0 : 1)
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !group.items.isEmpty else { return }
                    withAnimation(.snappy(duration: 0.22)) {
                        if open { expanded.remove(group.name) } else { expanded.insert(group.name) }
                    }
                }
                if open {
                    Divider().opacity(0.6)
                    LazyVStack(spacing: 0) {
                        ForEach(group.items) { item in
                            ItemRow(item: item, checked: selection.contains(item.id), toggle: {
                                if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
                            }, location: location?(item))
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .opacity(group.items.isEmpty ? 0.55 : 1)
    }
}

// MARK: Selection controls

struct ChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// Sticky bar above a list of app cards: what's selected, quick selections, expand/collapse.
struct SelectionBar: View {
    let items: [Item]
    @Binding var selection: Set<String>
    @Binding var expanded: Set<String>
    var installed: [String: Bool] = [:]

    var selected: [Item] { items.filter { selection.contains($0.id) } }
    func select(_ f: (Item) -> Bool) { selection = Set(items.filter(f).map(\.id)) }
    var groups: [String] { Array(Set(items.map(\.group))) }

    var body: some View {
        HStack(spacing: 6) {
            Text("\(selected.count) of \(itemsText(items.count)) selected · \(fmtSize(total(selected)))")
                .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            Button("All") { select { _ in true } }.keyboardShortcut("a", modifiers: .command).help("Select all (⌘A)")
            Button("None") { selection = [] }.keyboardShortcut("a", modifiers: [.command, .shift]).help("Select none (⇧⌘A)")
            Button("Invert") { selection = Set(items.map(\.id)).subtracting(selection) }.keyboardShortcut("i", modifiers: .command).help("Invert selection (⌘I)")
            Menu {
                Button("Settings Only (No Caches or Logs)") { select { !$0.isCache } }
                Button("Caches and Logs Only") { select(\.isCache) }
                Divider()
                Button("Photoshop, Illustrator, InDesign") { select { Core.pinned.contains($0.group) } }
                Button("Installed Apps") { select { installed[$0.group] == true } }
                Button("Leftovers of Removed Apps") { select { installed[$0.group] == false } }
                Divider()
                Button("Your Account Only") { select { !$0.system } }
                Button("System-Wide Only") { select(\.system) }
                Divider()
                Button("Deselect Caches and Logs") { selection.subtract(items.filter(\.isCache).map(\.id)) }
                Button("Deselect System-Wide Items") { selection.subtract(items.filter(\.system).map(\.id)) }
            } label: { Text("Select…") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Divider().frame(height: 16).padding(.horizontal, 2)
            Button { withAnimation(.snappy(duration: 0.22)) { expanded = Set(groups) } } label: { Image(systemName: "chevron.down.2") }
                .help("Expand all")
            Button { withAnimation(.snappy(duration: 0.22)) { expanded = [] } } label: { Image(systemName: "chevron.up.2") }
                .help("Collapse all")
        }
        .buttonStyle(ChipButtonStyle())
        .padding(.horizontal, 28).padding(.vertical, 8)
        .overlay(alignment: .bottom) { Divider().opacity(0.5) }
    }
}

// MARK: This Mac

struct MacView: View {
    @EnvironmentObject var m: Model
    @Binding var page: Page?
    @State private var confirmDelete = false
    @State private var expanded = Set<String>()

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "This Mac",
                       subtitle: m.items.isEmpty ? "Looking for Adobe settings…"
                                 : "\(m.items.count) Adobe items · \(fmtSize(total(m.items))). Pick what to keep, then back it up.") {
                Button { m.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Scan again")
                Menu {
                    Toggle("Include Caches and Logs in Backups", isOn: $m.includeCaches)
                    Divider()
                    Button("Remove Selected Items…", role: .destructive) { confirmDelete = true }
                        .disabled(m.selected.isEmpty)
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("More")
                Button(m.toBackup.isEmpty ? "Back Up" : "Back Up \(itemsText(m.toBackup.count).capitalized)") { m.backup() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(m.toBackup.isEmpty)
            }

            if m.items.isEmpty && m.busy == nil {
                ContentUnavailableView("No Adobe files found", systemImage: "checkmark.circle",
                                       description: Text("There are no Adobe settings or leftovers on this Mac."))
            } else {
                SelectionBar(items: m.items, selection: $m.selected, expanded: $expanded, installed: m.installed)
                ScrollView {
                    LazyVStack(spacing: 8) {
                        SectionLabel(text: "Apps")
                        ForEach(grouped(m.items, installed: m.installed, keepPinned: true)) { g in
                            AppCard(group: g, installed: m.installed[g.name], selection: $m.selected, expanded: $expanded)
                        }
                        if !m.notFound.isEmpty {
                            SectionLabel(text: "Never installed on this Mac")
                            Text(m.notFound.joined(separator: " · "))
                                .font(.callout).foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Text(footnote).font(.caption).foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                    }
                    .padding(.horizontal, 28).padding(.bottom, 28)
                }
            }
        }
        .confirmationDialog("Remove the selected Adobe items?", isPresented: $confirmDelete) {
            Button("Remove \(m.selectedItems.count) Items", role: .destructive) { m.delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteMessage)
        }
    }

    var footnote: String {
        var t = "Backups go to \(m.backupFolder.path.replacingOccurrences(of: Core.home.path, with: "~"))\(m.zipBackups ? " as ZIP files" : ""). "
        t += m.includeCaches ? "Caches and logs are included." : "Caches and logs are skipped (change it in Settings)."
        t += " Items with a lock are system-wide and need your administrator password."
        return t
    }

    var deleteMessage: String {
        let sel = m.selectedItems
        let user = sel.filter { !$0.system }, sys = sel.filter(\.system)
        var t = "\(itemsText(sel.count)) (\(fmtSize(total(sel)))) will be removed."
        if !user.isEmpty { t += "\n\nItems in your user account go to the Trash. You can get them back until you empty it." }
        if !sys.isEmpty { t += "\n\n\(sys.count) system-wide items need your administrator password. They're moved into a “Removed system items” entry under Backups, so you can restore them. Removing licensing items can break Adobe apps that are still installed." }
        let unsaved = user.filter { !$0.isCache && !m.backedUp.contains($0.id) }.count
        if unsaved > 0 { t += "\n\n\(unsaved) selected settings items have no backup yet. Back them up first if you want to keep them." }
        if sel.contains(where: { $0.group == Core.licensingGroup }) { t += "\n\nAfter removing Creative Cloud data, you'll need to sign in again." }
        return t + m.runningWarning
    }
}

// MARK: A backup

struct BackupView: View {
    @EnvironmentObject var m: Model
    let backup: Backup
    @State private var restoreSel = Set<String>()
    @State private var confirmRestore = false
    @State private var expanded = Set<String>()

    var folder: URL { Core.location(backup) }
    var subtitle: String {
        var t = "\(backup.title) · \(itemsText(backup.items.count)) · \(fmtSize(backup.size))"
        if let z = backup.archiveSize { t += " · ZIP \(fmtSize(z))" }
        if displayName(backup) != backup.created.formatted(date: .abbreviated, time: .shortened) {
            t = backup.created.formatted(date: .long, time: .shortened) + " · " + t
        }
        return t
    }

    var body: some View {
        let b = backup
        // Items inside a ZIP can't be shown one by one; Finder shows the ZIP instead.
        let loc: (Item) -> URL = { b.zipped ? folder : folder.appendingPathComponent("files").appendingPathComponent($0.system ? "system" : "home").appendingPathComponent($0.relPath) }
        VStack(spacing: 0) {
            PageHeader(title: displayName(b), subtitle: subtitle) {
                Menu {
                    BackupMenuItems(backup: b)
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("More")
                Button(restoreSel.isEmpty ? "Restore" : "Restore \(itemsText(restoreSel.count).capitalized)…") { confirmRestore = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(restoreSel.isEmpty)
            }
            SelectionBar(items: b.items, selection: $restoreSel, expanded: $expanded, installed: m.installed)
            ScrollView {
                LazyVStack(spacing: 8) {
                    if !b.errors.isEmpty {
                        Text("\(b.errors.count) item(s) weren't fully copied when this backup was made.")
                            .font(.caption).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    SectionLabel(text: "Copy back to this Mac")
                    ForEach(grouped(b.items, installed: m.installed)) { g in
                        AppCard(group: g, installed: m.installed[g.name], selection: $restoreSel, expanded: $expanded, location: loc)
                    }
                }
                .padding(.horizontal, 28).padding(.bottom, 28)
            }
        }
        .onAppear { restoreSel = Set(b.items.map(\.id)) }
        .confirmationDialog("Restore the selected items?", isPresented: $confirmRestore) {
            Button("Restore") { m.restore(b, b.items.filter { restoreSel.contains($0.id) }) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(restoreMessage)
        }
    }

    var restoreMessage: String {
        let sel = backup.items.filter { restoreSel.contains($0.id) }
        var t = "\(itemsText(sel.count)) will be copied back to their original location. If a newer version is there, it's moved aside first (to the Trash for your account, to a “Replaced during restore” entry for system-wide items)."
        if sel.contains(where: \.system) { t += "\n\nSystem-wide items need your administrator password. Restart your Mac afterwards so restored background services load again." }
        return t + m.runningWarning
    }
}

/// Bottom of the sidebar: where backups live, import, settings.
struct SidebarFooter: View {
    @EnvironmentObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Button { m.revealFolder() } label: {
                HStack(spacing: 6) {
                    Image(systemName: m.folderMissing ? "exclamationmark.triangle" : "folder")
                        .foregroundStyle(m.folderMissing ? Color.orange : Color.secondary)
                    Text(m.backupFolder.path.replacingOccurrences(of: Core.home.path, with: "~"))
                        .lineLimit(1).truncationMode(.head)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(m.folderMissing ? "This folder isn't there right now. Change it in Settings." : "Show the backups folder in Finder")
            HStack(spacing: 8) {
                Button { m.importWithPanel() } label: { Label("Import", systemImage: "square.and.arrow.down") }
                    .help("Import a backup (.zip or folder)")
                Spacer()
                SettingsLink { Label("Settings", systemImage: "gearshape") }
                    .help("Backup folder, ZIP, caches")
            }
            .buttonStyle(ChipButtonStyle())
            .labelStyle(.titleAndIcon)
        }
        .padding(.horizontal, 12).padding(.bottom, 12)
    }
}
