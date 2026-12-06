// Shwe Mount — tiny menu bar NTFS read/write mounter (Apple Silicon, macOS 13+)
// Build: ./build.sh     (single file, AppKit only, no dependencies)

import AppKit
import ServiceManagement

struct Vol {
    let id, name, size, mountPoint, state, backend: String   // state: rw | ro | off
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var item: NSStatusItem!
    var menu: NSMenu!
    var vols: [Vol] = []
    var busy = Set<String>()
    var autoFailed = Set<String>()   // never loop on a drive that refused to mount
    let font = NSFont.systemFont(ofSize: 15)            // larger, easy-to-read text
    let small = NSFont.systemFont(ofSize: 12.5)
    let q = DispatchQueue(label: "shwe.mount")
    var autoMount: Bool {
        get { UserDefaults.standard.object(forKey: "auto") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "auto") }
    }
    lazy var script: String = Bundle.main.path(forResource: "shwemount", ofType: nil) ?? "/opt/homebrew/bin/shwemount"

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu = NSMenu()
        setIcon(false)
        menu.delegate = self
        item.menu = menu
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(volChanged(_:)), name: NSWorkspace.didMountNotification, object: nil)
        nc.addObserver(self, selector: #selector(volChanged(_:)), name: NSWorkspace.didUnmountNotification, object: nil)
        refresh(thenAuto: autoMount)
        checkDriver()
    }

    // MARK: one-click driver setup
    func checkDriver() {
        q.async {
            let (code, _) = self.run(["has-backend"])
            guard code != 0 else { return }
            DispatchQueue.main.async { self.offerSetup("Shwe Mount needs its free NTFS driver",
                "To write to Windows (NTFS) drives, Shwe Mount installs a small free driver (anylinuxfs + ntfsmac).\n\nClick Install Driver. A window opens and does everything — you only type your Mac password once. It takes 2–5 minutes.") }
        }
    }

    func offerSetup(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        a.addButton(withTitle: "Install Driver"); a.addButton(withTitle: "Later")
        if a.runModal() == .alertFirstButtonReturn { runSetup() }
    }

    @objc func runSetup() {
        let fm = FileManager.default
        let dir = fm.homeDirectoryForCurrentUser.appendingPathComponent(".shwemount")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let src = Bundle.main.path(forResource: "setup", ofType: "sh") else { return }
        let cmd = dir.appendingPathComponent("Install Shwe Mount Driver.command")
        try? fm.removeItem(at: cmd)
        try? fm.copyItem(atPath: src, toPath: cmd.path)
        let cli = dir.appendingPathComponent("shwemount")
        try? fm.removeItem(at: cli); try? fm.copyItem(atPath: script, toPath: cli.path)
        for f in [cmd, cli] { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path) }
        NSWorkspace.shared.open(cmd)
    }

    // MARK: shell
    @discardableResult
    func run(_ args: [String]) -> (Int32, String) {
        let p = Process(); let out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script] + args
        p.standardOutput = out; p.standardError = out
        do { try p.run() } catch { return (1, "\(error)") }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func refresh(thenAuto: Bool = false) {
        q.async {
            let (_, out) = self.run(["list"])
            let v = out.split(separator: "\n").compactMap { line -> Vol? in
                let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                return f.count >= 6 ? Vol(id: f[0], name: f[1], size: f[2], mountPoint: f[3], state: f[4], backend: f[5]) : nil
            }
            DispatchQueue.main.async {
                self.vols = v
                self.autoFailed.formIntersection(v.map { $0.id })
                self.setIcon(v.contains { $0.state == "rw" })
                if thenAuto { v.filter { $0.state == "ro" && !self.busy.contains($0.id) && !self.autoFailed.contains($0.id) }.forEach { self.doMount($0, auto: true) } }
            }
        }
    }

    @objc func volChanged(_ n: Notification) {
        // small delay lets diskutil settle after macOS' own read-only mount
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.refresh(thenAuto: self.autoMount) }
    }

    func setIcon(_ active: Bool) {
        let name = active ? "externaldrive.fill.badge.checkmark" : "externaldrive"
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "Shwe Mount")
        img?.isTemplate = true
        item.button?.image = img
    }

    func flash(_ text: String) {
        item.button?.title = " " + text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { self.item.button?.title = "" }
    }

    // MARK: actions
    func doMount(_ v: Vol, auto: Bool = false) {
        if !auto { autoFailed.remove(v.id) }
        busy.insert(v.id); flash("Mounting \(v.name)…")
        q.async {
            let (code, out) = self.run(["mount", v.id])
            DispatchQueue.main.async {
                self.busy.remove(v.id)
                if code == 0 {
                    let okLine = out.split(separator: "\n").last(where: { $0.hasPrefix("OK") }).map(String.init) ?? out
                    let f = okLine.split(separator: "\t").map(String.init)
                    let mp = f.count > 3 ? f[3] : ""
                    let flag = f.count > 4 ? f[4] : ""
                    if !mp.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: mp)) }
                    if flag == "RO-HIBERNATED" { self.flash("🟠 \(v.name) read-only"); self.askForce(v) }
                    else if flag == "RO" { self.flash("🟠 \(v.name) read-only")
                        self.alert("\(v.name) opened read-only", "The NTFS driver opened this drive read-only (the file system may need checking in Windows: run  chkdsk /f  there).") }
                    else { self.flash("✓ \(v.name) writable") }
                } else {
                    self.autoFailed.insert(v.id)
                    if out.contains("no NTFS write backend") {
                        self.offerSetup("NTFS driver not installed", "Shwe Mount needs its free driver to write to \(v.name). Install it now?")
                        self.refresh(); return
                    }
                    self.alert("Could not mount \(v.name) read/write", out + "\n\nOpen “Backends…” to see what is installed.")
                }
                self.refresh()
            }
        }
    }

    func askForce(_ v: Vol) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "\(v.name) is locked by Windows (hibernated)"
        a.informativeText = """
        Windows was hibernated or shut down with Fast Startup, so the drive opened READ-ONLY to protect it.

        Safest: connect it to its Windows PC and hold Shift while clicking Shut down.

        Force Read/Write deletes Windows' hibernation file. Saved files are safe, but anything left open in that Windows session is lost and Windows will start fresh.
        """
        a.alertStyle = .warning
        a.addButton(withTitle: "Keep Read-only")
        a.addButton(withTitle: "Force Read/Write")
        guard a.runModal() == .alertSecondButtonReturn else { return }
        busy.insert(v.id); flash("Unlocking \(v.name)…")
        q.async {
            let (code, out) = self.run(["force", v.id])
            DispatchQueue.main.async {
                self.busy.remove(v.id)
                if code == 0 && !out.contains("\tRO") { self.flash("✓ \(v.name) writable") }
                else { self.alert("Could not unlock \(v.name)", out) }
                self.refresh()
            }
        }
    }

    @objc func forceAct(_ s: NSMenuItem) { if let v = s.representedObject as? Vol { askForce(v) } }

    func doUnmount(_ v: Vol, eject: Bool) {
        busy.insert(v.id); flash(eject ? "Ejecting…" : "Unmounting…")
        q.async {
            let (code, out) = self.run([eject ? "eject" : "unmount", v.id])
            DispatchQueue.main.async {
                self.busy.remove(v.id)
                if code == 0 { self.flash(eject ? "✓ Safe to unplug" : "✓ Unmounted") }
                else { self.alert("Could not unmount \(v.name)", out) }
                self.refresh()
            }
        }
    }

    @objc func mountAct(_ s: NSMenuItem)   { if let v = s.representedObject as? Vol { doMount(v) } }
    @objc func unmountAct(_ s: NSMenuItem) { if let v = s.representedObject as? Vol { doUnmount(v, eject: false) } }
    @objc func ejectAct(_ s: NSMenuItem)   { if let v = s.representedObject as? Vol { doUnmount(v, eject: true) } }
    @objc func openAct(_ s: NSMenuItem)    { if let v = s.representedObject as? Vol { NSWorkspace.shared.open(URL(fileURLWithPath: v.mountPoint)) } }
    @objc func mountAll() { vols.filter { $0.state != "rw" && !busy.contains($0.id) }.forEach { self.doMount($0) } }
    @objc func toggleAuto() { autoMount.toggle(); if autoMount { refresh(thenAuto: true) } }
    @objc func toggleLogin() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } }
        catch { alert("Launch at login", error.localizedDescription) }
    }
    @objc func doctor() {
        q.async { let (_, o) = self.run(["doctor"]); DispatchQueue.main.async {
            if o.contains("NOT READY") {
                if self.alert("Shwe Mount — backends", o, button: "Install Driver") { self.runSetup() }
            } else { self.alert("Shwe Mount — backends", o) }
        } }
    }
    @objc func quit() { NSApp.terminate(nil) }

    @discardableResult
    func alert(_ title: String, _ text: String, button: String? = nil) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert(); a.messageText = title
        if let b = button { a.addButton(withTitle: b); a.addButton(withTitle: "Close") }
        let tv = NSTextField(wrappingLabelWithString: text)
        tv.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.preferredMaxLayoutWidth = 560; tv.isSelectable = true
        tv.frame = NSRect(x: 0, y: 0, width: 560, height: tv.intrinsicContentSize.height)
        a.accessoryView = tv
        return a.runModal() == .alertFirstButtonReturn && button != nil
    }

    // MARK: menu
    func mi(_ title: String, _ sel: Selector?, _ obj: Any? = nil, f: NSFont? = nil, key: String = "") -> NSMenuItem {
        let m = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        m.target = self; m.representedObject = obj
        m.attributedTitle = NSAttributedString(string: title, attributes: [.font: f ?? font])
        return m
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        refresh()   // keep list fresh for next open; current open uses cache (instant)
        m.removeAllItems()
        m.addItem(mi("Shwe Mount — NTFS", nil, f: NSFont.boldSystemFont(ofSize: 15)))
        m.addItem(.separator())
        if vols.isEmpty {
            m.addItem(mi("No NTFS drive connected", nil, f: small))
        }
        for v in vols {
            let label: String
            if busy.contains(v.id) { label = "⏳ working…" }
            else { label = v.state == "rw" ? "🟢 Read/Write" : v.state == "ro" ? "🟠 Read-only" : "⚪️ Not mounted" }
            let top = mi("\(v.name)   \(v.size)   \(label)", nil)
            let sub = NSMenu()
            if v.state != "rw" { sub.addItem(mi("Mount Read/Write", #selector(mountAct(_:)), v)) }
            if v.state == "ro" && v.backend == "anylinuxfs" { sub.addItem(mi("Force Read/Write (Windows hibernated)…", #selector(forceAct(_:)), v)) }
            if v.state != "off" { sub.addItem(mi("Open in Finder", #selector(openAct(_:)), v)) }
            if v.state != "off" { sub.addItem(mi("Unmount", #selector(unmountAct(_:)), v)) }
            sub.addItem(mi("Eject (safe to unplug)", #selector(ejectAct(_:)), v))
            sub.addItem(.separator())
            sub.addItem(mi("\(v.id) · \(v.backend == "-" ? "" : v.backend)  \(v.mountPoint == "-" ? "" : v.mountPoint)", nil, f: small))
            top.submenu = sub
            m.addItem(top)
        }
        m.addItem(.separator())
        if vols.contains(where: { $0.state != "rw" }) { m.addItem(mi("Mount All Read/Write", #selector(mountAll), key: "m")) }
        let a = mi("Auto-mount NTFS as Read/Write", #selector(toggleAuto)); a.state = autoMount ? .on : .off; m.addItem(a)
        let l = mi("Launch at Login", #selector(toggleLogin)); l.state = SMAppService.mainApp.status == .enabled ? .on : .off; m.addItem(l)
        m.addItem(mi("Backends…", #selector(doctor)))
        m.addItem(mi("Install / Repair Driver…", #selector(runSetup)))
        m.addItem(.separator())
        m.addItem(mi("Quit Shwe Mount", #selector(quit), key: "q"))
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
