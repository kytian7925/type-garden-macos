import AppKit
import WebKit

extension AppDelegate {
    private static var colors: [String] {
        ["Rose noir", "Paper", "Midnight", "Citrus", "Orchid", "Moss", "Tomato", "Butter", "Blush", "Mono",
         "紅白", "黃綠", "白粉", "藍黃", "霧紫銅橙", "自選三色"]
    }

    func makeAppearanceMenu() -> NSMenu {
        let menu = NSMenu(title: "外觀")
        for (key, name) in [("garden", "花園"), ("city", "城市天際線"), ("stars", "星空吊飾")] {
            let item = menu.addItem(withTitle: name, action: #selector(pickScene(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key
            item.state = scene == key ? .on : .off
        }
        menu.addItem(.separator())
        let paletteMenu = NSMenu(title: "配色")
        for (index, name) in Self.colors.enumerated() {
            let item = paletteMenu.addItem(withTitle: name, action: #selector(pickPalette(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = palette == index ? .on : .off
        }
        let colorItem = menu.addItem(withTitle: "配色", action: nil, keyEquivalent: "")
        colorItem.submenu = paletteMenu
        let customItem = menu.addItem(withTitle: "編輯自選三色⋯", action: #selector(editColors), keyEquivalent: "")
        customItem.target = self
        menu.addItem(.separator())
        for (key, name) in [("type", "文字模式"), ("poster", "海報編輯")] {
            let item = menu.addItem(withTitle: name, action: #selector(pickMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key
        }
        let about = menu.addItem(withTitle: "Type Garden 原作 · Akshat Agarwal", action: #selector(openOriginalGarden), keyEquivalent: "")
        about.target = self
        return menu
    }

    @objc func openOriginalGarden() {
        NSWorkspace.shared.open(URL(string: "https://type-garden.vercel.app/")!)
    }

    func updateAppearanceMenu() {
        appearanceMenuItem?.submenu = makeAppearanceMenu()
    }

    @objc func pickScene(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String else { return }
        scene = value
        UserDefaults.standard.set(value, forKey: "gardenScene")
        web.evaluateJavaScript("window.__setDesktopGardenMode?.('type')")
        syncAppearance()
    }

    @objc func pickMode(_ sender: NSMenuItem) {
        if !editing { editGarden() }
        let mode = sender.representedObject as? String == "poster" ? "poster" : "type"
        web.evaluateJavaScript("window.__setDesktopGardenMode?.('\(mode)')")
    }

    @objc func pickPalette(_ sender: NSMenuItem) {
        palette = sender.tag
        UserDefaults.standard.set(palette, forKey: "gardenPaletteIndex")
        syncAppearance()
    }

    func syncAppearance() {
        let validPalette = Self.colors.indices.contains(palette) ? palette : 0
        let hex = customColors.count == 3 ? customColors : ["#111725", "#F2A86B", "#B4D2E6"]
        let luma = relativeLuminance(hex[0])
        sidebar.lightInk = validPalette == 15 ? luma < 0.179 : ![1,6,7,8,10,12].contains(validPalette)
        let fallback = luma < 0.18 ? "#FFFFFF" : "#12131B"
        let contrast = (max(luma, relativeLuminance(hex[2])) + 0.05) / (min(luma, relativeLuminance(hex[2])) + 0.05)
        let outline = relativeLuminance(hex[1]) < 0.18 ? "#FFFFFF" : "#161420"
        let args: [String: Any] = ["scene": scene, "palette": validPalette,
                                    "custom": [hex[0], hex[1], hex[2], outline, contrast >= 4.5 ? hex[2] : fallback]]
        if let data = try? JSONSerialization.data(withJSONObject: args), let json = String(data: data, encoding: .utf8) {
            web.evaluateJavaScript("window.__desktopAppearance = " + json + "; window.__applyDesktopAppearance?.(window.__desktopAppearance)")
        }
        updateAppearanceMenu()
    }

    private func relativeLuminance(_ hex: String) -> Double {
        let color = colorFromHex(hex)
        func linear(_ v: CGFloat) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
    }

    private func colorFromHex(_ hex: String) -> NSColor {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255,
                       green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }

    @objc func editColors() {
        if let colorEditor { colorEditor.makeKeyAndOrderFront(nil); return }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 290, height: 160),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "自選三色"
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let hex = customColors.count == 3 ? customColors : ["#111725", "#F2A86B", "#B4D2E6"]
        colorWells = ["背景", "重點色", "文字與線條"].enumerated().map { index, title in
            let x = CGFloat(22 + 84 * index)
            let label = NSTextField(labelWithString: title)
            label.frame = NSRect(x: x, y: 98, width: 82, height: 20)
            panel.contentView?.addSubview(label)
            let well = NSColorWell(frame: NSRect(x: x, y: 61, width: 62, height: 28))
            well.color = colorFromHex(hex[index])
            if #available(macOS 13.0, *) { well.colorWellStyle = .expanded }
            panel.contentView?.addSubview(well)
            return well
        }
        let apply = NSButton(title: "套用", target: self, action: #selector(applyColors))
        apply.frame = NSRect(x: 190, y: 14, width: 76, height: 30)
        apply.keyEquivalent = "\r"
        panel.contentView?.addSubview(apply)
        colorEditor = panel
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    @objc func applyColors() {
        customColors = colorWells.map { well in
            let color = well.color.usingColorSpace(.sRGB) ?? .black
            return String(format: "#%02X%02X%02X", Int((color.redComponent * 255).rounded()),
                          Int((color.greenComponent * 255).rounded()), Int((color.blueComponent * 255).rounded()))
        }
        UserDefaults.standard.set(customColors, forKey: "gardenCustomColors")
        palette = 15
        UserDefaults.standard.set(palette, forKey: "gardenPaletteIndex")
        colorEditor?.close()
        syncAppearance()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "gardenControls", message.frameInfo.isMainFrame,
              message.frameInfo.request.url?.isFileURL == true else { return }
        if let action = message.body as? String {
            if action == "done", editing { showDesktop() }
            if action == "appearance", editing {
                makeAppearanceMenu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            }
        }
        if let data = message.body as? [String: Any], let index = data["palette"] as? Int, (0..<10).contains(index) {
            palette = index
            UserDefaults.standard.set(palette, forKey: "gardenPaletteIndex")
            updateAppearanceMenu()
        }
    }
}
