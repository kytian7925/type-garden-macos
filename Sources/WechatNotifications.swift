import AppKit
import ApplicationServices
import CoreGraphics

final class WechatNotifications {
    private let bundle = "com.tencent.xinWeChat"
    private let alertRoles: Set<String> = [
        "AXNotificationCenterBanner", "AXNotificationCenterAlert", "AXNotificationCenterAlertStack"
    ]
    private var observer: AXObserver?
    private var observedPID: pid_t = 0
    private var seen: [Int: Date] = [:]
    private var deliveredCount = 0
    private var matchedCount = 0
    private var bannerCount = 0
    private var lastRead: AXError = .noValue
    private var didScan = false
    private var reading = false
    private var dockTile: AXUIElement?
    private var badgeCount: Int?
    private var badgeAlerts = 0
    private var recentSurfaces: [String: (role: String, date: Date)] = [:]
    var onUpdate: (([WechatEntry], Int?) -> Void)?

    func start() {
        stop()
        scan()
    }

    func stop() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        observedPID = 0
        seen.removeAll()
        deliveredCount = 0
        matchedCount = 0
        bannerCount = 0
        lastRead = .noValue
        didScan = false
        dockTile = nil
        badgeCount = nil
        badgeAlerts = 0
        recentSurfaces.removeAll()
    }

    var isWechatVisible: Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == bundle, !app.isHidden else { return false }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { item in
            guard item[kCGWindowOwnerPID as String] as? Int == Int(app.processIdentifier),
                  item[kCGWindowLayer as String] as? Int == 0,
                  let bounds = item[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
            return (bounds["Width"] ?? 0) >= 100 && (bounds["Height"] ?? 0) >= 100 &&
                ((item[kCGWindowAlpha as String] as? CGFloat) ?? 1) > 0.01
        }
    }

    var status: String {
        guard AXIsProcessTrusted() else { return "Accessibility access is required." }
        let access = lastRead == .success ? "Notification Center is accessible" : "No readable Notification Center window（\(lastRead.rawValue)）"
        let dock = badgeCount.map(String.init) ?? "Unavailable"
        let visible = isWechatVisible ? "Visible" : "In background or minimized"
        return """
        \(access)
        WeChat window: \(visible)
        Banners seen: \(bannerCount)
        WeChat notifications: \(matchedCount)
        Previews displayed: \(deliveredCount)
        Dock badge: \(dock)
        Badge-only updates: \(badgeAlerts)
        """
    }

    private func connectObserver(pid: pid_t, root: AXUIElement) {
        guard observedPID != pid else { return }
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        observedPID = pid
        var next: AXObserver?
        let result = AXObserverCreate(pid, { _, _, _, context in
            guard let context else { return }
            let monitor = Unmanaged<WechatNotifications>.fromOpaque(context).takeUnretainedValue()
            monitor.scan()
        }, &next)
        guard result == .success, let next else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        for event in [kAXWindowCreatedNotification, kAXLayoutChangedNotification] {
            _ = AXObserverAddNotification(next, root, event as CFString, context)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(next), .commonModes)
        observer = next
    }

    func scan() {
        guard !reading else { return }
        guard AXIsProcessTrusted() else { return }
        reading = true
        defer { reading = false }
        let previousBadge = badgeCount
        badgeCount = readDockBadge()
        var fresh: [WechatEntry] = []
        defer {
            if fresh.isEmpty, let badgeCount, badgeCount > (previousBadge ?? badgeCount) {
                badgeAlerts += 1
            }
            onUpdate?(fresh, badgeCount)
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)
        connectObserver(pid: app.processIdentifier, root: root)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &value)
        let windows = value as? [AXUIElement] ?? []
        var childrenValue: CFTypeRef?
        let childResult = AXUIElementCopyAttributeValue(root, kAXChildrenAttribute as CFString, &childrenValue)
        lastRead = result == .success ? result : childResult
        var roots = windows
        for rootChild in childrenValue as? [AXUIElement] ?? [] where !roots.contains(where: { CFEqual($0, rootChild) }) {
            roots.append(rootChild)
        }
        guard lastRead == .success else { return }
        let now = Date()
        seen = seen.filter { now.timeIntervalSince($0.value) < 1800 }
        var visited = 0
        recentSurfaces = recentSurfaces.filter { now.timeIntervalSince($0.value.date) < 12 }
        for item in roots { scan(item, depth: 0, visited: &visited, now: now, previews: &fresh) }
        didScan = true
        deliveredCount += fresh.count
    }

    private func readDockBadge() -> Int? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty else {
            dockTile = nil
            return nil
        }
        if dockTile == nil, let dock = NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.dock").first {
            let root = AXUIElementCreateApplication(dock.processIdentifier)
            AXUIElementSetMessagingTimeout(root,0.2)
            dockTile = findWechatTile(root,depth:0)
        }
        guard let tile = dockTile else { return nil }
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(tile,"AXStatusLabel" as CFString,&value) {
        case .noValue: return 0
        case .success:
            let label = (value as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            return Self.badgeNumber(label)
        default:
            dockTile = nil
            return nil
        }
    }

    static func badgeNumber(_ label: String) -> Int? {
        if label.isEmpty { return 0 }
        if let count = Int(label.replacingOccurrences(of:"+",with:"")), count >= 0 { return count }
        if ["•", "●", "·"].contains(label) { return 1 }
        return nil
    }

    private func findWechatTile(_ root: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth < 5 else { return nil }
        if string(root,kAXSubroleAttribute as String) == "AXApplicationDockItem" {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(root,kAXURLAttribute as CFString,&value) == .success {
                let url = (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
                if let url, url.isFileURL, Bundle(url:url)?.bundleIdentifier == bundle { return root }
                if url?.isFileURL == true { return nil }
            }
            return Self.isAppLabel(string(root,kAXTitleAttribute as String)) ? root : nil
        }
        for child in children(root) {
            if let tile = findWechatTile(child,depth:depth+1) { return tile }
        }
        return nil
    }

    private func string(_ node: AXUIElement, _ key: String) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return "" }
        return (value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func children(_ node: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    static func isAppLabel(_ label: String) -> Bool {
        let token = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["wechat", "weixin", "微信", "com.tencent.xinwechat"].contains(token)
    }

    static func previewFromDescription(_ description: String) -> String? {
        let separators = CharacterSet(charactersIn: ",，:：\n")
        let first = description.rangeOfCharacter(from: separators)
        let label = first.map { String(description[..<$0.lowerBound]) } ?? description
        guard isAppLabel(label) else { return nil }
        guard let first else { return "" }
        return String(description[first.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func namedField(_ nodes: [AXUIElement], _ identifiers: Set<String>, depth: Int = 0) -> String {
        guard depth < 7 else { return "" }
        for node in nodes {
            let id = string(node, kAXIdentifierAttribute as String).lowercased()
            if identifiers.contains(id) {
                for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
                    let value = string(node, key as String)
                    if !value.isEmpty { return value }
                }
            }
            let nested = namedField(children(node), identifiers, depth: depth + 1)
            if !nested.isEmpty { return nested }
        }
        return ""
    }

    private func staticLabels(_ nodes: [AXUIElement], depth: Int = 0) -> [String] {
        guard depth < 6 else { return [] }
        return nodes.flatMap { node -> [String] in
            if string(node, kAXRoleAttribute as String) == "AXStaticText" {
                let value = string(node, kAXValueAttribute as String)
                return value.isEmpty ? [] : [value]
            }
            return staticLabels(children(node), depth: depth + 1)
        }
    }

    private func scan(_ node: AXUIElement, depth: Int, visited: inout Int, now: Date, previews: inout [WechatEntry]) {
        guard depth < 13, visited < 360 else { return }
        visited += 1
        let role = string(node, kAXSubroleAttribute as String)
        guard alertRoles.contains(role) else {
            for child in children(node) { scan(child, depth: depth + 1, visited: &visited, now: now, previews: &previews) }
            return
        }
        let id = string(node, kAXIdentifierAttribute as String)
        let description = string(node, kAXDescriptionAttribute as String)
        let fingerprint = (id.isEmpty ? description : id + "|" + String(description.hashValue)).hashValue
        if role == "AXNotificationCenterBanner", remember(fingerprint ^ 17, now) { bannerCount += 1 }
        let nodes = children(node)
        if role == "AXNotificationCenterAlertStack" {
            for child in nodes { scan(child, depth: depth + 1, visited: &visited, now: now, previews: &previews) }
            return
        }
        let candidate = Self.previewFromDescription(description)
        let source = namedField(nodes, ["appname", "appidentifier", "appicon", "sourceapp"])
        guard candidate != nil || Self.isAppLabel(source) || Self.isAppLabel(id) else { return }
        let title = namedField(nodes, ["title", "notificationtitle", "subtitle"])
        let body = namedField(nodes, ["body", "message", "notificationbody", "messagetext", "informativetext"])
        let headline = Self.isAppLabel(title) ? "" : title
        let details = Self.isAppLabel(body) ? "" : body
        let fallback = (candidate ?? "").replacingOccurrences(of: ", stacked", with: "")
        let labels = details.isEmpty ? staticLabels(nodes).filter {
            !Self.isAppLabel($0) && $0 != headline && !["現在","刚刚","剛剛","now"].contains($0.lowercased())
        } : []
        let summary = !details.isEmpty ? details : labels.isEmpty ? fallback : labels.joined(separator: " · ")
        guard remember(fingerprint ^ summary.hashValue ^ headline.hashValue, now) else { return }
        matchedCount += 1
        guard didScan || role == "AXNotificationCenterBanner" else { return }
        let header = headline.isEmpty ? "New message" : headline
        let key = header + "|" + summary
        let surface = role == "AXNotificationCenterBanner" ? "banner" : "center"
        if let prev = recentSurfaces[key], prev.role != surface {
            recentSurfaces.removeValue(forKey: key)
            return
        }
        recentSurfaces[key] = (surface, now)
        previews.append(WechatEntry(title: String(header.prefix(70)), body: String(summary.prefix(180)), received: now, sourceID: UUID(uuidString: id)))
    }

    private func remember(_ id: Int, _ now: Date) -> Bool {
        let fresh = seen[id] == nil
        seen[id] = now
        return fresh
    }

    deinit { stop() }
}
