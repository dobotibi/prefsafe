<p align="center"><img src="docs/img/prefsafe-icon-256.png" width="96" alt="Prefsafe"></p>

# Prefsafe

Back up and restore the settings of your Adobe apps on macOS.

Prefsafe finds every Adobe settings file on your Mac: preferences, workspaces, presets, brushes, shortcuts, plugins, licensing, background services. It works whether the apps are installed or long gone. Back them up, restore any backup to the original place, and if you want, clean up the leftovers.

<p align="center"><img src="docs/img/screenshot-this-mac.png" width="760" alt="Prefsafe: Adobe settings on this Mac, grouped by app"></p>

## Why

I am an art director. When I uninstalled my Adobe apps, their settings stayed behind, scattered across a dozen folders, some of them system-wide. I wanted to keep a copy of my setup, clean up the rest, and be able to put everything back later.

So I made a small app that finds all of it, keeps a copy, and puts it back when I need it.

## What you get

- **Everything in one list, by app.** Photoshop, Illustrator and InDesign always come first, then the apps that are installed, then the ones that only left files behind.
- **Back up in one click.** Your settings are selected by default; caches and logs are skipped unless you want them.
- **Restore anything.** Pick a backup, pick what to copy back. Newer files are moved aside first, never overwritten.
- **Manage your backups.** Choose the backup folder (an external drive or a synced folder works), save backups as ZIP, rename, export, import.
- **Clean up leftovers (optional).** Your files go to the Trash. System-wide items are kept as a backup, so nothing is lost.
- **Selection tools.** All, None, Invert (⌘A, ⇧⌘A, ⌘I), plus quick picks: settings only, installed apps, leftovers, system-wide.

<p align="center">
  <img src="docs/img/screenshot-backup.png" width="560" alt="A backup, ready to restore">
  <img src="docs/img/screenshot-settings.png" width="300" alt="Settings: backup folder, ZIP, caches">
</p>

## Requirements

- macOS 14 Sonoma or newer (Apple silicon or Intel).

## Install

1. Download `Prefsafe-x.y.z.zip` from the [releases](https://github.com/dobotibi/prefsafe/releases/latest), unzip it and drag **Prefsafe** to **Applications**.
2. Prefsafe is not signed yet. The first time macOS blocks it. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. On the first scan macOS asks whether Prefsafe may access data from other apps. Click **Allow**, otherwise the Adobe files in `~/Library/Containers` stay hidden.
4. If some items fail with "Operation not permitted", give Prefsafe **Full Disk Access** in System Settings → Privacy & Security.

## How to use

1. **This Mac:** one card per app. *Installed* means the app is in /Applications; *Leftovers* means the app is gone but its files are still here. Click a card to see single files. Files with a lock are system-wide and need your administrator password.
2. **Back Up:** copies the selected items to the backup folder (default `~/Adobe Settings Backups/<date>/`, or `<date>.zip` with ZIP on).
3. **Restore:** pick a backup in the sidebar, choose what to copy back, click **Restore**. ZIP backups are restored directly. A newer version already in place goes to the Trash, or for system items to a *Replaced during restore* backup.
4. **Manage:** right-click a backup (or use its ⋯ menu) to show it in Finder, rename it, switch it between ZIP and folder, export a copy, or delete it. **Import** (⌘O) brings in a backup from anywhere.
5. **Settings (⌘,):** backup folder, ZIP, caches and logs.
6. **Remove (⋯ menu, optional):** your items go to the Trash. System-wide items are moved into a *Removed system items* backup. Adobe background services are stopped first, and Prefsafe warns you about anything without a backup.

Quit Adobe apps before restoring or removing. Restart the Mac after changing system-wide items.

## Where it looks

Researched from Adobe's help pages, the Adobe and Apple community forums, published cleanup scripts, and a real machine.

**Your user account (`~`)**
- `Library/Preferences`, `Preferences/ByHost`, `Application Support`, `Containers`, `Group Containers` (incl. Adobe's team ID `JQ525L2MZD.*`), `Application Scripts`, `LaunchAgents`, recent-documents lists (`com.apple.sharedfilelist/…ApplicationRecentDocuments`).
- Caches and logs: `Caches`, `Logs`, `Logs/DiagnosticReports`, `Application Support/CrashReporter`, `HTTPStorages`, `WebKit`, `Cookies`, `Saved Application State`.
- Everything inside Adobe's own folders: `Preferences/Adobe`, `Application Support/Adobe` (presets, Camera Raw/Lightroom presets, CEP/UXP plugins, fonts, Media Cache), `Caches/Adobe`, `Logs/Adobe`, `Documents/Adobe` (Premiere Pro and After Effects profiles, Substance assets).
- Adobe items without "adobe" in the name: `NGL*`, `CSXS`, `CEP`, `PDApp.log`, `oobelib.log`, `ims.log`, `Sensei`, `acroNGLLog`, `distNGLLog`, `Creative Cloud …`, legacy `Allegorithmic` and `Macromedia` folders, `~/.adobe`, `Library/PhotoshopCrashes`.

**System-wide (administrator password)**
- `/Library/Application Support/Adobe` (each subfolder separately, including licensing `SLStore`/`SLCache`), `regid.1986-12.com.adobe`.
- `/Library/LaunchAgents`, `LaunchDaemons`, `PrivilegedHelperTools` (Genuine Service, CC installer helper).
- `/Library/Preferences`, `Caches`, `Logs`, `Internet Plug-Ins`, `ScriptingAdditions`, `Frameworks`, `PDF Services`, `Printers`.
- `/Users/Shared/Adobe`, `AdobeGCInfo`, `AdobeGCData`, `NGL`; installer receipts in `/private/var/db/receipts`.

**Not touched on purpose:** your documents and Lightroom catalogs (`~/Pictures/Lightroom`), the `Creative Cloud Files` folder, apps in `/Applications`, and Keychain entries. To fully sign Creative Cloud out, delete the *Adobe App Info* and *Adobe User Info* entries in Keychain Access yourself.

If an item fails with "Operation not permitted", give the app Full Disk Access (System Settings › Privacy & Security) and try again.

## Build from source

- `./build.sh` builds `Prefsafe.app`. The Command Line Tools are enough, Xcode isn't needed.
- `Tests/run.sh` runs the full cycle on a throwaway home folder and system root: scan, back up (folder and ZIP), remove, restore, rename, export, import, move the backup folder. No password is needed, and real files aren't touched.
- `./release.sh` runs the tests, builds, and packs `dist/Prefsafe-<version>.zip` for a GitHub release.
- `Icon/make_icns.sh` rebuilds the app icon from `Icon/prefsafe.svg` and `Icon/prefsafe-small.svg`.
- Code: `Sources/Core.swift` is the logic (where it looks, how items are sorted into apps), `Sources/App.swift` the app state, `Sources/Views.swift` the interface, `Sources/Manage.swift` backup management and Settings.

## Support

Prefsafe is free, and it stays free. If it saved your setup, you can buy me a coffee: **[ko-fi.com/dobotibi](https://ko-fi.com/dobotibi)**. It really helps me to keep it alive.

## License

[MIT](LICENSE) © 2026 Tibor Dobozi

Prefsafe is an independent project. It is not affiliated with, endorsed by, or sponsored by Adobe Inc. Adobe, Photoshop, Illustrator, InDesign, Acrobat, Lightroom, After Effects, Premiere Pro, Creative Cloud and other Adobe product names are trademarks of Adobe Inc.
