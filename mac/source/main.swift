// XaryNative —— macOS 原生外壳：常驻菜单栏 + WKWebView 控制面板 + 内核/面板子进程托管
// 单文件原型，swiftc 直接编译成 .app 主程序。
import Cocoa
import WebKit

let PANEL_PORT = 2080

@discardableResult
func run(_ path: String, _ args: [String], env: [String: String]? = nil, wait: Bool = false) -> Process? {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    if let env { p.environment = env }
    do {
        try p.run()
    } catch {
        NSLog("spawn failed \(path): \(error)")
        return nil
    }
    if wait { p.waitUntilExit() }
    return p
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var web: WKWebView!
    var statusItem: NSStatusItem!
    var menu: NSMenu!
    var core: Process?
    var panel: Process?
    var readyTimer: Timer?
    var statsTimer: Timer?
    var lastStatus: [String: Any] = [:]

    var rt: URL { Bundle.main.resourceURL!.appendingPathComponent("runtime") }
    var python: String { "/usr/bin/python3" }
    var xrayBin: String { rt.appendingPathComponent("xray").path }

    // MARK: - 生命周期
    func applicationDidFinishLaunching(_ note: Notification) {
        buildWindow()
        buildStatusItem()
        bootStack()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil); return true
    }

    func applicationWillTerminate(_ note: Notification) {
        stopAll()
    }

    func windowWillClose(_ note: Notification) {
        NSApp.hide(nil)
    }

    // MARK: - UI
    func buildWindow() {
        let cfg = WKWebViewConfiguration()
        cfg.preferences.setValue(true, forKey: "developerExtrasEnabled")
        web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 960),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Xary"
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(calibratedRed: 0.04, green: 0.06, blue: 0.09, alpha: 1)
        window.contentView = web
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("XaryMain")
        window.makeKeyAndOrderFront(nil)
    }

    func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "bolt.horizontal.circle", accessibilityDescription: "Xary")
            b.image?.isTemplate = true
            b.toolTip = "Xary"
        }
        menu = NSMenu()
        statusItem.menu = menu
        rebuildMenu()
    }

    func rebuildMenu() {
        menu.removeAllItems()
        let head = NSMenuItem(title: "Xary · " + (statusItem.button?.toolTip ?? ""), action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: "显示面板", action: #selector(showPanel), keyEquivalent: "o"))
        menu.addItem(NSMenuItem(title: "启动系统代理", action: #selector(proxyOn), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "关闭系统代理", action: #selector(proxyOff), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "重启内核", action: #selector(restartCore), keyEquivalent: "r"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "打开日志", action: #selector(openLog), keyEquivalent: "l"))
        menu.addItem(NSMenuItem(title: "退出 Xary", action: #selector(quit), keyEquivalent: "q"))
        for item in menu.items where item.action != nil { item.target = self }
    }

    // MARK: - 进程托管
    func bootStack() {
        // 已有实例：直接连
        if httpJSON("/api/status", method: "GET") != nil { attachPanel(); return }

        let env = ProcessInfo.processInfo.environment.merging(["XARY_HOME": rt.path]) { $1 }
        // 面板自己负责：make-config → 校验 → 拉起内核（作为它的子进程）
        if panel == nil || panel?.isRunning == false {
            let logPath = rt.appendingPathComponent("panel.log").path
            if !FileManager.default.fileExists(atPath: logPath) {
                FileManager.default.createFile(atPath: logPath, contents: nil)
            }
            let logHandle = FileHandle(forWritingAtPath: logPath)
            logHandle?.seekToEndOfFile()
            let p = Process()
            p.executableURL = URL(fileURLWithPath: python)
            p.arguments = [rt.appendingPathComponent("panel/server.py").path]
            p.environment = env
            p.standardOutput = logHandle ?? FileHandle.nullDevice
            p.standardError = logHandle ?? FileHandle.nullDevice
            try? p.run()
            panel = p
            p.terminationHandler = { proc in NSLog("panel exited \(proc.terminationStatus)") }
        }

        var ticks = 0
        readyTimer?.invalidate()
        readyTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] t in
            guard let self else { return }
            ticks += 1
            if self.httpJSON("/api/status", method: "GET") != nil {
                t.invalidate()
                // 幂等：内核没跑就拉起来（面板内部走 make-config + -test + Popen）
                _ = self.httpJSON("/api/core", method: "POST", body: ["action": "start"], timeout: 20)
                self.attachPanel()
            } else if ticks > 120 {
                t.invalidate()
                self.web.loadHTMLString("<body style='background:#0a0f16;color:#8899aa;font:14px -apple-system;padding:40px'>面板未就绪，请查看 runtime/panel.log</body>", baseURL: nil)
            }
        }
    }

    func attachPanel() {
        web.load(URLRequest(url: URL(string: "http://127.0.0.1:\(PANEL_PORT)")!))
        statsTimer?.invalidate()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.refreshStatus() }
        refreshStatus()
    }

    func stopAll() {
        readyTimer?.invalidate(); statsTimer?.invalidate()
        _ = httpJSON("/api/proxy", method: "POST", body: ["action": "off"])
        _ = httpJSON("/api/core", method: "POST", body: ["action": "stop"])
        panel?.terminate()
        core?.terminate()  // 内核由面板托管，这里仅兜底
        // 兜底
        run("/usr/bin/pkill", ["-f", rt.appendingPathComponent("panel/server.py").path])
    }

    // MARK: - 面板 API
    func httpJSON(_ path: String, method: String, body: [String: Any]? = nil, timeout: TimeInterval = 6) -> [String: Any]? {
        guard let url = URL(string: "http://127.0.0.1:\(PANEL_PORT)\(path)") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        var result: [String: Any]?
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: req) { data, _, _ in
            if let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { result = obj }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + timeout)
        return result
    }

    func refreshStatus() {
        guard let s = httpJSON("/api/status", method: "GET") else { return }
        lastStatus = s
        let coreOn = (s["core"] as? [String: Any])?["running"] as? Bool ?? false
        let proxyOn = (s["proxy"] as? [String: Any])?["enabled"] as? Bool ?? false
        var tip = coreOn ? (proxyOn ? "代理已开启" : "内核运行中") : "内核未运行"
        if let exit = s["exit"] as? [String: Any], let ip = exit["ip"] as? String {
            tip += " · \(ip)"
        }
        statusItem.button?.toolTip = tip
        rebuildMenu()
    }

    // MARK: - 菜单动作
    @objc func showPanel() {
        NSApp.unhide(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func proxyOn() { _ = httpJSON("/api/proxy", method: "POST", body: ["action": "on"]); refreshStatus() }
    @objc func proxyOff() { _ = httpJSON("/api/proxy", method: "POST", body: ["action": "off"]); refreshStatus() }

    @objc func restartCore() {
        _ = httpJSON("/api/core", method: "POST", body: ["action": "restart"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.refreshStatus() }
    }

    @objc func openLog() {
        NSWorkspace.shared.open(rt.appendingPathComponent("xray.log"))
    }

    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
app.run()
