import Foundation
// Runs the full cycle on a throwaway home folder and a throwaway system root. Start with Tests/run.sh
let fm = FileManager.default
let H = Core.home, S = Core.systemRoot
let fakeTrash = H.appendingPathComponent(".TestTrash")
try! fm.createDirectory(at: fakeTrash, withIntermediateDirectories: true)
Core.trash = { u in try fm.moveItem(at: u, to: fakeTrash.appendingPathComponent(UUID().uuidString + "-" + u.lastPathComponent)) }
Core.appsDir = H.appendingPathComponent("Applications")
var fails = 0
func check(_ c: Bool, _ msg: String) { print((c ? "OK    " : "FAIL  ") + msg); if !c { fails += 1 } }
func write(_ root: URL, _ rel: String, _ text: String) {
    let u = root.appendingPathComponent(rel)
    try! fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! text.write(to: u, atomically: true, encoding: .utf8)
}
func read(_ root: URL, _ rel: String) -> String? { try? String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8) }

// --- user account
write(H, "Library/Preferences/com.adobe.Photoshop.plist", "ps-v1")
write(H, "Library/Preferences/Adobe Photoshop 2025 Settings/Workspaces/Mine.psw", "ws-v1")
write(H, "Library/Preferences/Adobe/PS/x.dat", "ps")
write(H, "Library/Preferences/com.Adobe.Adobe Illustrator.27.0.0.plist", "ai")
write(H, "Library/Preferences/ByHost/com.adobe.headlightscc.UUID.plist", "byhost")
write(H, "Library/Application Support/Adobe/AIRobin 30.4.0/r.txt", "robin")
write(H, "Library/Application Support/Adobe/CoreSync/c.db", "cc")
write(H, "Library/Application Support/CrashReporter/Adobe Bridge 2024_UUID.plist", "crash")
write(H, "Library/LaunchAgents/com.adobe.GC.Invoker-1.0.plist", "agent")
write(H, "Library/Logs/NGLClient_Photoshop122.0.0.log", "ngl")
write(H, "Library/Logs/PDApp.log", "pdapp")
write(H, "Library/Logs/CSXS/x.log", "csxs")
write(H, "Library/Caches/com.adobe.Photoshop/cache.bin", String(repeating: "x", count: 5000))
write(H, "Library/Group Containers/JQ525L2MZD.com.adobe.NGL/n", "ngl")
write(H, "Documents/Adobe/After Effects 2024/prefs.txt", "ae")
write(H, "Documents/Allegorithmic/Substance Painter/shelf.txt", "shelf")
write(H, ".adobe/Flash_Player/x", "flash")
// not Adobe:
write(H, "Library/Preferences/com.apple.finder.plist", "NOT ADOBE")
write(H, "Library/Logs/PANTONE/x.log", "NOT ADOBE")
write(H, "Library/Logs/zoom.us/x.log", "NOT ADOBE")
write(H, "Documents/projekt.psd", "USER FILE")
write(H, "Documents/Adobe Stock invoice.pdf", "USER FILE")
try! fm.createSymbolicLink(atPath: H.appendingPathComponent("Library/Preferences/Adobe/link").path, withDestinationPath: "PS")
try! fm.createDirectory(at: H.appendingPathComponent("Applications/Adobe Photoshop 2025/Adobe Photoshop 2025.app"), withIntermediateDirectories: true)
try! fm.createDirectory(at: H.appendingPathComponent("Applications/Adobe Illustrator 2023"), withIntermediateDirectories: true)
try! fm.createDirectory(at: H.appendingPathComponent("Applications/Adobe Lightroom Classic/BAK_Adobe Lightroom Classic.app"), withIntermediateDirectories: true)

// --- system-wide
write(S, "Library/Application Support/Adobe/SLStore/lic", "license")
write(S, "Library/Application Support/regid.1986-12.com.adobe/tag.swidtag", "swid")
write(S, "Library/LaunchDaemons/com.adobe.agsservice.plist", "daemon")
write(S, "Library/PrivilegedHelperTools/com.adobe.acc.installer.v2", "helper")
write(S, "Library/Preferences/com.adobe.PDFAdminSettings.plist", "pdfadmin")
write(S, "Library/Logs/adobegc.log", "gclog")
write(S, "Users/Shared/Adobe/Installer/x", "shared")
write(S, "private/var/db/receipts/com.adobe.pkg.Photoshop.bom", "receipt")
write(S, "Library/Preferences/com.apple.loginwindow.plist", "NOT ADOBE")
write(S, "Library/LaunchDaemons/com.docker.vmnetd.plist", "NOT ADOBE")

// 1. Scan
let items = Core.scan()
let by = Dictionary(uniqueKeysWithValues: items.map { ($0.displayPath, $0) })
let user = items.filter { !$0.system }, sys = items.filter(\.system)
check(user.count == 18, "scan: 18 user items (\(user.count))")
check(sys.count == 8, "scan: 8 system items (\(sys.count))")
for p in ["~/Library/Preferences/com.apple.finder.plist", "~/Library/Logs/PANTONE", "~/Library/Logs/zoom.us", "~/Documents/projekt.psd",
          "~/Documents/Adobe Stock invoice.pdf", "/Library/Preferences/com.apple.loginwindow.plist", "/Library/LaunchDaemons/com.docker.vmnetd.plist"] {
    check(by[p] == nil, "not listed: \(p)")
}
for p in ["~/Library/Preferences/ByHost/com.adobe.headlightscc.UUID.plist", "~/Library/LaunchAgents/com.adobe.GC.Invoker-1.0.plist",
          "~/Library/Logs/NGLClient_Photoshop122.0.0.log", "~/Library/Logs/PDApp.log", "~/Library/Logs/CSXS", "~/.adobe",
          "~/Documents/Allegorithmic", "~/Library/Application Support/CrashReporter/Adobe Bridge 2024_UUID.plist",
          "/Library/Application Support/Adobe/SLStore", "/Library/Application Support/regid.1986-12.com.adobe",
          "/Library/LaunchDaemons/com.adobe.agsservice.plist", "/Users/Shared/Adobe/Installer", "/private/var/db/receipts/com.adobe.pkg.Photoshop.bom"] {
    check(by[p] != nil, "found: \(p)")
}
check(by["~/Library/Preferences/Adobe"] == nil, "container folder itself is not an item")
let groups: [String: String] = [
    "~/Library/Preferences/Adobe/PS": "Photoshop", "~/Library/Logs/NGLClient_Photoshop122.0.0.log": "Photoshop",
    "~/Library/Application Support/Adobe/AIRobin 30.4.0": "Illustrator", "~/Library/Application Support/CrashReporter/Adobe Bridge 2024_UUID.plist": "Bridge",
    "~/Library/Application Support/Adobe/CoreSync": "Creative Cloud & licensing", "~/Library/Group Containers/JQ525L2MZD.com.adobe.NGL": "Creative Cloud & licensing",
    "~/Library/Logs/PDApp.log": "Creative Cloud & licensing", "~/Documents/Allegorithmic": "Substance 3D",
    "/Library/Application Support/Adobe/SLStore": "Creative Cloud & licensing", "/Library/LaunchDaemons/com.adobe.agsservice.plist": "Creative Cloud & licensing",
    "/Library/Preferences/com.adobe.PDFAdminSettings.plist": "Acrobat", "/private/var/db/receipts/com.adobe.pkg.Photoshop.bom": "Photoshop",
]
for (p, g) in groups { check(by[p]?.group == g, "group \(p) → \(g) (\(by[p]?.group ?? "-"))") }
check(by["~/Library/Caches/com.adobe.Photoshop"]?.isCache == true && (by["~/Library/Caches/com.adobe.Photoshop"]?.size ?? 0) >= 4096, "cache flagged and sized")
check(by["/Library/LaunchDaemons/com.adobe.agsservice.plist"]?.owner == Core.currentUser, "system item owner recorded")
check(Core.installedMap(groups: ["Photoshop", "Illustrator", "Lightroom", Core.otherGroup]) == ["Photoshop": true, "Illustrator": false, "Lightroom": false],
      "installed: PS yes (.app), AI no (empty folder), LR no (BAK_ copy)")

// 2. Back up everything except caches (user + system)
let toSave = items.filter { !$0.isCache }
let (b, r) = Core.backup(toSave)
check(b != nil && r.errors.isEmpty && r.done == toSave.count, "backup: \(toSave.count) items, no errors (\(r.done), \(r.errors))")
let saved = Core.loadBackups().first!
let bfiles = Core.backupRoot.appendingPathComponent(saved.folder).appendingPathComponent("files")
check(read(bfiles, "home/Library/Preferences/Adobe Photoshop 2025 Settings/Workspaces/Mine.psw") == "ws-v1", "user folder contents saved")
check(read(bfiles, "system/Library/LaunchDaemons/com.adobe.agsservice.plist") == "daemon", "system file saved")
check((try? fm.destinationOfSymbolicLink(atPath: bfiles.appendingPathComponent("home/Library/Preferences/Adobe/link").path)) == "PS", "symlink kept as link")

// 3. Remove everything
let d = Core.delete(items)
check(d.errors.isEmpty && d.done == items.count, "remove: \(items.count) items (\(d.done), \(d.errors))")
check(Core.scan().isEmpty, "nothing Adobe left after removal")
check(!fm.fileExists(atPath: H.appendingPathComponent("Library/Preferences/Adobe").path), "empty container folder removed")
check(read(H, "Library/Preferences/com.apple.finder.plist") == "NOT ADOBE" && read(H, "Documents/Adobe Stock invoice.pdf") == "USER FILE"
      && read(S, "Library/LaunchDaemons/com.docker.vmnetd.plist") == "NOT ADOBE", "other files untouched")
let all = Core.loadBackups()
let removed = all.first { $0.kind == "removed" }
check(all.count == 2 && removed?.items.count == sys.count, "system items moved into a “removed” entry (\(removed?.items.count ?? 0))")
check(read(Core.backupRoot.appendingPathComponent(removed!.folder).appendingPathComponent("files/system"), "Library/Application Support/Adobe/SLStore/lic") == "license", "removed system file kept intact")

// 4. Partial restore (Photoshop only), user + system, while a newer version exists
write(H, "Library/Preferences/com.adobe.Photoshop.plist", "ps-v2-newer")
write(S, "private/var/db/receipts/com.adobe.pkg.Photoshop.bom", "receipt-newer")
let ps = saved.items.filter { $0.group == "Photoshop" } + removed!.items.filter { $0.group == "Photoshop" }
let rr1 = Core.restore(saved, items: saved.items.filter { $0.group == "Photoshop" })
let rr2 = Core.restore(removed!, items: removed!.items.filter { $0.group == "Photoshop" })
check(rr1.errors.isEmpty && rr2.errors.isEmpty && rr1.done + rr2.done == ps.count, "restore: \(ps.count) Photoshop items (\(rr1.errors + rr2.errors))")
check(read(H, "Library/Preferences/com.adobe.Photoshop.plist") == "ps-v1", "backed-up user version came back")
check(read(S, "private/var/db/receipts/com.adobe.pkg.Photoshop.bom") == "receipt", "removed system file came back")
let trashed = (try? fm.contentsOfDirectory(atPath: fakeTrash.path)) ?? []
check(trashed.contains { $0.hasSuffix("com.adobe.Photoshop.plist") && read(fakeTrash, $0) == "ps-v2-newer" }, "newer user version moved to Trash")
let replaced = Core.loadBackups().first { $0.kind == "replaced" }
check(replaced?.items.map(\.relPath) == ["private/var/db/receipts/com.adobe.pkg.Photoshop.bom"]
      && read(Core.backupRoot.appendingPathComponent(replaced!.folder).appendingPathComponent("files/system"), "private/var/db/receipts/com.adobe.pkg.Photoshop.bom") == "receipt-newer",
      "newer system version kept in a “replaced” entry")
check(read(H, "Library/Preferences/com.Adobe.Adobe Illustrator.27.0.0.plist") == nil, "unselected item not restored")

// 5. Full restore
let f1 = Core.restore(saved, items: saved.items), f2 = Core.restore(removed!, items: removed!.items)
check(f1.errors.isEmpty && f2.errors.isEmpty, "full restore without errors (\(f1.errors + f2.errors))")
check(Core.scan().filter(\.system).count == sys.count, "all system items back")
check(Core.scan().filter { !$0.system && !$0.isCache }.count == user.filter { !$0.isCache }.count, "all user settings back")

// 6. Delete backups
for bk in Core.loadBackups() { try! Core.deleteBackup(bk) }
check(Core.loadBackups().isEmpty, "backups deleted")

// 7. ZIP backups and backup management
let keep = Core.scan().filter { !$0.isCache }
let (zb, zr) = Core.backup(keep, zip: true)
check(zb?.zipped == true && zr.errors.isEmpty, "zip backup made (\(zr.errors))")
check(fm.fileExists(atPath: Core.backupRoot.appendingPathComponent(zb!.folder + ".zip").path)
      && !fm.fileExists(atPath: Core.backupRoot.appendingPathComponent(zb!.folder).path), "only the .zip is left")
var z = Core.loadBackups().first { $0.zipped }
check(z?.items.count == keep.count && (z?.archiveSize ?? 0) > 0, "zip backup listed with its manifest and size")
write(H, "Library/Preferences/com.adobe.Photoshop.plist", "changed")
let zps = z!.items.filter { $0.relPath == "Library/Preferences/com.adobe.Photoshop.plist" }
check(Core.restore(z!, items: zps).errors.isEmpty && read(H, "Library/Preferences/com.adobe.Photoshop.plist") == "ps-v1", "restore from a zip")
check(Core.rename(z!, to: "  ") != nil && Core.rename(z!, to: "a/b") != nil && Core.rename(z!, to: ".x") != nil, "bad names rejected")
check(Core.rename(z!, to: "My PS [set]") == nil, "zip renamed")
z = Core.loadBackups().first { $0.zipped }
check(z?.folder == "My PS [set]" && z?.zipRoot == zb!.folder, "renamed zip still readable (root \(z?.zipRoot ?? "-"))")
write(H, "Library/Preferences/com.adobe.Photoshop.plist", "changed again")
check(Core.restore(z!, items: zps).errors.isEmpty && read(H, "Library/Preferences/com.adobe.Photoshop.plist") == "ps-v1", "restore from a renamed zip")
check(Core.expand(z!) == nil, "zip expanded to a folder")
var e = Core.loadBackups().first { $0.folder == "My PS [set]" }
check(e?.zipped == false && !fm.fileExists(atPath: Core.backupRoot.appendingPathComponent("My PS [set].zip").path), "folder backup replaces the zip")
check(Core.compress(e!) == nil, "folder compressed again")
e = Core.loadBackups().first { $0.folder == "My PS [set]" }
check(e?.zipped == true && e?.zipRoot == "My PS [set]", "zip root follows the folder name")
let exportDir = H.appendingPathComponent("Export"); try! fm.createDirectory(at: exportDir, withIntermediateDirectories: true)
if case .success(let ex) = Core.export(e!, to: exportDir) {
    check(Core.readBackup(ex)?.items.count == keep.count, "exported copy is a valid backup")
    let before = Core.loadBackups().count
    if case .success(let imp) = Core.importBackup(ex) {
        check(imp.folder == "My PS [set] 2" && Core.loadBackups().count == before + 1, "import adds a copy under a free name (\(imp.folder))")
    } else { check(false, "import") }
} else { check(false, "export") }
let notBackup = H.appendingPathComponent("Export/random"); try! fm.createDirectory(at: notBackup, withIntermediateDirectories: true)
if case .failure = Core.importBackup(notBackup) { check(true, "non-backup folder refused") } else { check(false, "non-backup folder refused") }
let count = Core.loadBackups().count
let newRoot = H.appendingPathComponent("Elsewhere/Backups")
check(Core.moveBackups(to: newRoot).isEmpty, "backups moved to a new folder")
check(Core.loadBackups().isEmpty, "old folder empty")
Core.backupRoot = newRoot
check(Core.loadBackups().count == count, "all backups found in the new folder (\(Core.loadBackups().count)/\(count))")
for bk in Core.loadBackups() { try! Core.deleteBackup(bk) }

print(fails == 0 ? "\nALL TESTS PASSED" : "\n\(fails) FAILED"); exit(fails == 0 ? 0 : 1)
