import AppKit
import GeminiWebCoreKit
import SwiftUI

private enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case access
    case updates
    case advanced

    var id: String { rawValue }

    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .general: return lang.text(zh: "通用", en: "General")
        case .access: return lang.text(zh: "授权与凭据", en: "Auth & Access")
        case .updates: return lang.text(zh: "更新与签名", en: "Updates")
        case .advanced: return lang.text(zh: "高级", en: "Advanced")
        }
    }
}

struct SettingsView: View {
    @Bindable var store: AppStore
    var embeddedInShell: Bool = false
    @AppStorage("geminiStudioAppearance") private var appearanceRaw: String = GeminiAppearanceMode.system.rawValue
    @AppStorage("geminiStudioLanguage") private var languageRaw: String = AppLanguageMode.system.rawValue
    @State private var selectedTab: SettingsTab = .general
    @State private var draftBaseURL: String = ""
    @State private var draftAPIKey: String = ""
    @State var copiedSigningCmd: Bool = false
    @State private var showLanguagePopover: Bool = false
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.studioLang) var lang

    private var appearanceMode: GeminiAppearanceMode {
        GeminiAppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    private var languageMode: AppLanguageMode {
        AppLanguageMode(rawValue: languageRaw) ?? .system
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !embeddedInShell {
                    GeminiPageHeader(
                        title: lang.text(zh: "设置与授权", en: "Settings & Access")
                    )
                }

                Picker("", selection: $selectedTab) {
                    ForEach(SettingsTab.allCases) { tab in
                        Text(tab.title(in: lang)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)

                switch selectedTab {
                case .general:
                    appearanceLanguageCard
                case .access:
                    PermissionsView(store: store, embedded: true)
                case .updates:
                    appUpdatesCard
                case .advanced:
                    connectionCard
                    diagnosticsCard
                }
            }
            .frame(maxWidth: 920, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .onAppear {
            draftBaseURL = store.gatewayBaseURL
            draftAPIKey = store.apiKey
            store.refreshLaunchAtLoginState()
        }
    }

    private var appearanceLanguageCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        return SectionCard(
            title: lang.text(zh: "外观与语言", en: "Appearance & Language"),
            subtitle: lang.text(
                zh: "切换浅色/深色主题与界面语言，实时生效且无需重启。",
                en: "Switch Light/Dark appearance and UI language live without restarting."
            )
        ) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lang.text(zh: "外观主题", en: "Theme"))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Text(lang.text(zh: "默认跟随 macOS 系统外观", en: "Follows macOS system appearance by default"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(GeminiAppearanceMode.allCases) { mode in
                            let active = appearanceMode == mode
                            Button {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                    appearanceRaw = mode.rawValue
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: mode.symbol)
                                        .font(.system(size: 11.5))
                                    Text(mode.label(in: lang))
                                        .font(.system(size: 12, weight: active ? .medium : .regular))
                                }
                                .foregroundStyle(active ? palette.pillActiveText : palette.textSecondary)
                                .padding(.horizontal, 11)
                                .frame(height: 28)
                                .background(active ? palette.pillActive : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(palette.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.5))
                }
                .padding(.vertical, 10)

                Divider().overlay(palette.dividerSubtle)

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lang.text(zh: "界面语言", en: "Interface Language"))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Text(lang.text(zh: "控制侧边栏、菜单栏与权限引导提示语言", en: "Applies across sidebar, menu bar popover, and permission guide"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    Button {
                        showLanguagePopover.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                                .font(.system(size: 12))
                            Text(languageMode.displayName(in: lang))
                                .font(.system(size: 12.5, weight: .medium))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.textTertiary)
                        }
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(palette.surfaceElevated, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .popover(isPresented: $showLanguagePopover, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            languageOptionRow(mode: .system, palette: palette)
                            Divider().overlay(palette.dividerSubtle).padding(.vertical, 4)
                            ForEach(AppLanguageMode.allCases.filter { $0 != .system }) { mode in
                                languageOptionRow(mode: mode, palette: palette)
                            }
                        }
                        .padding(8)
                        .frame(minWidth: 180)
                    }
                }
                .padding(.vertical, 10)

                Divider().overlay(palette.dividerSubtle)

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lang.text(zh: "登录时自动启动 Studio", en: "Launch Studio at Login"))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Text(lang.text(zh: "系统启动", en: "Startup"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { store.launchAtLoginEnabled },
                            set: { newValue in
                                store.setLaunchAtLogin(newValue)
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                .padding(.vertical, 10)
            }
        }
    }

    private func languageOptionRow(mode: AppLanguageMode, palette: GeminiPalette) -> some View {
        let selected = languageMode == mode
        return Button {
            languageRaw = mode.rawValue
            showLanguagePopover = false
        } label: {
            HStack(spacing: 8) {
                Image(systemName: selected ? "checkmark" : "")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.blue)
                    .frame(width: 14)
                Text(mode.displayName(in: lang))
                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var isDraftBaseURLValid: Bool {
        AppStore.isValidGatewayURL(draftBaseURL)
    }

    private var hasUnsavedConnectionChanges: Bool {
        draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines) != store.gatewayBaseURL
            || draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines) != store.apiKey
    }

    var currentStudioVersionFallback: String {
        if Bundle.main.bundleIdentifier == UpdateService.expectedBundleID,
           let bundleVer = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !bundleVer.isEmpty {
            return bundleVer
        }
        return store.studioAppVersion
    }

    private var connectionCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        return SectionCard(
            title: lang.text(zh: "控制平面与远程连接", en: "Control Plane & Remote Connection"),
            subtitle: lang.text(
                zh: "支持本地 127.0.0.1、局域网 http://<LAN-IP>:18090 / *.local 或 HTTPS 反向代理。",
                en: "Supports local 127.0.0.1, LAN http://<LAN-IP>:18090 / *.local, or HTTPS reverse proxies."
            ),
            trailing: {
                StatusBadge(
                    text: !store.isGatewayOnline
                        ? lang.text(zh: "离线", en: "Offline")
                        : (isDegraded ? lang.text(zh: "需关注", en: "Degraded") : lang.text(zh: "已连接", en: "Connected")),
                    tone: !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
                )
            }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Text(lang.text(zh: "网关地址", en: "Gateway URL"))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 96, alignment: .leading)
                    TextField("http://127.0.0.1:18090", text: $draftBaseURL)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5, design: .monospaced))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(palette.surfaceElevated, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines), forType: .string)
                        store.showBanner(lang.text(zh: "已复制网关地址", en: "Copied gateway URL"))
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.geminiTonalCompact)
                    .help(lang.text(zh: "复制网关地址", en: "Copy Gateway URL"))
                }
                HStack(spacing: 14) {
                    Text(lang.text(zh: "API 密钥", en: "API Key"))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 96, alignment: .leading)
                    SecureField(
                        lang.text(
                            zh: "可选（仅在配置 GEMINI_GATEWAY_API_KEY 时需要）",
                            en: "Optional (when GEMINI_GATEWAY_API_KEY is set)"
                        ),
                        text: $draftAPIKey
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(palette.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
                }
                HStack(spacing: 10) {
                    if !isDraftBaseURLValid {
                        Text(
                            lang.text(
                                zh: "地址必须以 http:// 或 https:// 开头并包含有效主机名",
                                en: "URL must start with http:// or https:// and include a valid host"
                            )
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.warning)
                    }
                    Spacer()
                    Button(lang.text(zh: "保存并重连", en: "Save & Reconnect")) {
                        store.gatewayBaseURL = draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.apiKey = draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        Task { await store.refreshAll() }
                    }
                    .buttonStyle(.geminiPrimary)
                    .disabled(!isDraftBaseURLValid)
                }
            }
        }
    }
}
