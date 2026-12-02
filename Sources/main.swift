import SwiftUI
import Cocoa
import WebKit
import CoreGraphics
import CoreServices
import ApplicationServices

final class WallpaperPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    lazy var planner = Planner()
    @objc func showPlanner() { planner.show() }
    private var wallpaperWindow: WallpaperPanel!
    private var editorWindow: NSWindow!
    private var gardenContent: NSView!
    var web: WKWebView!
    var status: NSStatusItem!
    var editing = false
    var loaded = false
    var timerEnd: Date? = UserDefaults.standard.object(forKey: "studyEnd") as? Date
    var remaining: TimeInterval = UserDefaults.standard.double(forKey: "studyRemaining")
    var timerActive = UserDefaults.standard.bool(forKey: "studyActive")
    var ticker: Timer?
    var pauseItem: NSMenuItem!
    var musicEnabled = UserDefaults.standard.object(forKey:"spotifyAutoConnect") as? Bool ?? true
    var spotifyAuthorizationBlocked = false
    var musicItem: NSMenuItem!
    var musicTick = 0
    var wechatEnabled = UserDefaults.standard.bool(forKey:"wechatNotificationsEnabled")
    var wechatWaiting = UserDefaults.standard.bool(forKey:"wechatPermissionPending")
    var wechatRunning = false
    let wechatMonitor = WechatNotifications()
    let wechatInbox = WechatInbox.local()
    let sidebar = SidebarState()
    var scene: String = {
        let stored = UserDefaults.standard.string(forKey: "gardenScene") ?? "garden"
        return ["garden","city","stars"].contains(stored) ? stored : "garden"
    }()
    var palette = UserDefaults.standard.integer(forKey: "gardenPaletteIndex")
    var customColors = UserDefaults.standard.stringArray(forKey: "gardenCustomColors") ?? ["#111725", "#F2A86B", "#B4D2E6"]
    var appearanceMenuItem: NSMenuItem?
    var colorEditor: NSPanel?
    var colorWells: [NSColorWell] = []
    var wechatItem: NSMenuItem!
    var currentTrackID = ""
    var lyricLines: [[String: Any]] = []
    var timedLyrics: String?
    var lyricTask: URLSessionDataTask?
    var lyricOffsets = UserDefaults.standard.dictionary(forKey: "gardenLyricOffsets") as? [String: Double] ?? [:]
    var lyricTimingItem: NSMenuItem?
    var musicState: [String: Any]?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = "✿"
        let menu = NSMenu()
        menu.addItem(withTitle:"編輯花園（輸入文字、選擇配色）", action:#selector(editGarden), keyEquivalent:"")
        menu.addItem(withTitle:"完成編輯，顯示在桌面", action:#selector(showDesktop), keyEquivalent:"")
        appearanceMenuItem = menu.addItem(withTitle:"外觀", action:nil, keyEquivalent:"")
        updateAppearanceMenu()
        menu.addItem(.separator())
        menu.addItem(withTitle:"Task Planner…", action:#selector(showPlanner), keyEquivalent:"")
        menu.addItem(withTitle:"設定複習時間⋯", action:#selector(setStudyTime), keyEquivalent:"")
        pauseItem = menu.addItem(withTitle:"暫停倒計時", action:#selector(togglePause), keyEquivalent:"")
        menu.addItem(withTitle:"清除倒計時", action:#selector(clearTimer), keyEquivalent:"")
        menu.addItem(.separator())
        musicItem = menu.addItem(withTitle:"連結 Spotify 與歌詞", action:#selector(toggleSpotify), keyEquivalent:"")
        menu.addItem(withTitle:"Spotify：播放／暫停", action:#selector(spotifyPlayPause), keyEquivalent:"")
        menu.addItem(withTitle:"Spotify：上一首", action:#selector(spotifyPrevious), keyEquivalent:"")
        menu.addItem(withTitle:"Spotify：下一首", action:#selector(spotifyNext), keyEquivalent:"")
        lyricTimingItem = menu.addItem(withTitle:"校準歌詞時間⋯", action:#selector(adjustLyrics), keyEquivalent:"")
        menu.addItem(.separator())
        wechatItem = menu.addItem(withTitle:"Enable WeChat previews…", action:#selector(toggleWechat), keyEquivalent:"")
        menu.addItem(withTitle:"WeChat inbox…", action:#selector(showWechatInbox), keyEquivalent:"")
        menu.addItem(withTitle:"WeChat diagnostics…", action:#selector(wechatDiagnostics), keyEquivalent:"")
        menu.addItem(.separator())
        menu.addItem(withTitle:"結束桌面花園", action:#selector(quit), keyEquivalent:"")
        status.menu = menu
        updateWechatMenu()
        musicItem.title = musicEnabled ? "停止 Spotify 歌詞" : "連結 Spotify 與歌詞"
        let screen = NSScreen.main ?? NSScreen.screens[0]
        wallpaperWindow = WallpaperPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                         backing: .buffered, defer: false)
        wallpaperWindow.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        wallpaperWindow.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        wallpaperWindow.hidesOnDeactivate = false
        wallpaperWindow.ignoresMouseEvents = true
        wallpaperWindow.isMovable = false
        wallpaperWindow.hasShadow = false
        wallpaperWindow.animationBehavior = .none
        wallpaperWindow.isExcludedFromWindowsMenu = true
        wallpaperWindow.isReleasedWhenClosed = false

        editorWindow = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                backing: .buffered, defer: true)
        editorWindow.title = "Type Garden"
        editorWindow.titleVisibility = .hidden
        editorWindow.titlebarAppearsTransparent = true
        editorWindow.isMovableByWindowBackground = true
        editorWindow.collectionBehavior = [.moveToActiveSpace]
        editorWindow.isReleasedWhenClosed = false
        editorWindow.delegate = self
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            editorWindow.standardWindowButton(button)?.isHidden = true
        }
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "gardenControls")
        web = WKWebView(frame:NSRect(origin:.zero,size:screen.frame.size), configuration:config)
        web.navigationDelegate = self
        let content = NSView(frame: web.frame)
        web.autoresizingMask = [.width, .height]
        content.addSubview(web)
        gardenContent = content
        let list = SidebarHost(rootView: DesktopList(planner: planner, sidebar: sidebar))
        list.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(list)
        let width = list.widthAnchor.constraint(equalToConstant: 238)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo:content.leadingAnchor,constant:26),
            list.topAnchor.constraint(equalTo:content.topAnchor,constant:60),
            list.bottomAnchor.constraint(equalTo:content.bottomAnchor,constant:-48),
            list.widthAnchor.constraint(lessThanOrEqualTo:content.widthAnchor,multiplier:0.25),
            width
        ])
        wechatMonitor.onUpdate = { [weak self] previews, count in
            guard let self else { return }
            if self.wechatInbox.update(previews, badge: count) { self.redrawWechatInbox() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activeAppChanged),
                                                          name: NSWorkspace.didActivateApplicationNotification, object: nil)
        refreshWechatPermission()
        let file = Bundle.main.resourceURL!.appendingPathComponent("garden.html"); web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
        showDesktop()
        if CommandLine.arguments.contains("--planner") { showPlanner() }
        ticker = Timer.scheduledTimer(withTimeInterval:1, repeats:true) { [weak self] _ in self?.tick() }
        tick()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true; updateChrome(); syncTimer(); syncMusic(); syncAppearance() }
    func updateChrome() {
        let hidden = editing ? "false" : "true"
        let js = """
        (() => { window.__gardenDesktopMode=\(hidden); let s=document.getElementById('desktop-wrapper-style'); if(!s){s=document.createElement('style');s.id='desktop-wrapper-style';document.head.appendChild(s)} s.textContent=\(hidden) ? '[data-tg="bar"], [data-tg="desktop-actions"] { display:none !important; }' : ''; if(\(hidden)) window.__setDesktopGardenMode?.('type'); if(!\(hidden)){document.querySelector('[data-tg="input"]')?.focus()} })();
        """
        web.evaluateJavaScript(js, completionHandler:nil)
    }
    func saveTimer() {
        let defaults = UserDefaults.standard
        defaults.set(timerEnd, forKey:"studyEnd"); defaults.set(remaining, forKey:"studyRemaining"); defaults.set(timerActive, forKey:"studyActive")
    }
    func syncTimer() {
        let js: String
        if !timerActive { js = "window.__studyTimer = null;" }
        else if let end = timerEnd { js = "window.__studyTimer = {end: \(end.timeIntervalSince1970 * 1000), remaining: 0};" }
        else { js = "window.__studyTimer = {end: 0, remaining: \(remaining)};" }
        web.evaluateJavaScript(js, completionHandler:nil)
        pauseItem?.title = timerEnd == nil && timerActive && remaining > 0 ? "繼續倒計時" : "暫停倒計時"
        pauseItem?.isEnabled = timerActive && (timerEnd != nil || remaining > 0)
    }
    func tick() {
        planner.tick()
        musicTick += 1
        if musicEnabled { pollSpotify() }
        refreshWechatPermission()
        if wechatRunning { wechatMonitor.scan() }
        if timerActive, let end = timerEnd, end <= Date() {
            timerEnd = nil; remaining = 0; saveTimer(); syncTimer(); NSSound.beep()
        }
    }
    @objc func setStudyTime() {
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert(); alert.messageText = "設定複習時間"; alert.informativeText = "輸入複習分鐘數（1–1440 分鐘），開始後會在花園文字下方倒數。"
        alert.addButton(withTitle:"開始倒數"); alert.addButton(withTitle:"取消")
        let field = NSTextField(frame:NSRect(x:0,y:0,width:220,height:26)); field.stringValue = "25"; alert.accessoryView = field
        let result = alert.runModal()
        guard result == .alertFirstButtonReturn else { return }
        guard let minutes = Int(field.stringValue.trimmingCharacters(in:.whitespaces)), (1...1440).contains(minutes) else {
            let error = NSAlert(); error.messageText = "請輸入 1 到 1440 的整數分鐘"; error.runModal(); return
        }
        remaining = TimeInterval(minutes * 60); timerEnd = Date().addingTimeInterval(remaining); timerActive = true; saveTimer(); syncTimer()
    }
    @objc func togglePause() {
        guard timerActive else { return }
        if let end = timerEnd { remaining = max(0,end.timeIntervalSinceNow); timerEnd = nil }
        else if remaining > 0 { timerEnd = Date().addingTimeInterval(remaining) }
        saveTimer(); syncTimer()
    }
    @objc func clearTimer() { timerEnd = nil; remaining = 0; timerActive = false; saveTimer(); syncTimer() }
    func syncMusic() {
        guard let state = musicState,
              let data = try? JSONSerialization.data(withJSONObject:state, options:[.fragmentsAllowed]),
              let json = String(data:data, encoding:.utf8) else {
            web.evaluateJavaScript("window.__musicGarden = null;", completionHandler:nil); return
        }
        web.evaluateJavaScript("window.__musicGarden = " + json + ";", completionHandler:nil)
    }
    func runSpotify(_ command: String, allowPermissionPrompt: Bool = true) -> (String?, String?) {
        guard let spotify = NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").first else {
            return (nil, "請先打開 Spotify 並播放音樂。")
        }
        if !allowPermissionPrompt {
            let target = NSAppleEventDescriptor(processIdentifier: spotify.processIdentifier)
            // Keep macOS Automation prompts out of the background polling path.
            let permission = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, false)
            if permission == procNotFound { return (nil, nil) }
            if permission != noErr { return (nil, "請透過選單重新啟用 Spotify 連結。") }
        }
        var error: NSDictionary?
        let source = "tell application id \"com.spotify.client\"\n" + command + "\nend tell"
        let result = NSAppleScript(source:source)?.executeAndReturnError(&error)
        if let error = error { return (nil, error[NSAppleScript.errorMessage] as? String ?? "無法連接 Spotify") }
        return (result?.stringValue, nil)
    }
    @objc func toggleSpotify() {
        if musicEnabled && !spotifyAuthorizationBlocked {
            musicEnabled = false
            UserDefaults.standard.set(false, forKey: "spotifyAutoConnect")
            currentTrackID = ""
            lyricLines = []
            musicState = nil
            musicItem.title = "連結 Spotify 與歌詞"
            syncMusic()
            return
        }
        spotifyAuthorizationBlocked = false
        musicEnabled = true
        UserDefaults.standard.set(true, forKey: "spotifyAutoConnect")
        musicItem.toolTip = nil
        musicItem.title = "停止 Spotify 歌詞"
        pollSpotify(allowPermissionPrompt: true)
    }
    func pollSpotify(allowPermissionPrompt: Bool = false) {
        guard musicEnabled, !spotifyAuthorizationBlocked else { return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.spotify.client").isEmpty else {
            if musicState != nil { musicState = nil; currentTrackID = ""; lyricLines = []; syncMusic() }
            return
        }
        let script = "if player state is stopped then return \"STOPPED\"\nset sep to ASCII character 30\nset t to current track\nreturn (id of t as text) & sep & (name of t as text) & sep & (artist of t as text) & sep & (album of t as text) & sep & (duration of t as text) & sep & (player position as text) & sep & (player state as text)"
        let started = Date()
        let (value, error) = runSpotify(script, allowPermissionPrompt: allowPermissionPrompt)
        let finished = Date()
        let sampledAt = finished.addingTimeInterval(-min(0.4,finished.timeIntervalSince(started)*0.25))
        if let error = error {
            spotifyAuthorizationBlocked = true; musicItem.title = "重新啟用 Spotify 連結"; musicState = nil; syncMusic()
            musicItem.toolTip = error
            // Background polling must not activate the app or interrupt a Space transition.
            return
        }
        guard let value = value, value != "STOPPED" else { musicState = nil; syncMusic(); return }
        let parts = value.components(separatedBy:"\u{1e}")
        guard parts.count == 7, let pos=Double(parts[5].replacingOccurrences(of:",",with:".")), let duration=Double(parts[4].replacingOccurrences(of:",",with:".")) else { return }
        let id=parts[0], title=parts[1], artist=parts[2], album=parts[3]
        if id != currentTrackID {
            lyricTask?.cancel()
            currentTrackID=id
            lyricLines=[]
            timedLyrics=nil
            fetchLyrics(id:id,title:title,artist:artist,album:album,duration:duration/1000)
        }
        musicState = ["title":title, "artist":artist, "position":pos, "playing":parts[6] == "playing",
                      "stamp":sampledAt.timeIntervalSince1970*1000, "lines":lyricLines,
                      "timedLyrics":timedLyrics ?? "", "offset":lyricOffsets[id] ?? 0]
        syncMusic()
    }
    func fetchLyrics(id:String,title:String,artist:String,album:String,duration:Double) {
        var c=URLComponents(string:"https://lrclib.net/api/get")!
        c.queryItems=[URLQueryItem(name:"track_name",value:title),URLQueryItem(name:"artist_name",value:artist),URLQueryItem(name:"album_name",value:album),URLQueryItem(name:"duration",value:String(Int(duration.rounded())))]
        guard let url=c.url else { return }
        var req=URLRequest(url:url); req.timeoutInterval=12; req.setValue("TypeGardenStudy/1.0 (personal desktop app)",forHTTPHeaderField:"Lrclib-Client")
        lyricTask = URLSession.shared.dataTask(with:req) { [weak self] data, response, _ in
            guard let self=self, let http=response as? HTTPURLResponse, http.statusCode == 200, let data=data,
                  let object=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] else { return }
            let text = object["syncedLyrics"] as? String ?? ""
            let lyricsfile = object["lyricsfile"] as? String
            let wordSync = object["hasWordSync"] as? Bool == true
            let regex=try! NSRegularExpression(pattern:"\\[(\\d{1,3}):(\\d{2})(?:[.:](\\d{1,3}))?\\]")
            var lines: [[String:Any]]=[]
            for row in text.components(separatedBy:.newlines) {
                let range=NSRange(row.startIndex...,in:row), matches=regex.matches(in:row,range:range)
                let content=regex.stringByReplacingMatches(in:row,range:range,withTemplate:"").trimmingCharacters(in:.whitespacesAndNewlines)
                if content.isEmpty { continue }
                for m in matches {
                    guard let mr=Range(m.range(at:1),in:row), let sr=Range(m.range(at:2),in:row), let min=Double(row[mr]), let sec=Double(row[sr]) else { continue }
                    var fraction=0.0
                    if let fr=Range(m.range(at:3),in:row) { let str=String(row[fr]); fraction=(Double(str) ?? 0)/pow(10.0,Double(str.count)) }
                    lines.append(["time":min*60+sec+fraction,"text":content])
                }
            }
            lines.sort { ($0["time"] as? Double ?? 0) < ($1["time"] as? Double ?? 0) }
            DispatchQueue.main.async {
                guard self.musicEnabled && self.currentTrackID == id else { return }
                self.lyricLines = lines
                self.timedLyrics = wordSync || lines.isEmpty ? lyricsfile : nil
                self.musicState?["lines"] = lines
                self.musicState?["timedLyrics"] = self.timedLyrics ?? ""
                self.syncMusic()
            }
        }
        lyricTask?.resume()
    }
    @objc func adjustLyrics() {
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        guard !currentTrackID.isEmpty, let title = musicState?["title"] as? String else {
            alert.messageText = "先在 Spotify 播放一首歌曲"
            alert.runModal()
            return
        }
        let track = currentTrackID
        alert.messageText = "校準歌詞時間"
        alert.informativeText = "\(title)\n歌詞太慢可填正數（例如 0.3），太快可填負數。0 是原始時間。"
        let field = NSTextField(frame: NSRect(x:0,y:0,width:210,height:25))
        field.stringValue = String(lyricOffsets[track] ?? 0)
        alert.accessoryView = field
        alert.addButton(withTitle:"套用")
        alert.addButton(withTitle:"取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let value = Double(field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")),
              value.isFinite, abs(value) <= 10 else {
            let error = NSAlert(); error.messageText = "請輸入 −10 到 10 秒之間的數值"; error.runModal()
            return
        }
        lyricOffsets[track] = value
        UserDefaults.standard.set(lyricOffsets, forKey:"gardenLyricOffsets")
        if currentTrackID == track {
            musicState?["offset"] = value
            syncMusic()
        }
    }

    func spotifyCommand(_ command:String) {
        let (_, error)=runSpotify(command)
        if let error=error { NSApp.activate(ignoringOtherApps:true); let a=NSAlert(); a.messageText="無法控制 Spotify"; a.informativeText=error; a.runModal() }
        else if musicEnabled { pollSpotify() }
    }
    @objc func spotifyPlayPause() { spotifyCommand("playpause") }
    @objc func spotifyPrevious() { spotifyCommand("previous track") }
    @objc func spotifyNext() { spotifyCommand("next track") }
    func updateWechatMenu() {
        if wechatRunning { wechatItem.title = "Turn off WeChat previews" }
        else if wechatWaiting || wechatEnabled { wechatItem.title = "WeChat accessibility access…" }
        else { wechatItem.title = "Enable WeChat previews…" }
    }

    func refreshWechatPermission() {
        let trusted = AXIsProcessTrusted()
        if wechatWaiting && trusted {
            wechatWaiting = false
            wechatEnabled = true
            UserDefaults.standard.set(false,forKey:"wechatPermissionPending")
            UserDefaults.standard.set(true,forKey:"wechatNotificationsEnabled")
        }
        let shouldRun = wechatEnabled && trusted
        if shouldRun != wechatRunning {
            wechatRunning = shouldRun
            if shouldRun { wechatMonitor.start() }
            else { wechatMonitor.stop() }
            redrawWechatInbox()
        }
        updateWechatMenu()
    }

    @objc func toggleWechat() {
        let started = wechatRunning
        refreshWechatPermission()
        if wechatRunning && !started { return }
        if wechatRunning {
            wechatEnabled = false
            UserDefaults.standard.set(false,forKey:"wechatNotificationsEnabled")
            refreshWechatPermission()
            return
        }
        wechatWaiting = true
        UserDefaults.standard.set(true,forKey:"wechatPermissionPending")
        refreshWechatPermission()
        if !wechatRunning { explainWechatAccess() }
    }

    func explainWechatAccess() {
        NSApp.activate(ignoringOtherApps:true)
        let app = Bundle.main.bundleURL.path
        let alert = NSAlert()
        alert.messageText = "WeChat previews need Accessibility access"
        alert.informativeText = """
        Allow Type Garden in System Settings → Privacy & Security → Accessibility. Previews start when access is granted.

        Running from
        \(app)

        If access is already on for an older copy, remove that entry and add the app at this path.
        """
        alert.addButton(withTitle:"Open Accessibility Settings")
        alert.addButton(withTitle:"Later")
        alert.addButton(withTitle:"Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        case .alertThirdButtonReturn:
            wechatWaiting = false
            wechatEnabled = false
            UserDefaults.standard.set(false,forKey:"wechatPermissionPending")
            UserDefaults.standard.set(false,forKey:"wechatNotificationsEnabled")
        default: break
        }
        refreshWechatPermission()
    }

    @objc func wechatDiagnostics() {
        refreshWechatPermission()
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = "WeChat diagnostics"
        if wechatRunning {
            alert.informativeText = wechatMonitor.status + "\n\nAllow WeChat notifications in your active Focus to see message previews. A Dock badge only provides the unread count."
            alert.addButton(withTitle:"OK")
            alert.addButton(withTitle:"Open Focus Settings")
            if alert.runModal() == .alertSecondButtonReturn,
               let url = URL(string:"x-apple.systempreferences:com.apple.Focus-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        } else if wechatEnabled || wechatWaiting {
            explainWechatAccess()
        } else {
            alert.informativeText = "Enable WeChat previews from the ✿ menu."
            alert.runModal()
        }
    }

    @objc func activeAppChanged() {
        if wechatRunning { wechatMonitor.scan() }
    }

    @objc func editGarden() {
        if !editing {
            wallpaperWindow.orderOut(nil)
            wallpaperWindow.contentView = nil
        }
        editing = true
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let frame = screen.visibleFrame
        editorWindow.setFrame(NSRect(x: frame.midX - min(frame.width * 0.43, 570),
                                     y: frame.midY - min(frame.height * 0.4, 350),
                                     width: min(frame.width * 0.86, 1140),
                                     height: min(frame.height * 0.8, 700)), display: true)
        if editorWindow.contentView !== gardenContent {
            editorWindow.contentView = gardenContent
        }
        updateChrome()
        NSApp.activate(ignoringOtherApps: true)
        editorWindow.makeKeyAndOrderFront(nil)
        editorWindow.makeFirstResponder(web)
    }
    @objc func showDesktop() {
        if editing {
            editorWindow.orderOut(nil)
            editorWindow.contentView = nil
        }
        editing = false
        let screen = NSScreen.main ?? NSScreen.screens[0]
        wallpaperWindow.setFrame(screen.frame, display: true)
        if wallpaperWindow.contentView !== gardenContent {
            wallpaperWindow.contentView = gardenContent
        }
        updateChrome()
        wallpaperWindow.orderFrontRegardless()
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool {
        if sender === colorEditor { colorEditor = nil; return true }
        guard sender === editorWindow else { return true }
        showDesktop()
        return false
    }
    @objc func quit() { NSApp.terminate(nil) }
}
let app = NSApplication.shared
let delegate = AppDelegate(); app.delegate = delegate
app.run()
