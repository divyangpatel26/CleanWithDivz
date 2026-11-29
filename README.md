# CleanWithDivz

A native macOS cleaning utility written in Swift and SwiftUI. It does five things and nothing else:

| Feature | What it does |
|---|---|
| **Smart Scan** | The dashboard: real Mac info (name, macOS version, model, chip, memory, disk capacity/used/free, last scan). One scan runs three stages — System Junk, Storage (category sizes + large files) and Applications (apps + their support data) — then shows three result cards and a cleanup recommendation. |
| **System Junk** | Finds app caches, browser caches, old temporary files, user logs, old diagnostic reports and Xcode DerivedData / simulator caches. Sortable, searchable, filterable table with checkboxes, category selection, a details inspector and a review → confirm → progress → report cleanup flow. |
| **Storage Analyzer** | Donut chart (Swift Charts) of Applications, Documents, Photos, Videos, Audio, Other Files and System Data. **Space Lens**: an interactive squarified treemap of any folder or disk, with breadcrumbs, back, search, type filter, sort, Reveal in Finder and Refresh. |
| **Large Files** | Scan one or more folders (with exclusions) for files over 100 MB / 500 MB / 1 GB / 5 GB / a custom size. Search, sort, filter by type, Quick Look preview, Open, Reveal, and Move to Trash after review. |
| **Uninstaller** | Lists apps in `/Applications` and `~/Applications` with icon, developer (from the code signature), version, size, install date and last-opened date. Finds related files in `~/Library` that can be reliably attributed to the app, lets you deselect any, then moves the app and the selected files to the Trash. |

### Menu bar dashboard

Click the ✦ icon in the menu bar to open a compact dashboard (it closes when you click elsewhere):

<img src="docs/menubar-dashboard.png" width="320" alt="Menu bar dashboard">

| Card | Source | Action |
|---|---|---|
| **Mac Health** | Rules over disk free space, kernel memory pressure, thermal state, battery condition and XProtect freshness. Hover to see the reasons. | — |
| **Protection** | Apple's built-in **XProtect** version and its last update, read from macOS. CleanWithDivz has no malware scanner of its own and doesn't claim one. | — |
| **Macintosh HD** | Volume capacity / available (same numbers as Finder) | **Free Up** opens System Junk and starts a scan; clicking the card opens Storage Analyzer |
| **Memory** | `host_statistics64` (used = app + wired + compressed, like Activity Monitor) and `kern.memorystatus_level` for pressure | **Free Up** shows the apps using the most memory, with a Quit button for each (a normal quit, never a force-quit) plus a link to Activity Monitor. RAM is never "purged". |
| **Battery** | IOKit power sources: %, charging state, time remaining or time to full. Macs without a battery show "running on power adapter". | — |
| **CPU** | `host_processor_info` load, sampled every 2 s, plus the thermal state. macOS has no supported temperature API, so temperature shows **Unavailable**. | — |
| **Wi-Fi** | `NWPathMonitor` + CoreWLAN (the network name appears only if Location Services already allows it); upload and download rates from interface byte counters | **Test Speed** runs a real test (ping, then multi-stream download and upload) against `speed.cloudflare.com`, with progress, Cancel, Retry and errors for offline or failed runs |
| **Connected Devices** | IOBluetooth connected devices. Battery levels appear when macOS publishes them in the I/O Registry (Apple keyboards, mice and trackpads); AirPods battery isn't publicly exposed, so it's hidden rather than guessed. | — |
| **Footer** | App icon → main window · **Show CleanWithDivz** → Smart Scan dashboard · ⚙ → Settings | |

Monitoring only runs while the dashboard is visible, and slow calls (Bluetooth) run off the main thread.

#### Running in the menu bar

* **At launch** only the menu bar icon appears. The main window doesn't open and there's no Dock icon. To open the window, use the dashboard or open the app again. (Settings › General › Menu Bar › *Open the main window when CleanWithDivz starts* changes this.)
* **Quit from the Dock, ⌘Q or closing the window** hides CleanWithDivz to the menu bar; it keeps running.
* **The power button in the dashboard footer** (or ⌥⌘Q) quits the app completely. Logout, restart and shutdown always quit normally.
* The Dock icon appears only while the main or Settings window is open.
* **Launch at login** is off by default; turn it on in Settings › General if you want the menu bar icon after every restart.
* If you hide the menu bar icon (Settings › General › Menu Bar), the app goes back to behaving like a normal app. The first time Bluetooth devices are read, macOS asks for Bluetooth permission.

Everything is real: sizes come from the filesystem (allocated, on-disk bytes), disk numbers from `URLResourceValues`, app data from bundle `Info.plist`s and code signatures. Nothing is simulated.

## Safety model

File safety beats everything else:

* **Nothing is ever removed automatically.** Every removal goes through the same review sheet (the full item list and total size) plus a final confirmation dialog. The destructive button can't be triggered from the keyboard.
* **Trash by default.** Large files and uninstalled apps always go to the Trash. System Junk goes to the Trash unless you turn off *Move files to Trash* in Settings. Permanent deletion then needs an extra "I understand" checkbox.
* **One gate for every removal.** `FileRemovalService` checks each path with `SafetyGuard` before touching it:
  * only paths inside your home folder, `/Applications`, `/Users/Shared`, `/Volumes/<disk>/…` or your temp folder are allowed;
  * `/System`, `/usr`, `/bin`, `/sbin`, `/Library`, `/private/var/db` and similar are refused, and so are folders such as Keychains, Mail, Messages, Photos and TCC;
  * the folders themselves (`~/Library/Caches`, `~/Documents`, `/Applications`, …) can never be removed, only items inside them;
  * `..` paths are normalized, and a symlinked parent that leads outside the allowed scope is refused;
  * items on the read-only system volume (SIP) are refused.
* **Symbolic links are never followed** while scanning, so a link can't pull outside data into a scan or a cleanup.
* **Protected caches are skipped** (HomeKit, CloudKit, iCloud, Find My, Screen Time, …). Caches of running apps are flagged and left unselected.
* **Recent files are kept:** temp items newer than 3 days and diagnostic reports newer than 7 days (both configurable).
* **Shared app data is protected.** Group containers or folders that another installed app also claims are marked *Shared* and never preselected.
* **Running apps** are asked to quit normally (never force-quit) before they're uninstalled.
* **Admin-owned apps:** if moving the bundle fails for lack of permission, the app hands it to `NSWorkspace.recycle`, which asks macOS for administrator approval the same way Finder does.
* **Unreadable items are skipped and reported.** The app never tries to get around privacy permissions.
* **No shell commands and no analytics.** The only network traffic is a speed test you start yourself. Every cleanup is logged in Settings › Cleaning › Cleanup History.

### macOS limitations (and what the app does instead)

| Limitation | What happens |
|---|---|
| TCC protects Mail, Safari, other apps' containers, etc. | The app works without Full Disk Access and counts those items as unreadable. A banner explains how to grant access in System Settings; the app never changes privacy settings itself. |
| The real size of "System Data" can't be attributed. | It is shown as *used space minus everything measured* and labeled that way. |
| The App Sandbox would block a cleaner from `~/Library`. | The app isn't sandboxed (so it isn't Mac App Store-eligible). It uses the hardened runtime and is meant for Developer ID distribution. Security-scoped bookmarks only matter in a sandbox, so plain paths are stored. |
| Apple's built-in apps live on the sealed, read-only system volume. | They are listed with a lock and can't be uninstalled. |

## Architecture

MVVM with feature modules, Swift Concurrency and dependency injection:

```
CleanWithDivz/
├── App/                    App entry, AppDelegate, AppState (DI container), ContentView
├── Core/
│   ├── Models/             Navigation, FileKind, storage/cleanup/app models, SystemInfo
│   ├── Services/           FileSystemScanner, JunkScanner, LargeFileScanner, StorageAnalysisService,
│   │                       FolderAnalyzer, AppDiscoveryService, AssociatedFilesFinder, SafetyGuard,
│   │                       FileRemovalService, CleanupHistoryStore, AppSettings, system services,
│   │                       Monitoring/ (CPU, memory, network, battery, Bluetooth, XProtect, health, speed test)
│   ├── Utilities/          ScanCounter (lock-based progress), concurrency helpers, TreemapLayout
│   └── Extensions/
├── MenuBar/                MenuBarViewModel, MenuBarDashboardView, Components/ (cards, footer)
├── Features/
│   ├── Dashboard/  SmartScan/  SystemJunk/  StorageAnalyzer/  LargeFiles/
│   ├── ApplicationUninstaller/  Settings/
├── Components/             DesignSystem, Sidebar, Cards, Charts (donut, treemap), FileLists,
│                           Buttons (animated scan button), Controls (search/filter/sort), Dialogs, States
└── Resources/              Info.plist, entitlements, asset catalog
Tests/                      XCTest unit tests (70)
```

* **Services** are plain `Sendable` value types, independent of the UI, with injectable roots, so tests run on throwaway folders.
* **View models** are `@MainActor @Observable`. Heavy work runs in detached tasks (`runDetached`), which pass cancellation through. Scanners report progress to a lock-protected `ScanCounter` that the UI polls about 10 times a second, so the main thread is never flooded and the UI stays responsive on scans of millions of files.
* **Scanning** uses `FileManager.DirectoryEnumerator` with prefetched resource keys, limited-parallel `TaskGroup`s, and per-extension type caching.

## Requirements

* macOS 14 Sonoma or later (Apple Silicon or Intel)
* Xcode 15 or later to build (developed with Xcode 27.2)
* [XcodeGen](https://github.com/yonaskolb/XcodeGen) (optional): only needed to regenerate the project from `project.yml`

## Build and run in Xcode

```bash
open CleanWithDivz.xcodeproj
```

Choose the **CleanWithDivz** scheme and press **⌘R**. Run the unit tests with **⌘U**.

From the command line:

```bash
xcodebuild -project CleanWithDivz.xcodeproj -scheme CleanWithDivz -configuration Debug build
```

```bash
xcodebuild test -project CleanWithDivz.xcodeproj -scheme CleanWithDivz
```

If you edit `project.yml`, regenerate the project with `xcodegen generate`. To redraw the app icon, run `swift scripts/make-icon.swift`.

> Tip: after the first launch, add the app under **System Settings › Privacy & Security › Full Disk Access** for complete scan results. Every new ad-hoc-signed build counts as a new app, so you'll need to grant access again (or sign with a stable identity).

## Build a distributable .app

```bash
scripts/build.sh
```

This produces a universal (arm64 + x86_64) Release build at `build/CleanWithDivz.app`, ad-hoc signed. That's fine on your own Mac; on other Macs Gatekeeper requires right-click › Open.

To make a disk image with an Applications shortcut:

```bash
scripts/package-dmg.sh
```

### Signing and notarization for other Macs

1. Use a Developer ID Application certificate:
   ```bash
   CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" DEVELOPMENT_TEAM=TEAMID scripts/build.sh
   ```
2. Package it with `scripts/package-dmg.sh`, then notarize and staple:
   ```bash
   xcrun notarytool submit build/CleanWithDivz.dmg --keychain-profile <profile> --wait
   ```
   ```bash
   xcrun stapler staple build/CleanWithDivz.dmg
   ```

You can also use **Product › Archive** in Xcode and then **Distribute App › Direct Distribution**.

## Settings

* **General:** theme (System / Light / Dark), launch at login (`SMAppService`), notifications when work finishes in the background, Full Disk Access status.
* **Scanning:** default Large Files locations, excluded folders, large-file threshold, hidden files, whether caches of running apps are selected, minimum ages for diagnostic reports and temp files.
* **Cleaning:** always confirm before cleaning, move to Trash, cleanup history (with total recovered).
* **About:** version, developer, privacy statement.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘1 – ⌘5 | Switch to a section |
| ⇧⌘R | Run Smart Scan |
| ⌘[ | Go back in Space Lens |
| ⌘, | Settings |
