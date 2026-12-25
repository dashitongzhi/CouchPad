import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

final class Tray: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LazyDeck")
    private let logsFolder = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs/LazyDeck")
    private var child: Process?
    private var logPipe: Pipe?
    private var logRawBuffer = Data()
    private var activeSessions = 0 { didSet { if activeSessions == 0 { store.legacySessions = 0 } } }
    private var lastClientLabel = ""

    private let store = LazyDeckStore()
    private var controlWindow: NSWindow?
    private var lastTrusted = AXIsProcessTrusted()
    private var axPollTimer: Timer?

    private var item: NSStatusItem!
    private let openPanel = NSMenuItem()
    private let status = NSMenuItem()
    private let permission = NSMenuItem()
    private let pairing = NSMenuItem()
    private let bluetooth = NSMenuItem()
    private let androidUsb = NSMenuItem()
    private let toggle = NSMenuItem()
    private let restartItem = NSMenuItem()
    private let editConfig = NSMenuItem()
    private let login = NSMenuItem()
    private let service = SMAppService.mainApp

    private var marker: URL { folder.appendingPathComponent("ble.enabled") }
    private var bleEnabled: Bool { FileManager.default.fileExists(atPath: marker.path) }
    private var androidUsbMarker: URL { folder.appendingPathComponent("android-usb.enabled") }
    private var androidUsbEnabled: Bool { FileManager.default.fileExists(atPath: androidUsbMarker.path) }

    private var configURL: URL {
        if let env = ProcessInfo.processInfo.environment["LAZYDECK_CONFIG"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        return folder.appendingPathComponent("config.yaml")
    }

    private var resolvedConfigURL: URL {
        configURL.resolvingSymlinksInPath()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        bindStoreCallbacks()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusIcon()

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        openPanel.title = "打开 LazyDeck 控制中心…"
        openPanel.action = #selector(openControlCenter)
        openPanel.target = self
        openPanel.keyEquivalent = ","
        menu.addItem(openPanel)

        menu.addItem(.separator())

        status.isEnabled = false
        menu.addItem(status)

        permission.action = #selector(requestAccessibility)
        permission.target = self
        menu.addItem(permission)

        menu.addItem(.separator())

        pairing.title = "显示配对二维码…"
        pairing.action = #selector(showPairing)
        pairing.target = self
        menu.addItem(pairing)

        bluetooth.title = "启用蓝牙备用 (BLE)"
        bluetooth.action = #selector(changeBluetooth)
        bluetooth.target = self
        menu.addItem(bluetooth)

        androidUsb.title = "Android USB 自动映射 (adb)"
        androidUsb.action = #selector(changeAndroidUsb)
        androidUsb.target = self
        menu.addItem(androidUsb)

        menu.addItem(.separator())

        toggle.action = #selector(changeState)
        toggle.target = self
        menu.addItem(toggle)

        restartItem.title = "重启服务"
        restartItem.action = #selector(restartService)
        restartItem.target = self
        menu.addItem(restartItem)

        editConfig.title = "编辑快捷键配置 (config.yaml)…"
        editConfig.action = #selector(openConfigFile)
        editConfig.target = self
        menu.addItem(editConfig)

        menu.addItem(withTitle: "在访达中显示配置…", action: #selector(reveal), keyEquivalent: "").target = self

        menu.addItem(.separator())

        login.action = #selector(changeLogin)
        login.target = self
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 LazyDeck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        item.menu = menu
        start()
        refreshStoreSnapshot()
        startAccessibilityMonitor()

        if ProcessInfo.processInfo.arguments.contains("--show-window") {
            openControlCenter()
        }
    }

    private func startAccessibilityMonitor() {
        lastTrusted = AXIsProcessTrusted()
        axPollTimer?.invalidate()
        axPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let nowTrusted = AXIsProcessTrusted()
            if nowTrusted != self.lastTrusted {
                self.lastTrusted = nowTrusted
                self.updateStatusIcon()
                if nowTrusted && self.child?.isRunning == true {
                    self.restartService()
                    self.store.showBanner("辅助功能权限已生效，已自动重启服务", isError: false)
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openControlCenter()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if let win = notification.object as? NSWindow, win === controlWindow {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func bindStoreCallbacks() {
        store.onToggleService = { [weak self] in self?.changeState() }
        store.onRestartService = { [weak self] in self?.restartService() }
        store.onRequestAccessibility = { [weak self] in self?.requestAccessibility() }
        store.onToggleLogin = { [weak self] in self?.changeLogin() }
        store.onToggleBluetooth = { [weak self] in self?.changeBluetooth() }
        store.onToggleAndroidUsb = { [weak self] in self?.changeAndroidUsb() }
        store.onRefreshAll = { [weak self] in self?.refreshStoreSnapshot() }
        store.onSaveConfig = { [weak self] cfg in
            guard let self else {
                return .failure(NSError(domain: "LazyDeck", code: 1, userInfo: [NSLocalizedDescriptionKey: "应用状态不可用"]))
            }
            return self.saveEditableConfig(cfg)
        }
        store.onOpenConfigFile = { [weak self] in self?.openConfigFile() }
        store.onRevealConfigFile = { [weak self] in self?.reveal() }
    }

    @objc private func openControlCenter() {
        refreshStoreSnapshot()
        if controlWindow == nil {
            let hosting = NSHostingController(rootView: ControlCenterView(store: store))
            let win = NSWindow(contentViewController: hosting)
            win.title = "LazyDeck 控制中心"
            win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            win.setContentSize(NSSize(width: 780, height: 560))
            win.minSize = NSSize(width: 720, height: 500)
            win.center()
            win.isReleasedWhenClosed = false
            win.delegate = self
            controlWindow = win
        }
        NSApp.setActivationPolicy(.regular)
        controlWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func syncStoreRuntimeState() {
        let running = child?.isRunning == true
        store.isRunning = running
        store.lastExitCode = running ? nil : child?.terminationStatus
        store.activeSessions = activeSessions
        store.lastClientLabel = lastClientLabel
        store.accessibilityGranted = AXIsProcessTrusted()
        store.bleEnabled = bleEnabled
        store.androidUsbEnabled = androidUsbEnabled
        store.loginEnabled = (service.status == .enabled)
        store.loginNeedsApproval = (service.status == .requiresApproval)
    }

    private func refreshStoreSnapshot() {
        syncStoreRuntimeState()
        loadConfigIntoStore()
        loadRecentLogsIntoStore()
        refreshNetworkAndQRAsync()
    }

    private func refreshNetworkAndQRAsync() {
        let cfgPath = configURL.path
        guard let daemonURL = Bundle.main.url(forAuxiliaryExecutable: "lazydeck-daemon") else { return }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var host = ""
            var port = 19420
            var usbPort = 19421
            var name = ""

            if let infoData = Self.runHelper(daemonURL, args: ["--network-info", "--config", cfgPath]),
               let obj = try? JSONSerialization.jsonObject(with: infoData) as? [String: Any] {
                host = obj["host"] as? String ?? ""
                port = obj["port"] as? Int ?? 19420
                usbPort = obj["usbPort"] as? Int ?? 19421
                name = obj["name"] as? String ?? ""
            }

            let qr = Self.buildQRImage(daemonURL: daemonURL, configPath: cfgPath, targetSize: 320)

            DispatchQueue.main.async {
                guard let self else { return }
                if !host.isEmpty {
                    self.store.detectedHost = host
                    self.store.detectedPort = port
                    self.store.detectedUsbPort = usbPort
                    self.store.detectedName = name
                }
                self.store.qrImage = qr
            }
        }
    }

    private static func runHelper(_ executableURL: URL, args: [String]) -> Data? {
        let pipe = Pipe()
        let process = Process()
        process.executableURL = executableURL
        process.arguments = args
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? data : nil
        } catch {
            return nil
        }
    }

    private static func buildQRImage(daemonURL: URL, configPath: String, targetSize: Int) -> NSImage? {
        guard let raw = runHelper(daemonURL, args: ["--pairing-qr-only", "--config", configPath]) else {
            return nil
        }
        let rows = raw.split(separator: 10)
        let n = rows.count
        guard (21...177).contains(n),
              rows.allSatisfy({ $0.count == n && $0.allSatisfy { $0 == 48 || $0 == 49 } })
        else { return nil }
        let scale = max(2, targetSize / (n + 8))
        let side = (n + 8) * scale
        return NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor.black.setFill()
            for (y, row) in rows.enumerated() {
                for (x, bit) in row.enumerated() where bit == 49 {
                    NSRect(x: (x + 4) * scale, y: (y + 4) * scale, width: scale, height: scale).fill()
                }
            }
            return true
        }
    }

    private func loadRecentLogsIntoStore() {
        let logFile = logsFolder.appendingPathComponent("daemon.log")
        guard let content = try? String(contentsOf: logFile, encoding: .utf8) else {
            store.recentLogs = []
            return
        }
        let lines = content.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        store.recentLogs = Array(lines.suffix(45))
    }

    private func loadConfigIntoStore() {
        guard let raw = try? String(contentsOf: resolvedConfigURL, encoding: .utf8) else { return }
        var cfg = EditableConfig()
        var section = ""
        var groups: [ShortcutGroupSummary] = []
        var currentGroupId: String?
        var currentGroupName = ""
        var currentItems: [ShortcutItemSummary] = []

        var itemId: String?
        var itemLabel = ""
        var itemActionType = ""
        var itemDetail = ""

        func flushItem() {
            if let id = itemId, !id.isEmpty {
                currentItems.append(ShortcutItemSummary(
                    id: id,
                    label: itemLabel.isEmpty ? id : itemLabel,
                    actionType: itemActionType,
                    detail: itemDetail
                ))
            }
            itemId = nil
            itemLabel = ""
            itemActionType = ""
            itemDetail = ""
        }

        func flushGroup() {
            flushItem()
            if let gid = currentGroupId, !gid.isEmpty {
                groups.append(ShortcutGroupSummary(
                    id: gid,
                    name: currentGroupName.isEmpty ? gid : currentGroupName,
                    items: currentItems
                ))
            }
            currentGroupId = nil
            currentGroupName = ""
            currentItems = []
        }

        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let indent = line.prefix { $0 == " " }.count
            let headerNoComment = stripInlineComment(trimmed)

            if indent == 0 && headerNoComment.hasSuffix(":") {
                if section == "groups" { flushGroup() }
                section = String(headerNoComment.dropLast()).trimmingCharacters(in: .whitespaces)
                continue
            }

            if section == "server" {
                if let val = extractYamlValue(trimmed, key: "name") { cfg.serverName = unquote(val) }
                else if let val = extractYamlValue(trimmed, key: "lan_port"), let n = Int(val) { cfg.lanPort = n }
                else if let val = extractYamlValue(trimmed, key: "usb_mobile_port"), let n = Int(val) { cfg.usbPort = n }
                else if let val = extractYamlValue(trimmed, key: "enable_mdns") { cfg.enableMdns = (val.lowercased() == "true") }
                else if let val = extractYamlValue(trimmed, key: "enable_usbmux") { cfg.enableUsbmux = (val.lowercased() == "true") }
            } else if section == "touchpad" {
                if let val = extractYamlValue(trimmed, key: "default_sensitivity"), let d = Double(val) {
                    cfg.defaultSensitivity = d
                } else if let val = extractYamlValue(trimmed, key: "natural_scroll") {
                    cfg.naturalScroll = (val.lowercased() == "true")
                }
            } else if section == "groups" {
                if indent == 2 && trimmed.hasPrefix("- id:") {
                    flushGroup()
                    currentGroupId = unquote(String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                } else if indent == 4 && trimmed.hasPrefix("name:") {
                    currentGroupName = unquote(String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                } else if indent == 6 && trimmed.hasPrefix("- id:") {
                    flushItem()
                    itemId = unquote(String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                } else if indent == 8 && trimmed.hasPrefix("label:") {
                    itemLabel = unquote(String(trimmed.dropFirst(6)).trimmingCharacters(in: .whitespaces))
                } else if indent == 10 && trimmed.hasPrefix("type:") {
                    itemActionType = unquote(String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                } else if indent == 10 && trimmed.hasPrefix("keys:") {
                    itemDetail = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                } else if indent == 10 && trimmed.hasPrefix("command:") {
                    itemDetail = unquote(String(trimmed.dropFirst(8)).trimmingCharacters(in: .whitespaces))
                } else if indent == 10 && trimmed.hasPrefix("url:") {
                    itemDetail = unquote(String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces))
                }
            }
        }
        if section == "groups" { flushGroup() }

        store.savedConfig = cfg
        if !store.hasUnsavedChanges {
            store.config = cfg
        }
        store.groups = groups
    }

    private func stripInlineComment(_ s: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped = false
        for idx in s.indices {
            let ch = s[idx]
            if escaped {
                escaped = false
                continue
            }
            if ch == "\\" && inDouble {
                escaped = true
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "#" && !inSingle && !inDouble {
                return String(s[..<idx]).trimmingCharacters(in: .whitespaces)
            }
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private func extractYamlValue(_ trimmed: String, key: String) -> String? {
        let prefix = "\(key):"
        guard trimmed.hasPrefix(prefix) else { return nil }
        let rawVal = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        return stripInlineComment(rawVal)
    }

    private func unquote(_ s: String) -> String {
        if s.count >= 2 && ((s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'"))) {
            return String(s.dropFirst().dropLast())
        }
        return s
    }

    private func saveEditableConfig(_ newCfg: EditableConfig) -> Result<String, Error> {
        guard (1024...65535).contains(newCfg.lanPort), (1024...65535).contains(newCfg.usbPort) else {
            return .failure(NSError(domain: "LazyDeck", code: 2, userInfo: [NSLocalizedDescriptionKey: "端口号需在 1024 到 65535 之间"]))
        }
        guard newCfg.lanPort != newCfg.usbPort else {
            return .failure(NSError(domain: "LazyDeck", code: 3, userInfo: [NSLocalizedDescriptionKey: "局域网端口和 USB 端口不能相同"]))
        }
        let target = resolvedConfigURL
        guard let raw = try? String(contentsOf: target, encoding: .utf8) else {
            return .failure(NSError(domain: "LazyDeck", code: 4, userInfo: [NSLocalizedDescriptionKey: "无法读取 config.yaml"]))
        }

        let oldCfg = store.savedConfig
        let needsRestart = (
            oldCfg.serverName != newCfg.serverName ||
            oldCfg.lanPort != newCfg.lanPort ||
            oldCfg.usbPort != newCfg.usbPort ||
            oldCfg.enableMdns != newCfg.enableMdns ||
            oldCfg.enableUsbmux != newCfg.enableUsbmux
        )

        let escapedName = newCfg.serverName
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let formattedSens = String(format: "%.2f", newCfg.defaultSensitivity)

        var outLines: [String] = []
        var section = ""
        var seenServerSection = false
        var seenTouchpadSection = false
        var seenServerKeys = Set<String>()
        var seenTouchpadKeys = Set<String>()

        func flushMissingKeys(for finishedSection: String) {
            if finishedSection == "server" {
                if !seenServerKeys.contains("name") { outLines.append("  name: \"\(escapedName)\"") }
                if !seenServerKeys.contains("lan_port") { outLines.append("  lan_port: \(newCfg.lanPort)") }
                if !seenServerKeys.contains("usb_mobile_port") { outLines.append("  usb_mobile_port: \(newCfg.usbPort)") }
                if !seenServerKeys.contains("enable_mdns") { outLines.append("  enable_mdns: \(newCfg.enableMdns ? "true" : "false")") }
                if !seenServerKeys.contains("enable_usbmux") { outLines.append("  enable_usbmux: \(newCfg.enableUsbmux ? "true" : "false")") }
            } else if finishedSection == "touchpad" {
                if !seenTouchpadKeys.contains("default_sensitivity") { outLines.append("  default_sensitivity: \(formattedSens)") }
                if !seenTouchpadKeys.contains("natural_scroll") { outLines.append("  natural_scroll: \(newCfg.naturalScroll ? "true" : "false")") }
            }
        }

        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indent = line.prefix { $0 == " " }.count
            let headerNoComment = stripInlineComment(trimmed)
            if indent == 0 && !trimmed.isEmpty && !trimmed.hasPrefix("#") && headerNoComment.hasSuffix(":") {
                flushMissingKeys(for: section)
                section = String(headerNoComment.dropLast()).trimmingCharacters(in: .whitespaces)
                if section == "server" { seenServerSection = true }
                if section == "touchpad" { seenTouchpadSection = true }
                outLines.append(line)
                continue
            }

            if section == "server" && indent == 2 {
                if trimmed.hasPrefix("name:") {
                    seenServerKeys.insert("name")
                    outLines.append("  name: \"\(escapedName)\"")
                    continue
                } else if trimmed.hasPrefix("lan_port:") {
                    seenServerKeys.insert("lan_port")
                    outLines.append("  lan_port: \(newCfg.lanPort)")
                    continue
                } else if trimmed.hasPrefix("usb_mobile_port:") {
                    seenServerKeys.insert("usb_mobile_port")
                    outLines.append("  usb_mobile_port: \(newCfg.usbPort)")
                    continue
                } else if trimmed.hasPrefix("enable_mdns:") {
                    seenServerKeys.insert("enable_mdns")
                    outLines.append("  enable_mdns: \(newCfg.enableMdns ? "true" : "false")")
                    continue
                } else if trimmed.hasPrefix("enable_usbmux:") {
                    seenServerKeys.insert("enable_usbmux")
                    outLines.append("  enable_usbmux: \(newCfg.enableUsbmux ? "true" : "false")")
                    continue
                }
            } else if section == "touchpad" && indent == 2 {
                if trimmed.hasPrefix("default_sensitivity:") {
                    seenTouchpadKeys.insert("default_sensitivity")
                    outLines.append("  default_sensitivity: \(formattedSens)")
                    continue
                } else if trimmed.hasPrefix("natural_scroll:") {
                    seenTouchpadKeys.insert("natural_scroll")
                    outLines.append("  natural_scroll: \(newCfg.naturalScroll ? "true" : "false")")
                    continue
                }
            }
            outLines.append(line)
        }
        flushMissingKeys(for: section)
        if !seenServerSection {
            outLines.append("server:")
            flushMissingKeys(for: "server")
        }
        if !seenTouchpadSection {
            outLines.append("touchpad:")
            flushMissingKeys(for: "touchpad")
        }

        let updated = outLines.joined(separator: "\n")
        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("lazydeck-validate-\(UUID().uuidString).yaml")
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        do {
            try updated.write(to: tmpFile, atomically: true, encoding: .utf8)
            if let daemonURL = Bundle.main.url(forAuxiliaryExecutable: "lazydeck-daemon") {
                if Self.runHelper(daemonURL, args: ["--validate", "--config", tmpFile.path]) == nil {
                    return .failure(NSError(domain: "LazyDeck", code: 5, userInfo: [NSLocalizedDescriptionKey: "配置校验未通过，未写入文件"]))
                }
            }
            try updated.write(to: target, atomically: true, encoding: .utf8)
        } catch {
            return .failure(error)
        }

        store.savedConfig = newCfg
        store.config = newCfg
        if needsRestart && child?.isRunning == true {
            restartService()
            return .success("配置已保存并自动重启服务，二维码与网络参数已更新")
        } else {
            refreshNetworkAndQRAsync()
            return .success("配置已保存，守护进程将在 250ms 内自动热同步至 iPhone")
        }
    }

    private func updateStatusIcon() {
        let running = child?.isRunning == true
        let trusted = AXIsProcessTrusted()
        let symbolName: String
        if !running {
            symbolName = "rectangle.and.hand.point.up.left"
        } else if activeSessions > 0 {
            symbolName = "rectangle.and.hand.point.up.left.filled"
        } else {
            symbolName = "rectangle.and.hand.point.up.left"
        }
        let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "LazyDeck")
            ?? NSImage(systemSymbolName: "gamecontroller", accessibilityDescription: "LazyDeck")
        img?.isTemplate = true
        item.button?.image = img
        item.button?.appearsDisabled = !running
        if !trusted {
            item.button?.toolTip = "LazyDeck — 请点击菜单授予辅助功能权限"
        } else if activeSessions > 0 && !lastClientLabel.isEmpty {
            item.button?.toolTip = "LazyDeck — 已连接 \(lastClientLabel)"
        } else {
            item.button?.toolTip = running ? "LazyDeck — 等待 iPhone 连接" : "LazyDeck — 已停止"
        }
        syncStoreRuntimeState()
    }

    func menuWillOpen(_ menu: NSMenu) {
        let running = child?.isRunning == true
        if running {
            if activeSessions > 0 && !lastClientLabel.isEmpty {
                status.title = "LazyDeck · 已连接 \(lastClientLabel)"
            } else {
                status.title = "LazyDeck · 运行中（等待连接）"
            }
        } else {
            status.title = "LazyDeck · 已停止"
            if let child { status.title += " (退出码 \(child.terminationStatus))" }
        }

        let trusted = AXIsProcessTrusted()
        permission.title = trusted ? "辅助功能权限：已就绪" : "⚠️ 授予辅助功能权限（鼠标与快捷键必选）…"
        permission.isEnabled = !trusted

        pairing.isEnabled = running
        restartItem.isEnabled = running
        editConfig.isEnabled = FileManager.default.fileExists(atPath: resolvedConfigURL.path)
        bluetooth.state = bleEnabled ? .on : .off
        androidUsb.state = androidUsbEnabled ? .on : .off
        toggle.title = running ? "停止服务" : "启动服务"
        login.title = service.status == .requiresApproval ? "登录时启动（待系统批准）" : "登录时启动"
        login.state = service.status == .enabled ? .on : (service.status == .requiresApproval ? .mixed : .off)
        updateStatusIcon()
    }

    @objc private func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.syncStoreRuntimeState()
        }
    }

    @objc private func changeBluetooth() {
        do {
            if bleEnabled { try FileManager.default.removeItem(at: marker) }
            else { try Data().write(to: marker, options: .withoutOverwriting) }
            if child?.isRunning == true {
                restartService()
            } else {
                syncStoreRuntimeState()
            }
        } catch { NSAlert(error: error).runModal() }
    }

    @objc private func changeAndroidUsb() {
        do {
            try ensureSupportDirectoryAndConfig()
            if androidUsbEnabled { try FileManager.default.removeItem(at: androidUsbMarker) }
            else { try Data().write(to: androidUsbMarker, options: .withoutOverwriting) }
            if child?.isRunning == true {
                restartService()
                store.showBanner(
                    androidUsbEnabled
                        ? "已开启 Android USB 自动映射 (adb)，服务已重启"
                        : "已关闭 Android USB 自动映射，服务已重启",
                    isError: false
                )
            } else {
                syncStoreRuntimeState()
            }
        } catch { NSAlert(error: error).runModal() }
    }

    @objc private func showPairing() {
        let alert = NSAlert()
        alert.messageText = "使用 iPhone LazyDeck 扫码配对"
        alert.informativeText = "扫码一次自动记住 Mac，支持 USB 插线、AWDL 近场直连与局域网无缝切换。\n二维码含配对密钥，请勿外泄。"
        if let daemonURL = Bundle.main.url(forAuxiliaryExecutable: "lazydeck-daemon"),
           let img = Self.buildQRImage(daemonURL: daemonURL, configPath: configURL.path, targetSize: 360) {
            let view = NSImageView(frame: NSMakeRect(0, 0, img.size.width, img.size.height))
            view.image = img
            alert.accessoryView = view
        } else {
            alert.messageText = "无法生成配对二维码"
            alert.informativeText = "请检查 config.yaml 格式后重新启动服务。"
        }
        alert.addButton(withTitle: "完成")
        alert.window.sharingType = .none
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func changeLogin() {
        do {
            switch service.status {
            case .enabled, .requiresApproval: try service.unregister()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
            syncStoreRuntimeState()
        } catch { NSAlert(error: error).runModal() }
    }

    @objc private func openConfigFile() {
        let resolved = resolvedConfigURL
        if FileManager.default.fileExists(atPath: resolved.path) {
            NSWorkspace.shared.open(resolved)
        } else {
            NSWorkspace.shared.open(folder)
        }
    }

    @objc private func reveal() {
        let resolved = resolvedConfigURL
        if FileManager.default.fileExists(atPath: resolved.path) {
            NSWorkspace.shared.activateFileViewerSelecting([resolved])
        } else {
            NSWorkspace.shared.open(folder)
        }
    }

    @objc private func changeState() {
        if child?.isRunning == true { stop() } else { start() }
        updateStatusIcon()
        refreshNetworkAndQRAsync()
    }

    @objc private func restartService() {
        stop()
        start()
        updateStatusIcon()
        refreshNetworkAndQRAsync()
    }

    private func ensureSupportDirectoryAndConfig() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: logsFolder, withIntermediateDirectories: true)

        let defaultCfg = folder.appendingPathComponent("config.yaml")
        if !fm.fileExists(atPath: defaultCfg.path) {
            let repoCandidate = Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("desktop/config.yaml")
            if fm.fileExists(atPath: repoCandidate.path) {
                try? fm.createSymbolicLink(at: defaultCfg, withDestinationURL: repoCandidate)
            }
        }
    }

    private func handleDaemonOutput(_ data: Data) {
        logRawBuffer.append(data)
        let logFile = logsFolder.appendingPathComponent("daemon.log")
        if let fh = try? FileHandle(forWritingTo: logFile) {
            let end = (try? fh.seekToEnd()) ?? 0
            if end > 262_144 {
                try? fh.truncate(atOffset: 0)
                try? fh.seek(toOffset: 0)
            }
            try? fh.write(contentsOf: data)
            try? fh.close()
        } else {
            try? data.write(to: logFile)
        }

        while let nl = logRawBuffer.firstIndex(of: 0x0A) {
            let lineData = logRawBuffer[..<nl]
            logRawBuffer.removeSubrange(...nl)
            let line = String(decoding: lineData, as: UTF8.self)
            if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                store.recentLogs.append(line)
                if store.recentLogs.count > 60 {
                    store.recentLogs.removeFirst(store.recentLogs.count - 60)
                }
            }
            parseDaemonLogLine(line)
        }
    }

    private func extractField(_ key: String, in line: String) -> String? {
        guard let range = line.range(of: "\(key)=") else { return nil }
        let rest = line[range.upperBound...]
        if rest.first == "\"" {
            let inner = rest.dropFirst()
            if let endQuote = inner.firstIndex(of: "\"") {
                return String(inner[..<endQuote])
            }
        }
        let token = rest.prefix { !$0.isWhitespace }
        return token.isEmpty ? nil : String(token)
    }

    private func parseDaemonLogLine(_ line: String) {
        if let n = extractField("legacy_sessions", in: line).flatMap(Int.init) {
            store.legacySessions = max(0, n)
        }
        if line.contains("client authenticated") {
            if let n = extractField("active_sessions", in: line).flatMap(Int.init) {
                activeSessions = n
            } else {
                activeSessions += 1
            }
            let client = extractField("client", in: line) ?? "iPhone"
            let channel = extractField("channel", in: line) ?? ""
            lastClientLabel = channel.isEmpty ? client : "\(client) (\(channel))"
            updateStatusIcon()
        } else if line.contains("authenticated session closed") {
            if let n = extractField("active_sessions", in: line).flatMap(Int.init) {
                activeSessions = max(0, n)
            } else {
                activeSessions = max(0, activeSessions - 1)
            }
            if activeSessions == 0 {
                lastClientLabel = ""
            }
            updateStatusIcon()
        } else if line.contains("config.yaml hot-reloaded") {
            loadConfigIntoStore()
        }
    }

    private func start() {
        do {
            try ensureSupportDirectoryAndConfig()
            activeSessions = 0
            lastClientLabel = ""
            logRawBuffer.removeAll(keepingCapacity: true)

            let pipe = Pipe()
            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                DispatchQueue.main.async {
                    self?.handleDaemonOutput(data)
                }
            }
            logPipe = pipe

            let process = Process()
            process.executableURL = Bundle.main.url(forAuxiliaryExecutable: "lazydeck-daemon")
            process.currentDirectoryURL = folder
            var env = ProcessInfo.processInfo.environment
            env["NO_COLOR"] = "1"
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let extraPaths = [
                "\(home)/.local/bin",
                "\(home)/Library/Android/sdk/platform-tools",
                "/opt/homebrew/bin",
                "/usr/local/bin",
            ]
            let currentPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            env["PATH"] = (extraPaths + [currentPath]).joined(separator: ":")
            process.environment = env

            var args = ["--config", configURL.path, "--no-qr"]
            if bleEnabled {
                args.append("--ble")
            }
            if androidUsbEnabled {
                args.append("--android-usb")
            }
            process.arguments = args
            process.standardOutput = pipe
            process.standardError = pipe
            process.terminationHandler = { [weak self, weak process] _ in
                DispatchQueue.main.async {
                    guard let self = self, let proc = process, self.child === proc else { return }
                    self.activeSessions = 0
                    self.lastClientLabel = ""
                    self.updateStatusIcon()
                }
            }
            try process.run()
            child = process
            updateStatusIcon()
        } catch { NSAlert(error: error).runModal() }
    }

    private func stop() {
        logPipe?.fileHandleForReading.readabilityHandler = nil
        logPipe = nil
        activeSessions = 0
        lastClientLabel = ""
        guard let process = child else { return }
        child = nil
        if process.isRunning {
            process.interrupt()
            for _ in 0..<40 where process.isRunning { usleep(25000) }
            if process.isRunning {
                process.terminate()
                for _ in 0..<40 where process.isRunning { usleep(25000) }
            }
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { stop() }
}

@main
enum LazyDeckAppMain {
    static func main() {
        let app = NSApplication.shared
        let tray = Tray()
        app.delegate = tray
        app.run()
    }
}
