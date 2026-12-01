import Foundation

/// One Adobe-related file or folder, either in the user's home folder or system-wide.
struct Item: Identifiable, Hashable, Codable {
    var id: String { displayPath }
    let relPath: String      // relative to the home folder (user) or to "/" (system)
    let system: Bool         // system-wide item: needs administrator rights to change
    let group: String        // app, e.g. "Photoshop"
    let isCache: Bool        // cache / log / crash report / web storage
    var size: Int64
    var owner: String?       // "uid:gid" of system items, re-applied on restore
    var name: String { (relPath as NSString).lastPathComponent }
    var displayPath: String { (system ? "/" : "~/") + relPath }
}

/// A backup: <backups folder>/<name>/manifest.json + files/home/... + files/system/...
/// or the same folder packed into <backups folder>/<name>.zip.
struct Backup: Identifiable, Codable {
    var id: String { folder + (zipped ? ".zip" : "") }
    var folder: String = ""          // name on disk, without ".zip"
    var zipped = false
    var zipRoot = ""                 // folder inside the zip (may differ from the zip's name after a rename)
    var archiveSize: Int64?          // size of the .zip file
    let created: Date
    let items: [Item]
    var errors: [String]
    var kind: String?        // nil/"backup", "removed" (system items moved here on delete), "replaced" (overwritten on restore)
    var size: Int64 { items.reduce(0) { $0 + $1.size } }
    var title: String {
        switch kind {
        case "removed": return "Removed system items"
        case "replaced": return "Replaced during restore"
        default: return "Backup"
        }
    }
    enum CodingKeys: String, CodingKey { case created, items, errors, kind }
}

struct Problem: Error { let message: String; init(_ m: String) { message = m } }

struct OpResult { var done = 0; var errors: [String] = []; var cancelled = false }

enum Core {
    static let fm = FileManager.default
    static let env = ProcessInfo.processInfo.environment

    /// Test overrides: ADOBE_SBT_HOME and ADOBE_SBT_SYSTEM_ROOT (then nothing needs admin rights).
    static var home: URL = URL(fileURLWithPath: env["ADOBE_SBT_HOME"] ?? fm.homeDirectoryForCurrentUser.path, isDirectory: true)
    static var systemRoot: URL = URL(fileURLWithPath: env["ADOBE_SBT_SYSTEM_ROOT"] ?? "/", isDirectory: true)
    static var testMode: Bool { env["ADOBE_SBT_SYSTEM_ROOT"] != nil }
    static var defaultBackupRoot: URL { home.appendingPathComponent("Adobe Settings Backups", isDirectory: true) }
    /// Where backups live; the app sets it from its settings.
    static var backupRoot: URL = defaultBackupRoot
    static var appsDir = URL(fileURLWithPath: "/Applications")
    static var trash: (URL) throws -> Void = { try fm.trashItem(at: $0, resultingItemURL: nil) }

    static func base(_ system: Bool) -> URL { system ? systemRoot : home }
    static func url(_ i: Item) -> URL { base(i.system).appendingPathComponent(i.relPath) }

    // MARK: Where to look

    /// Every child of these folders whose name looks Adobe-related is an item. (folder, is cache)
    static let userLoose: [(String, Bool)] = [
        ("Library/Preferences", false),
        ("Library/Preferences/ByHost", false),
        ("Library/Application Support", false),
        ("Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments", false),
        ("Library/Containers", false),
        ("Library/Group Containers", false),
        ("Library/Application Scripts", false),
        ("Library/LaunchAgents", false),
        ("Library/Saved Application State", true),
        ("Library/Caches", true),
        ("Library/Logs", true),
        ("Library/Logs/DiagnosticReports", true),
        ("Library/Application Support/CrashReporter", true),
        ("Library/HTTPStorages", true),
        ("Library/WebKit", true),
        ("Library/Cookies", true),
    ]
    /// Adobe's own folders: every child is a separate item.
    static let userContainers: [(String, Bool)] = [
        ("Library/Preferences/Adobe", false),
        ("Library/Application Support/Adobe", false),
        ("Library/Caches/Adobe", true),
        ("Library/Logs/Adobe", true),
        ("Documents/Adobe", false),
    ]
    /// Single known paths (checked only if they exist).
    static let userFixed: [(String, Bool)] = [
        (".adobe", false),                      // Flash / AIR runtime data
        ("Documents/Allegorithmic", false),     // legacy Substance shelf
        ("Library/PhotoshopCrashes", true),
    ]
    static let systemLoose: [(String, Bool)] = [
        ("Library/Preferences", false),
        ("Library/LaunchAgents", false),
        ("Library/LaunchDaemons", false),
        ("Library/PrivilegedHelperTools", false),
        ("Library/Application Support", false),
        ("Library/Internet Plug-Ins", false),
        ("Library/ScriptingAdditions", false),
        ("Library/Frameworks", false),
        ("Library/PDF Services", false),
        ("Library/Printers", false),
        ("Library/Caches", true),
        ("Library/Logs", true),
        ("Users/Shared", false),
        ("Users/Shared/Library/Application Support", false),
        ("private/var/db/receipts", true),      // installer receipts
    ]
    static let systemContainers: [(String, Bool)] = [
        ("Library/Application Support/Adobe", false),
        ("Library/Logs/Adobe", true),
        ("Users/Shared/Adobe", false),
    ]

    /// Adobe items whose names don't contain "adobe" (found in forums and on real machines).
    static let extraPrefixes = ["nglclient_", "acrongl", "acrosyncngl", "distngllog", "pdapp", "oobelib", "allegorithmic",
                                "com.allegorithmic", "macromedia", "jq525l2mzd.", "creative cloud", "creativecloud"]
    static let extraExact: Set<String> = ["csxs", "cep", "ngl", "ims.log", "sensei", "acc.log"]

    static func looksAdobe(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("adobe") || extraExact.contains(n) || extraPrefixes.contains { n.hasPrefix($0) }
    }

    // MARK: Scan

    static func scan() -> [Item] {
        scan(system: false, userLoose, userContainers, userFixed) + scan(system: true, systemLoose, systemContainers, [])
    }

    static func scan(system: Bool, _ loose: [(String, Bool)], _ containers: [(String, Bool)], _ fixed: [(String, Bool)]) -> [Item] {
        var out: [Item] = []
        var seen = Set<String>()
        let containerPaths = Set(containers.map { $0.0 })
        func add(_ rel: String, _ cache: Bool) {
            guard !containerPaths.contains(rel), seen.insert(rel).inserted else { return }
            out.append(make(rel, cache, system))
        }
        for (dir, cache) in loose {
            for name in children(dir, system) where looksAdobe(name) { add(dir + "/" + name, cache) }
        }
        for (dir, cache) in containers {
            for name in children(dir, system) { add(dir + "/" + name, cache) }
        }
        for (rel, cache) in fixed where exists(base(system).appendingPathComponent(rel)) { add(rel, cache) }
        return out.sorted { $0.relPath.localizedStandardCompare($1.relPath) == .orderedAscending }
    }

    static func children(_ rel: String, _ system: Bool) -> [String] {
        let names = (try? fm.contentsOfDirectory(atPath: base(system).appendingPathComponent(rel).path)) ?? []
        return names.filter { $0 != ".DS_Store" && $0 != ".localized" }
    }

    static func make(_ rel: String, _ cache: Bool, _ system: Bool) -> Item {
        let u = base(system).appendingPathComponent(rel)
        var owner: String?
        if system, let a = try? fm.attributesOfItem(atPath: u.path),
           let uid = a[.ownerAccountID] as? NSNumber, let gid = a[.groupOwnerAccountID] as? NSNumber {
            owner = "\(uid):\(gid)"
        }
        return Item(relPath: rel, system: system, group: group(for: (rel as NSString).lastPathComponent),
                    isCache: cache, size: size(of: u), owner: owner)
    }

    /// Keywords matched in the lowercased name, in order; "=" means exact match.
    static let rules: [(String, [String])] = [
        ("Photoshop", ["photoshop", "save for web", "=ps"]),
        ("Illustrator", ["illustrator", "airobin"]),
        ("InDesign", ["indesign", "incopy", "idquicklook"]),
        ("After Effects", ["aftereffects", "after effects"]),
        ("Premiere Pro", ["premiere"]),
        ("Media Encoder", ["media encoder", "ame.application", "amecommand", "adobe.ame"]),
        ("Lightroom", ["lightroom"]),
        ("Camera Raw", ["camera raw", "cameraraw", "lenscorrection"]),
        ("Bridge", ["bridge"]),
        ("Acrobat", ["acrobat", "distiller", "reader", "armdc", "armmigration", "acrocef", "adobe pdf", "synchronizer.dc",
                     "macpdfm", "acrongl", "acrosyncngl", "distngllog", "pdfadminsettings", "adobepdfviewer"]),
        ("XD", ["adobe.xd", "adobexd", "adobe xd"]),
        ("Substance 3D", ["substance", "stager", "allegorithmic"]),
        ("Character Animator", ["character animator", "characteranimator"]),
        ("Animate", ["animate"]),
        ("Audition", ["audition"]),
        ("Dreamweaver", ["dreamweaver"]),
        ("Fresco", ["fresco"]),
        ("Dimension", ["dimension"]),
        ("Creative Cloud & licensing", ["adobe.acc", "accmac", "adobe.ccd", "coresync", "oobe", "adobe.ngl", "creativecloud",
                            "creative cloud", "acplocal", "ccxprocess", "cc.install", "ipcbroker", "hub-app", "growthsdk",
                            "hexhelper", "desktopservice", "explinder", "jq525l2mzd", "logtransport", "headlights",
                            "dunamis", "sonar", "resourcesynchronizer", "nglclient_", "pdapp", "oobelib", "genuine",
                            "adobegc", "agsservice", "gc.invoker", "regid.1986-12", "applicationmanager", "adobe pcd",
                            "desktop common", "=ngl", "=ims.log", "=sensei", "=acc.log", "=pmp", "=upi", "=gude", "=slstore",
                            "=slstore_v1", "=slcache", "=caps", "=pcf", "=adcrefs", "=installers", "=uninstall"]),
    ]
    static let otherGroup = "Shared & other Adobe"
    static let licensingGroup = "Creative Cloud & licensing"
    /// Always listed first, in this order, even when nothing is found for them.
    static let pinned = ["Photoshop", "Illustrator", "InDesign"]
    /// The individual apps (not Creative Cloud, not the catch-all group).
    static var appGroups: [String] { rules.map(\.0).filter { $0 != licensingGroup } }

    static func group(for name: String) -> String {
        let n = name.lowercased()
        for (g, keys) in rules {
            for k in keys where k.hasPrefix("=") ? n == String(k.dropFirst()) : n.contains(k) { return g }
        }
        return otherGroup
    }

    /// Is the app still installed? Looks for a real .app bundle in /Applications (uninstallers often
    /// leave empty folders or BAK_ copies behind). nil = can't tell.
    static func installedMap(groups: [String]) -> [String: Bool] {
        var apps: [String] = []
        for top in (try? fm.contentsOfDirectory(atPath: appsDir.path)) ?? [] where top.lowercased().contains("adobe") {
            let inner = (try? fm.contentsOfDirectory(atPath: appsDir.appendingPathComponent(top).path)) ?? []
            let bundles = top.hasSuffix(".app") ? [top] : inner.filter { $0.hasSuffix(".app") }.map { top + "/" + $0 }
            apps += bundles.filter { !($0 as NSString).lastPathComponent.hasPrefix("BAK_") }.map { $0.lowercased() }
        }
        var map: [String: Bool] = [:]
        for g in groups where g != otherGroup && g != "Camera Raw" {
            let term = g == "Creative Cloud & licensing" ? "creative cloud" : g.lowercased()
            map[g] = apps.contains { $0.contains(term) }
        }
        return map
    }

    static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let v = try? url.resourceValues(forKeys: keys) else { return 0 }
        if v.isSymbolicLink == true { return 0 }
        if v.isDirectory != true { return Int64(v.totalFileAllocatedSize ?? 0) }
        var total: Int64 = 0
        if let e = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) {
            for case let f as URL in e {
                total += Int64((try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }

    static func exists(_ url: URL) -> Bool {
        (try? url.checkResourceIsReachable()) == true || (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    // MARK: Back up

    static func backup(_ items: [Item], zip: Bool = false) -> (Backup?, OpResult) {
        var r = OpResult()
        guard let dir = newBackupDir(&r) else { return (nil, r) }
        let files = dir.appendingPathComponent("files")
        var saved: [Item] = []

        for item in items where !item.system {
            let dst = files.appendingPathComponent("home").appendingPathComponent(item.relPath)
            try? fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let err = ditto(url(item), dst) { r.errors.append("\(item.displayPath): \(err)") }
            if exists(dst) { saved.append(item); r.done += 1 }
        }

        let sys = items.filter(\.system)
        if !sys.isEmpty {
            let sysFiles = files.appendingPathComponent("system")
            var s = Script()
            for item in sys {
                let dst = sysFiles.appendingPathComponent(item.relPath)
                s.run(item, "mkdir -p \(q(dst.deletingLastPathComponent().path)) && /usr/bin/ditto \(q(url(item).path)) \(q(dst.path))")
            }
            s.ownBy(currentUser, sysFiles)
            let out = s.execute(admin: true)
            r.cancelled = out.cancelled
            r.errors += out.errors
            for item in sys where exists(sysFiles.appendingPathComponent(item.relPath)) { saved.append(item); r.done += 1 }
        }

        if saved.isEmpty { try? fm.removeItem(at: dir); return (nil, r) }
        var b = Backup(folder: dir.lastPathComponent, created: Date(), items: saved, errors: r.errors, kind: nil)
        writeManifest(b, dir, &r)
        if zip {
            if let err = compress(b) { r.errors.append("Couldn't make the ZIP, the backup stays a folder: \(err)") }
            else { b.zipped = true; b.zipRoot = b.folder }
        }
        return (b, r)
    }

    // MARK: Delete

    /// User items go to the Trash. System items are moved into a "Removed system items" entry
    /// in the backups folder, so they can be restored from the app.
    static func delete(_ items: [Item]) -> OpResult {
        var r = OpResult()
        for item in items where !item.system {
            let u = url(item)
            guard exists(u) else { continue }
            if item.relPath.hasPrefix("Library/LaunchAgents/") && !testMode {
                shell("/bin/launchctl", ["bootout", "gui/\(getuid())", u.path])
            }
            do { try trash(u); r.done += 1 } catch { r.errors.append("\(item.displayPath): \(error.localizedDescription)") }
        }
        // remove Adobe container folders that are now empty (e.g. ~/Library/Preferences/Adobe)
        for (dir, _) in userContainers {
            let u = home.appendingPathComponent(dir)
            if exists(u) && children(dir, false).isEmpty { try? trash(u) }
        }

        let sys = items.filter { $0.system && exists(url($0)) }
        if !sys.isEmpty {
            let (moved, out) = moveSystemItems(sys, kind: "removed")
            r.done += moved; r.errors += out.errors; r.cancelled = out.cancelled
        }
        flushPrefs()
        return r
    }

    // MARK: Restore

    static func restore(_ backup: Backup, items: [Item]) -> OpResult {
        var r = OpResult()
        guard let opened = openFiles(backup, &r) else { return r }
        let files = opened.0
        defer { opened.1() }

        for item in items where !item.system {
            let src = files.appendingPathComponent("home").appendingPathComponent(item.relPath)
            let dst = url(item)
            guard exists(src) else { r.errors.append("\(item.displayPath): missing from the backup"); continue }
            if exists(dst) {
                do { try trash(dst) } catch { r.errors.append("\(item.displayPath): couldn't move the current version aside (\(error.localizedDescription))"); continue }
            }
            try? fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let err = ditto(src, dst) { r.errors.append("\(item.displayPath): \(err)") } else { r.done += 1 }
        }

        let sys = items.filter(\.system)
        if !sys.isEmpty {
            // Current system versions are kept in a "Replaced during restore" entry.
            let present = sys.filter { exists(url($0)) }
            var replaced: URL?
            var s = Script()
            if !present.isEmpty, let dir = newBackupDir(&r, suffix: " replaced") {
                replaced = dir
                let rfiles = dir.appendingPathComponent("files/system")
                for item in present {
                    let d = rfiles.appendingPathComponent(item.relPath)
                    s.run(item, "mkdir -p \(q(d.deletingLastPathComponent().path)) && mv \(q(url(item).path)) \(q(d.path))", tag: "MOVED")
                }
            }
            for item in sys {
                let src = files.appendingPathComponent("system").appendingPathComponent(item.relPath)
                guard exists(src) else { r.errors.append("\(item.displayPath): missing from the backup"); continue }
                let dst = url(item)
                var cmd = "mkdir -p \(q(dst.deletingLastPathComponent().path)) && /usr/bin/ditto \(q(src.path)) \(q(dst.path))"
                if let o = item.owner { cmd += " && { [ \"$(id -u)\" != 0 ] || chown -R \(o) \(q(dst.path)); }" }
                s.run(item, cmd, tag: "DONE")
            }
            s.ownBy(currentUser, (replaced ?? backupRoot.appendingPathComponent(".none")).appendingPathComponent("files/system"))
            let out = s.execute(admin: true)
            r.cancelled = out.cancelled
            r.errors += out.errors
            r.done += out.tagged["DONE"]?.count ?? 0
            if let dir = replaced {
                let moved = present.filter { out.tagged["MOVED"]?.contains($0.displayPath) == true }
                if moved.isEmpty { try? fm.removeItem(at: dir) }
                else { writeManifest(Backup(folder: dir.lastPathComponent, created: Date(), items: moved, errors: [], kind: "replaced"), dir, &r) }
            }
        }
        flushPrefs()
        return r
    }

    // MARK: Backups list

    static func loadBackups() -> [Backup] {
        let entries = (try? fm.contentsOfDirectory(at: backupRoot, includingPropertiesForKeys: nil)) ?? []
        return entries.compactMap(readBackup).sorted { $0.created > $1.created }
    }

    /// Reads a backup folder or .zip; nil if it isn't one.
    static func readBackup(_ u: URL) -> Backup? {
        if u.pathExtension.lowercased() == "zip" {
            guard let root = zipManifestRoot(u) else { return nil }
            let (code, out) = shellData("/usr/bin/unzip", ["-p", u.path, unzipPattern(root + "/manifest.json")])
            guard code == 0, var b = try? decoder.decode(Backup.self, from: out) else { return nil }
            b.folder = u.deletingPathExtension().lastPathComponent
            b.zipped = true; b.zipRoot = root
            b.archiveSize = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
            return b
        }
        guard let data = try? Data(contentsOf: u.appendingPathComponent("manifest.json")),
              var b = try? decoder.decode(Backup.self, from: data) else { return nil }
        b.folder = u.lastPathComponent
        return b
    }

    /// The top-level folder of a backup zip that holds manifest.json.
    static func zipManifestRoot(_ zip: URL) -> String? {
        let (code, out) = shellData("/usr/bin/unzip", ["-Z1", zip.path])
        guard code == 0, let list = String(data: out, encoding: .utf8) else { return nil }
        for line in list.split(separator: "\n") {
            let parts = line.split(separator: "/", omittingEmptySubsequences: false)
            if parts.count == 2 && parts[1] == "manifest.json" { return String(parts[0]) }
        }
        return nil
    }

    /// unzip treats [ ] * ? as wildcards.
    static func unzipPattern(_ s: String) -> String {
        var o = ""; for c in s { if "[]*?".contains(c) { o.append("\\") }; o.append(c) }; return o
    }

    static func location(_ b: Backup) -> URL { backupRoot.appendingPathComponent(b.zipped ? b.folder + ".zip" : b.folder) }

    /// The backup's files/ folder; a zip is unpacked to a temporary folder that cleanup() removes.
    static func openFiles(_ b: Backup, _ r: inout OpResult) -> (URL, () -> Void)? {
        guard b.zipped else { return (location(b).appendingPathComponent("files"), {}) }
        let tmp = fm.temporaryDirectory.appendingPathComponent("Prefsafe-" + UUID().uuidString)
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        let (code, out) = shell("/usr/bin/ditto", ["-x", "-k", location(b).path, tmp.path])
        guard code == 0 else { try? fm.removeItem(at: tmp); r.errors.append("Couldn't open the ZIP: \(out)"); return nil }
        return (tmp.appendingPathComponent(b.zipRoot).appendingPathComponent("files"), { try? fm.removeItem(at: tmp) })
    }

    static func deleteBackup(_ b: Backup) throws {
        try trash(location(b))
    }

    // MARK: Managing backups

    /// Packs a backup folder into <name>.zip next to it, then removes the folder. Returns an error message.
    static func compress(_ b: Backup) -> String? {
        guard !b.zipped else { return nil }
        let dir = location(b), zip = backupRoot.appendingPathComponent(b.folder + ".zip")
        if exists(zip) { return "\(zip.lastPathComponent) already exists" }
        let (code, out) = shell("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", dir.path, zip.path])
        guard code == 0, zipManifestRoot(zip) == b.folder else { try? fm.removeItem(at: zip); return out.isEmpty ? "zip failed (\(code))" : out }
        do { try fm.removeItem(at: dir) } catch { return error.localizedDescription }
        return nil
    }

    /// Unpacks <name>.zip into a <name> folder, then removes the zip. Returns an error message.
    static func expand(_ b: Backup) -> String? {
        guard b.zipped else { return nil }
        let zip = location(b), dir = backupRoot.appendingPathComponent(b.folder)
        if exists(dir) { return "A folder named “\(b.folder)” already exists" }
        let tmp = backupRoot.appendingPathComponent(".unzip-" + UUID().uuidString)
        defer { try? fm.removeItem(at: tmp) }
        let (code, out) = shell("/usr/bin/ditto", ["-x", "-k", zip.path, tmp.path])
        guard code == 0 else { return out.isEmpty ? "unzip failed (\(code))" : out }
        do { try fm.moveItem(at: tmp.appendingPathComponent(b.zipRoot), to: dir); try fm.removeItem(at: zip) }
        catch { return error.localizedDescription }
        return nil
    }

    /// Checks a name the user typed for a backup; returns an error message.
    static func checkName(_ name: String) -> String? {
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { return "The name can't be empty." }
        if n.hasPrefix(".") || n.contains("/") || n.contains(":") { return "The name can't start with a dot or contain / or :." }
        return nil
    }

    static func rename(_ b: Backup, to name: String) -> String? {
        if let e = checkName(name) { return e }
        let n = name.trimmingCharacters(in: .whitespaces)
        let dst = backupRoot.appendingPathComponent(b.zipped ? n + ".zip" : n)
        if dst.lastPathComponent == location(b).lastPathComponent { return nil }
        if exists(dst) { return "Something named “\(dst.lastPathComponent)” is already in the backups folder." }
        do { try fm.moveItem(at: location(b), to: dst) } catch { return error.localizedDescription }
        return nil
    }

    /// Saves a copy of a backup into `dir` as a .zip; returns the new file or an error message.
    static func export(_ b: Backup, to dir: URL) -> Result<URL, Problem> {
        let dst = uniqueURL(dir, b.folder, ext: "zip")
        let (code, out) = b.zipped ? shell("/usr/bin/ditto", [location(b).path, dst.path])
                                   : shell("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", location(b).path, dst.path])
        return code == 0 ? .success(dst) : .failure(Problem(out.isEmpty ? "copy failed (\(code))" : out))
    }

    /// Copies a backup (a .zip or a folder with manifest.json) into the backups folder.
    static func importBackup(_ src: URL) -> Result<Backup, Problem> {
        guard readBackup(src) != nil else { return .failure(Problem("“\(src.lastPathComponent)” isn't a Prefsafe backup (no manifest.json).")) }
        let isZip = src.pathExtension.lowercased() == "zip"
        let base = isZip ? src.deletingPathExtension().lastPathComponent : src.lastPathComponent
        try? fm.createDirectory(at: backupRoot, withIntermediateDirectories: true)
        let dst = uniqueURL(backupRoot, base, ext: isZip ? "zip" : nil)
        let (code, out) = shell("/usr/bin/ditto", [src.path, dst.path])
        guard code == 0, let b = readBackup(dst) else { return .failure(Problem(out.isEmpty ? "copy failed (\(code))" : out)) }
        return .success(b)
    }

    /// Moves every backup from the current backups folder into `newRoot`; returns problems.
    static func moveBackups(to newRoot: URL) -> [String] {
        var errors: [String] = []
        do { try fm.createDirectory(at: newRoot, withIntermediateDirectories: true) } catch { return [error.localizedDescription] }
        for b in loadBackups() {
            let src = location(b)
            let dst = uniqueURL(newRoot, b.folder, ext: b.zipped ? "zip" : nil)
            do { try fm.moveItem(at: src, to: dst) } catch { errors.append("\(src.lastPathComponent): \(error.localizedDescription)") }
        }
        return errors
    }

    static func uniqueURL(_ dir: URL, _ base: String, ext: String?) -> URL {
        func make(_ n: String) -> URL { ext.map { dir.appendingPathComponent(n + "." + $0) } ?? dir.appendingPathComponent(n) }
        var u = make(base), i = 2
        while exists(u) { u = make("\(base) \(i)"); i += 1 }
        return u
    }

    // MARK: Helpers

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
    static var currentUser: String { "\(getuid()):\(getgid())" }

    static func newBackupDir(_ r: inout OpResult, suffix: String = "") -> URL? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        var dir = backupRoot.appendingPathComponent(f.string(from: Date()) + suffix, isDirectory: true)
        var n = 2
        while exists(dir) { dir = backupRoot.appendingPathComponent(f.string(from: Date()) + suffix + " \(n)"); n += 1 }
        do { try fm.createDirectory(at: dir.appendingPathComponent("files"), withIntermediateDirectories: true); return dir }
        catch { r.errors.append("Couldn't create the backup folder: \(error.localizedDescription)"); return nil }
    }

    static func writeManifest(_ b: Backup, _ dir: URL, _ r: inout OpResult) {
        do { try encoder.encode(b).write(to: dir.appendingPathComponent("manifest.json")) }
        catch { r.errors.append("Couldn't write manifest.json: \(error.localizedDescription)") }
    }

    /// Moves system items into a new backup entry (with admin rights) and writes its manifest.
    static func moveSystemItems(_ items: [Item], kind: String) -> (Int, OpResult) {
        var r = OpResult()
        guard let dir = newBackupDir(&r, suffix: " " + kind) else { return (0, r) }
        let sysFiles = dir.appendingPathComponent("files/system")
        var s = Script()
        for item in items {
            let src = url(item)
            let dst = sysFiles.appendingPathComponent(item.relPath)
            if !testMode {
                if item.relPath.hasPrefix("Library/LaunchDaemons/") { s.raw("/bin/launchctl bootout system \(q(src.path)) 2>/dev/null") }
                if item.relPath.hasPrefix("Library/LaunchAgents/") { s.raw("/bin/launchctl bootout gui/\(getuid()) \(q(src.path)) 2>/dev/null") }
            }
            s.run(item, "mkdir -p \(q(dst.deletingLastPathComponent().path)) && mv \(q(src.path)) \(q(dst.path))", tag: "MOVED")
        }
        s.ownBy(currentUser, sysFiles)
        let out = s.execute(admin: true)
        r.cancelled = out.cancelled
        r.errors += out.errors
        let moved = items.filter { out.tagged["MOVED"]?.contains($0.displayPath) == true }
        if moved.isEmpty { try? fm.removeItem(at: dir); return (0, r) }
        writeManifest(Backup(folder: dir.lastPathComponent, created: Date(), items: moved, errors: r.errors, kind: kind), dir, &r)
        return (moved.count, r)
    }

    /// Copies with all metadata; returns an error message on failure. Symlinks are copied as links.
    static func ditto(_ src: URL, _ dst: URL) -> String? {
        if let target = try? fm.destinationOfSymbolicLink(atPath: src.path) {
            do { try fm.createSymbolicLink(atPath: dst.path, withDestinationPath: target); return nil }
            catch { return error.localizedDescription }
        }
        let (status, out) = shell("/usr/bin/ditto", [src.path, dst.path])
        return status == 0 ? nil : (out.isEmpty ? "copy failed (\(status))" : out)
    }

    @discardableResult
    static func shell(_ exe: String, _ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let pipe = Pipe()
        p.standardError = pipe
        p.standardOutput = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }

    static func shellData(_ exe: String, _ args: [String]) -> (Int32, Data) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, Data()) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, data)
    }

    /// macOS caches .plist preferences in memory; restarting cfprefsd makes it re-read the files.
    static func flushPrefs() {
        guard !testMode else { return }
        shell("/usr/bin/killall", ["cfprefsd"])
    }

    static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// A shell script run once, with administrator rights when needed, so the password is asked only once.
    struct Script {
        var lines = ["#!/bin/bash"]
        mutating func raw(_ l: String) { lines.append(l) }
        mutating func run(_ item: Item, _ cmd: String, tag: String? = nil) {
            let ok = tag.map { "; echo \(q("\($0)|" + item.displayPath))" } ?? ""
            lines.append("if out=$( { \(cmd); } 2>&1 ); then :\(ok); else echo \(q("ERR|" + item.displayPath + "|"))\"$out\" | tr '\\n' ' '; echo; fi")
        }
        mutating func ownBy(_ owner: String, _ dir: URL) {
            lines.append("[ \"$(id -u)\" = 0 ] && [ -e \(q(dir.path)) ] && chown -R \(owner) \(q(dir.path))")
            if !Core.testMode { lines.append("/usr/bin/killall cfprefsd 2>/dev/null") }
            lines.append("exit 0")
        }

        struct Output { var errors: [String] = []; var tagged: [String: Set<String>] = [:]; var cancelled = false }

        func execute(admin: Bool) -> Output {
            var o = Output()
            let file = Core.fm.temporaryDirectory.appendingPathComponent("adobe-sbt-\(UUID().uuidString).sh")
            do { try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8) }
            catch { o.errors.append("Couldn't prepare the script: \(error.localizedDescription)"); return o }
            defer { try? Core.fm.removeItem(at: file) }

            let status: Int32, text: String
            if admin && !Core.testMode {
                let cmd = "/bin/bash " + Core.q(file.path)
                let esc = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                (status, text) = Core.shell("/usr/bin/osascript", ["-e", "do shell script \"\(esc)\" with administrator privileges"])
            } else {
                (status, text) = Core.shell("/bin/bash", [file.path])
            }
            if status != 0 {
                if text.contains("-128") || text.localizedCaseInsensitiveContains("cancel") { o.cancelled = true; o.errors.append("Cancelled: the administrator password wasn't entered.") }
                else { o.errors.append("System step failed: \(text)") }
                return o
            }
            for line in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
                let parts = line.split(separator: "|", maxSplits: 2).map(String.init)
                guard parts.count >= 2 else { continue }
                if parts[0] == "ERR" { o.errors.append("\(parts[1]): \(parts.count > 2 ? parts[2].trimmingCharacters(in: .whitespaces) : "failed")") }
                else { o.tagged[parts[0], default: []].insert(parts[1]) }
            }
            return o
        }
    }
}
