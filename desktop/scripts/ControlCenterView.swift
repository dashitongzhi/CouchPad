import AppKit
import SwiftUI

struct ShortcutItemSummary: Identifiable, Hashable {
    let id: String
    let label: String
    let actionType: String
    let detail: String
}

struct ShortcutGroupSummary: Identifiable, Hashable {
    let id: String
    let name: String
    let items: [ShortcutItemSummary]
}

struct EditableConfig: Equatable {
    var serverName: String = ""
    var lanPort: Int = 19420
    var usbPort: Int = 19421
    var enableMdns: Bool = true
    var enableUsbmux: Bool = true
    var defaultSensitivity: Double = 1.4
    var naturalScroll: Bool = true
}

enum SidebarTab: String, CaseIterable, Identifiable {
    case overview = "连接与配对"
    case settings = "触控与服务"
    case shortcuts = "快捷键与日志"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .overview: return "antenna.radiowaves.left.and.right"
        case .settings: return "slider.horizontal.3"
        case .shortcuts: return "command"
        }
    }
}

final class LazyDeckStore: ObservableObject {
    @Published var isRunning: Bool = false
    @Published var lastExitCode: Int32? = nil
    @Published var activeSessions: Int = 0
    @Published var legacySessions: Int = 0
    @Published var lastClientLabel: String = ""
    @Published var accessibilityGranted: Bool = false
    @Published var loginEnabled: Bool = false
    @Published var loginNeedsApproval: Bool = false
    @Published var bleEnabled: Bool = false
    @Published var androidUsbEnabled: Bool = false

    @Published var detectedHost: String = "检测中…"
    @Published var detectedPort: Int = 19420
    @Published var detectedUsbPort: Int = 19421
    @Published var detectedName: String = ""
    @Published var qrImage: NSImage? = nil

    @Published var config: EditableConfig = EditableConfig()
    @Published var savedConfig: EditableConfig = EditableConfig()
    @Published var groups: [ShortcutGroupSummary] = []
    @Published var recentLogs: [String] = []
    @Published var statusBanner: String? = nil
    @Published var statusBannerIsError: Bool = false

    var onToggleService: (() -> Void)?
    var onRestartService: (() -> Void)?
    var onRequestAccessibility: (() -> Void)?
    var onToggleLogin: (() -> Void)?
    var onToggleBluetooth: (() -> Void)?
    var onToggleAndroidUsb: (() -> Void)?
    var onRefreshAll: (() -> Void)?
    var onSaveConfig: ((EditableConfig) -> Result<String, Error>)?
    var onOpenConfigFile: (() -> Void)?
    var onRevealConfigFile: (() -> Void)?

    var hasUnsavedChanges: Bool {
        config != savedConfig
    }

    func showBanner(_ text: String, isError: Bool = false) {
        statusBanner = text
        statusBannerIsError = isError
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
            if self?.statusBanner == text {
                self?.statusBanner = nil
            }
        }
    }
}

struct ControlCenterView: View {
    @ObservedObject var store: LazyDeckStore
    @State private var selectedTab: SidebarTab = .overview
    @State private var copiedAddress = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 740, minHeight: 520)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var buildLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "\(version) (\(build)) · 支持 v2"
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.and.hand.point.up.left.filled")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(store.isRunning ? Color.accentColor : Color.secondary)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text("LazyDeck")
                        .font(.system(size: 15, weight: .semibold))
                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusDotColor)
                            .frame(width: 7, height: 7)
                        Text(sidebarStatusText)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 16)
            .padding(.bottom, 12)

            ForEach(SidebarTab.allCases) { tab in
                Button {
                    selectedTab = tab
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 18)
                        Text(tab.rawValue)
                            .font(.system(size: 13, weight: selectedTab == tab ? .semibold : .regular))
                        Spacer()
                        if tab == .settings && store.hasUnsavedChanges {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selectedTab == tab ? Color.accentColor.opacity(0.14) : Color.clear)
                    )
                    .foregroundStyle(selectedTab == tab ? Color.accentColor : Color.primary)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
            }

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                Divider()
                HStack(spacing: 8) {
                    Button {
                        store.onToggleService?()
                    } label: {
                        Label(store.isRunning ? "停止" : "启动", systemImage: store.isRunning ? "stop.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)

                    Button {
                        store.onRestartService?()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("重启守护进程")
                    .controlSize(.small)
                    .disabled(!store.isRunning)
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
        }
        .frame(width: 192)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    @ViewBuilder
    private var detailPane: some View {
        VStack(spacing: 0) {
            if store.isRunning && store.legacySessions > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                    Text("当前有旧版连接未加密，建议更新手机端。")
                    Spacer()
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(Color.orange.opacity(0.13))
                Divider()
            }
            if let banner = store.statusBanner {
                HStack(spacing: 8) {
                    Image(systemName: store.statusBannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    Text(banner)
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(store.statusBannerIsError ? Color.red : Color.green)
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(
                    (store.statusBannerIsError ? Color.red : Color.green).opacity(0.1)
                )
                Divider()
            }

            switch selectedTab {
            case .overview:
                overviewTab
            case .settings:
                settingsTab
            case .shortcuts:
                shortcutsTab
            }
        }
    }

    private var overviewTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Status & Network Card
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("连接状态", systemImage: "dot.radiowaves.left.and.right")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Button {
                                store.onRefreshAll?()
                            } label: {
                                Label("刷新", systemImage: "arrow.clockwise")
                                    .font(.system(size: 11))
                            }
                            .controlSize(.small)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            infoRow("服务状态", store.isRunning ? (store.activeSessions > 0 ? "已连接 · \(store.lastClientLabel)" : "运行中（等待手机连接）") : "已停止")
                            infoRow("本机版本", buildLabel)
                            if store.activeSessions > 0 {
                                infoRow("连接协议", store.legacySessions == 0 ? "v2 · 已加密" : (store.legacySessions == store.activeSessions ? "v1 · 旧版未加密" : "v1 与 v2 · 部分未加密"))
                            }
                            infoRow("局域网地址", "\(store.detectedHost):\(store.detectedPort)")
                            infoRow("USB 直连端口", "127.0.0.1:\(store.detectedUsbPort)")
                            infoRow("主机名称", store.detectedName.isEmpty ? Host.current().localizedName ?? "Mac" : store.detectedName)
                        }

                        HStack(spacing: 8) {
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("\(store.detectedHost):\(store.detectedPort)", forType: .string)
                                copiedAddress = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                                    copiedAddress = false
                                }
                            } label: {
                                Label(copiedAddress ? "已复制地址" : "复制局域网地址", systemImage: copiedAddress ? "checkmark" : "doc.on.doc")
                            }
                            .controlSize(.small)
                            .disabled(store.detectedHost.isEmpty || store.detectedHost == "检测中…")
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(cardBackground)

                    // QR Card
                    VStack(spacing: 10) {
                        Text("iPhone 扫码配对")
                            .font(.system(size: 13, weight: .semibold))

                        if let img = store.qrImage {
                            Image(nsImage: img)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 158, height: 158)
                                .padding(8)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                        } else {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.secondary.opacity(0.12))
                                .frame(width: 174, height: 174)
                                .overlay(
                                    Text("未生成二维码")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                )
                        }

                        Text("自动包含真实局域网 IP\n支持 USB / AWDL / LAN")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(16)
                    .frame(width: 214)
                    .background(cardBackground)
                }

                // System Permissions & Startup Card
                VStack(alignment: .leading, spacing: 12) {
                    Label("系统权限与运行项", systemImage: "checkmark.shield")
                        .font(.system(size: 13, weight: .semibold))

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("辅助功能权限")
                                .font(.system(size: 13, weight: .medium))
                            Text(store.accessibilityGranted ? "已授权，鼠标移动、点击与全局快捷键正常工作" : "未授权：请授权以允许手机控制 Mac 指针与快捷键")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if store.accessibilityGranted {
                            Label("已就绪", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.green)
                        } else {
                            Button("前往授权…") {
                                store.onRequestAccessibility?()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("登录时自动启动")
                                .font(.system(size: 13, weight: .medium))
                            Text(store.loginNeedsApproval ? "需要在「系统设置 → 通用 → 登录项」中允许 LazyDeck" : "开机后自动在菜单栏运行，无需手动启动服务")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { store.loginEnabled || store.loginNeedsApproval },
                            set: { _ in store.onToggleLogin?() }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("蓝牙备用通道 (BLE)")
                                .font(.system(size: 13, weight: .medium))
                            Text("无 Wi-Fi 且未插线时作为低功耗备用通道（更改后自动重启服务）")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { store.bleEnabled },
                            set: { _ in store.onToggleBluetooth?() }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }
                .padding(16)
                .background(cardBackground)
            }
            .padding(20)
        }
    }

    private var settingsTab: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Touchpad Card
                    VStack(alignment: .leading, spacing: 14) {
                        Label("触控板手感（保存后 250ms 热同步至 iPhone）", systemImage: "hand.draw")
                            .font(.system(size: 13, weight: .semibold))

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("默认指针灵敏度")
                                    .font(.system(size: 13))
                                Spacer()
                                Text(String(format: "%.2fx", store.config.defaultSensitivity))
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                                    .foregroundStyle(Color.accentColor)
                            }
                            HStack(spacing: 10) {
                                Text("0.5x").font(.caption).foregroundStyle(.secondary)
                                Slider(value: $store.config.defaultSensitivity, in: 0.5...3.0, step: 0.05)
                                Text("3.0x").font(.caption).foregroundStyle(.secondary)
                                Button("默认") {
                                    store.config.defaultSensitivity = 1.4
                                }
                                .controlSize(.small)
                            }
                        }

                        Divider()

                        Toggle(isOn: $store.config.naturalScroll) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("自然滚动方向")
                                    .font(.system(size: 13))
                                Text("双指上滑时内容向上滚动，与 macOS 触控板习惯一致")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.switch)
                    }
                    .padding(16)
                    .background(cardBackground)

                    // Network & Server Card
                    VStack(alignment: .leading, spacing: 14) {
                        Label("服务与网络通道（修改端口或通道开关后自动重启生效）", systemImage: "network")
                            .font(.system(size: 13, weight: .semibold))

                        HStack {
                            Text("电脑显示名称")
                                .font(.system(size: 13))
                                .frame(width: 120, alignment: .leading)
                            TextField("留空自动使用本机名称", text: $store.config.serverName)
                                .textFieldStyle(.roundedBorder)
                        }

                        HStack(spacing: 16) {
                            HStack {
                                Text("局域网端口")
                                    .font(.system(size: 13))
                                    .frame(width: 120, alignment: .leading)
                                TextField("19420", value: $store.config.lanPort, format: .number.grouping(.never))
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 100)
                            }
                            HStack {
                                Text("USB 端口")
                                    .font(.system(size: 13))
                                TextField("19421", value: $store.config.usbPort, format: .number.grouping(.never))
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 100)
                            }
                            Spacer()
                        }

                        Divider()

                        Toggle(isOn: $store.config.enableMdns) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("局域网 Bonjour / mDNS 广播")
                                    .font(.system(size: 13))
                                Text("自动过滤 Clash/VPN 虚拟网卡，向局域网广播真实物理 IP（\(store.detectedHost)）")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.switch)

                        Toggle(isOn: $store.config.enableUsbmux) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("USB 插线零延迟直连 (iPhone / usbmuxd)")
                                    .font(.system(size: 13))
                                Text("插上数据线后自动建立最高优先级通道，绕过路由器波动")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.switch)

                        Divider()

                        Toggle(isOn: Binding(
                            get: { store.androidUsbEnabled },
                            set: { _ in store.onToggleAndroidUsb?() }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Android USB 自动映射 (adb)")
                                    .font(.system(size: 13))
                                Text("自动探测 adb 并维护反向映射端口（需授权单台 Android 设备 USB 调试，切换后立即重启生效）")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.switch)
                    }
                    .padding(16)
                    .background(cardBackground)
                }
                .padding(20)
            }

            Divider()
            HStack {
                if store.hasUnsavedChanges {
                    Text("有未保存的更改")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                } else {
                    Text("所有设置已与 config.yaml 同步")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("还原") {
                    store.config = store.savedConfig
                }
                .disabled(!store.hasUnsavedChanges)

                Button("保存并应用") {
                    if let res = store.onSaveConfig?(store.config) {
                        switch res {
                        case .success(let msg):
                            store.showBanner(msg, isError: false)
                        case .failure(let err):
                            store.showBanner(err.localizedDescription, isError: true)
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!store.hasUnsavedChanges)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        }
    }

    private var shortcutsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("三栏快捷键配置")
                            .font(.system(size: 14, weight: .semibold))
                        Text("修改 config.yaml 保存后 250ms 自动热重载并推送到 iPhone")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("编辑 config.yaml") {
                        store.onOpenConfigFile?()
                    }
                    .controlSize(.small)
                    Button("在访达中显示") {
                        store.onRevealConfigFile?()
                    }
                    .controlSize(.small)
                    Button {
                        store.onRefreshAll?()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .controlSize(.small)
                }

                ForEach(store.groups) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(group.name)
                                .font(.system(size: 13, weight: .semibold))
                            Text(group.id)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(group.items.count) 项")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                            ForEach(group.items) { item in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.label)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Text(item.detail.isEmpty ? item.actionType : item.detail)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color(nsColor: .windowBackgroundColor))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                                )
                            }
                        }
                    }
                    .padding(14)
                    .background(cardBackground)
                }

                // Live Daemon Log Card
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("守护进程实时日志", systemImage: "terminal")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button("复制日志") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(store.recentLogs.joined(separator: "\n"), forType: .string)
                            store.showBanner("已复制最近日志", isError: false)
                        }
                        .controlSize(.small)
                        .disabled(store.recentLogs.isEmpty)
                    }

                    ScrollView {
                        Text(store.recentLogs.isEmpty ? "暂无日志输出" : store.recentLogs.joined(separator: "\n"))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: 120)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                }
                .padding(14)
                .background(cardBackground)
            }
            .padding(20)
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .textSelection(.enabled)
            Spacer()
        }
    }

    private var statusDotColor: Color {
        if !store.isRunning { return .red }
        return store.activeSessions > 0 ? .green : .orange
    }

    private var sidebarStatusText: String {
        if !store.isRunning { return "服务已停止" }
        if store.activeSessions > 0 { return "已连 \(store.lastClientLabel)" }
        return "等待连接"
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}
