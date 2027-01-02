import AppKit
import GeminiWebCoreKit
import SwiftUI

struct PermissionsView: View {
    @Bindable var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            macOSPermissionsOverviewCard
            cookieAuthCard
        }
        .frame(maxWidth: 960, alignment: .leading).frame(maxWidth: .infinity)
    }

    private var macOSPermissionsOverviewCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let perms = store.permissions
        let signingOK = store.updateStatus?.signing.isStableSigned == true
        let axOK = perms?.accessibilityTrusted ?? store.isPermissionGranted(.accessibility)
        let fdaOK = perms?.chromeCookiesReadable ?? store.isPermissionGranted(.fullDiskAccess)
        let usingHost = store.isApproverUsingStudioHost
        let trusted = store.updateStatus?.signing.authority ?? lang.text(zh: "受信任证书", en: "Trusted")
        let appPath = ((perms?.appBundlePath ?? "Gemini Web Studio.app") as NSString).abbreviatingWithTildeInPath

        let rows: [(String, String, StatusTone)] = [
            (
                lang.text(zh: "1. 持久化代码签名", en: "1. Persistent Code Signing"),
                signingOK ? lang.text(zh: "已启用（\(trusted)）— 后续热更新会自动保留系统权限。", en: "Active (\(trusted)) — preserved automatically across hot updates.")
                    : lang.text(zh: "当前为临时签名 — 请前往「设置与更新」配置本地持久化证书。", en: "Ad-hoc signed — configure a local persistent certificate in Settings & Updates."),
                signingOK ? .positive : .neutral
            ),
            (
                lang.text(zh: "2. 辅助功能（系统与 App 保护覆盖）", en: "2. Accessibility (System & App Protection)"),
                axOK ? lang.text(zh: "已为 \(appPath) 批准。", en: "Granted for \(appPath).")
                    : lang.text(zh: "尚未批准 — 点击「批准辅助功能」弹出底部拖拽条，直接向上拖入列表即可。", en: "Not granted yet — click Grant Accessibility to open the docked drag bar and drag straight up."),
                axOK ? .positive : .warning
            ),
            (
                lang.text(zh: "3. 完全磁盘访问", en: "3. Full Disk Access"),
                fdaOK ? lang.text(zh: "已批准 — 后台无感 Chrome Cookie 刷新已畅通。", en: "Granted — background Chrome cookie refresh is unblocked.")
                    : lang.text(zh: "尚未批准 — 点击「批准完全磁盘访问」先点进列表再拖入图标，即可启用无感 Cookie 刷新。", en: "Not granted yet — click Grant Full Disk Access, enter the sub-list, then drag the icon up."),
                fdaOK ? .positive : .neutral
            ),
            (
                lang.text(zh: "4. 自动批准托管模式", en: "4. Auto-Approver Host Mode"),
                usingHost ? lang.text(zh: "Studio 原生托管（--run-approver）— 直接继承本应用辅助功能权限，无需 cua-driver。", en: "Native Studio Host (--run-approver) — inherits Studio Accessibility directly, no cua-driver required.")
                    : lang.text(zh: "外部 CLI / cua-driver 回退模式 — 批准辅助功能后即可切换至 Studio 原生托管。", en: "External CLI / cua-driver fallback — switch to Native Studio Host after granting Accessibility."),
                usingHost ? .positive : .neutral
            ),
            (
                lang.text(zh: "5. Gemini.app 运行状态", en: "5. Gemini.app Process"),
                (perms?.geminiAppRunning ?? false) ? lang.text(zh: "com.google.GeminiMacOS 正在此 Mac 上运行。", en: "com.google.GeminiMacOS is active on this Mac.")
                    : lang.text(zh: "使用原生 Mac 确认扫描时请保持 Gemini.app 运行。", en: "Keep Gemini.app running when using native Mac confirmation scanning."),
                (perms?.geminiAppRunning ?? false) ? .positive : .neutral
            ),
        ]

        return SectionCard(
            title: lang.text(zh: "macOS 系统权限与原生托管", en: "macOS Permissions & Native Hosting"),
            subtitle: lang.text(zh: "点击按钮打开系统设置并在底部停靠引导条；完全磁盘访问支持 macOS 两步实时状态感知。", en: "Opens System Settings with a docked guide bar; Full Disk Access tracks the two-step macOS pane transition live."),
            trailing: {
                HStack(spacing: 8) {
                    if axOK && !usingHost {
                        Button { Task { await store.migrateApproverToStudioHost() } } label: {
                            Label(lang.text(zh: "切换至原生托管", en: "Switch to Native Host"), systemImage: "arrow.triangle.2.circlepath")
                        }.buttonStyle(.geminiTonalCompact)
                    }
                    if !axOK {
                        Button { PermissionGuideWindowController.shared.present(kind: .accessibility, store: store) } label: {
                            Label(lang.text(zh: "批准辅助功能", en: "Grant Accessibility"), systemImage: "hand.draw")
                        }.buttonStyle(.geminiPrimaryCompact)
                    }
                    if !fdaOK {
                        Button { PermissionGuideWindowController.shared.present(kind: .fullDiskAccess, store: store) } label: {
                            Label(lang.text(zh: "批准完全磁盘访问", en: "Grant Full Disk Access"), systemImage: "hand.draw")
                        }.buttonStyle(.geminiPrimaryCompact)
                    }
                    if axOK && fdaOK { StatusBadge(text: lang.text(zh: "权限已就绪", en: "All Granted"), tone: .positive) }
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                    if idx > 0 { Divider().overlay(palette.dividerSubtle) }
                    StudioFlatStatusRow(title: row.0, detail: row.1, tone: row.2)
                }
                HStack(spacing: 10) {
                    Button(lang.text(zh: "打开辅助功能设置", en: "Open Accessibility")) { store.openAccessibilitySettings() }.buttonStyle(.geminiGhost)
                    Button(lang.text(zh: "打开隐私与安全性设置", en: "Open Privacy & Security")) { store.openFullDiskAccessSettings() }.buttonStyle(.geminiGhost)
                }.padding(.top, 8)
            }
        }
    }

    private var cookieAuthCard: some View {
        let perms = store.permissions
        let palette = GeminiPalette(scheme: colorScheme)
        return SectionCard(
            title: lang.text(zh: "Chrome 会话 Cookie 凭据", en: "Chrome Session Cookies"),
            subtitle: lang.text(zh: "支持交互式刷新与后台无头 --once 刷新；批准完全磁盘访问后可实现零弹窗无感刷新。", en: "Supports interactive and headless --once refresh; Full Disk Access enables zero-prompt background refresh."),
            trailing: {
                Button { Task { await store.refreshCookiesNow() } } label: {
                    if store.isRefreshingCookies { ProgressView().controlSize(.small) }
                    else { Label(lang.text(zh: "立即刷新 Cookie", en: "Refresh Cookies"), systemImage: "key.radiowaves.forward") }
                }.buttonStyle(.geminiTonal).disabled(store.isRefreshingCookies)
            }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                StudioFlatStatusRow(
                    title: lang.text(zh: "已验证 Cookie 缓存", en: "Verified Cookie Cache"),
                    detail: perms?.cookieCacheModifiedAt.map { lang.text(zh: "更新于 \(Formatters.relativeTime($0, lang: lang))", en: "Updated \(Formatters.relativeTime($0, lang: lang))") }
                        ?? lang.text(zh: "尚未发现缓存的浏览器会话。", en: "No cached browser session found yet."),
                    tone: (perms?.cookieCacheFresh ?? false) ? .positive : .warning
                )
                Divider().overlay(palette.dividerSubtle)
                StudioFlatStatusRow(
                    title: lang.text(zh: "Chrome 配置文件可读性", en: "Chrome Profile Read Access"),
                    detail: (perms?.chromeCookiesReadable ?? false)
                        ? lang.text(zh: "可通过钥匙串安全存储直接读取 Chrome Default/Cookies。", en: "Chrome Default/Cookies is directly readable via Keychain Safe Storage.")
                        : lang.text(zh: "受 macOS 隐私保护限制，批准完全磁盘访问权限后即可无感读取。", en: "Protected by macOS privacy controls until Full Disk Access is granted."),
                    tone: (perms?.chromeCookiesReadable ?? false) ? .positive : .neutral
                )
                if let r = perms?.lastCookieRefresh {
                    let modeVal = r.mode ?? "once"
                    let verifiedVal = (r.verified ?? false) ? lang.text(zh: "是", en: "true") : lang.text(zh: "否", en: "false")
                    Divider().overlay(palette.dividerSubtle)
                    StudioFlatStatusRow(
                        title: lang.text(zh: "最近一次刷新回执", en: "Last Refresh Receipt"),
                        detail: lang.text(zh: "\(r.checkedAt ?? "未知") · 模式 \(modeVal) · 已校验 \(verifiedVal)", en: "\(r.checkedAt ?? "unknown") · mode=\(modeVal) · verified=\(verifiedVal)") + (r.error.map { " · \($0)" } ?? ""),
                        tone: r.ok ? .positive : .warning
                    )
                }
            }
        }
    }
}
