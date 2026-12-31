import AppKit
import Foundation
import GeminiWebCoreKit
import SwiftUI

@main
struct GeminiWebStudioApp: App {
    @State private var store = AppStore()
    @AppStorage("geminiStudioLanguage") private var languageRaw: String = AppLanguageMode.system.rawValue

    private var resolvedLang: ResolvedStudioLanguage {
        (AppLanguageMode(rawValue: languageRaw) ?? .system).resolved()
    }

    init() {
        // Headless one-shot Chrome cookie refresh mode (inherits Studio's Full Disk Access).
        if CommandLine.arguments.contains("--once") {
            let code = CookieRefreshService.runOnceHeadlessSync()
            Darwin.exit(code)
        }
        // Studio-hosted native auto-approver mode: keeps Gemini Web Studio as parent Responsible Process for TCC Accessibility.
        if CommandLine.arguments.contains("--run-approver") {
            let code = ApproverHostService.runApproverHostSync(arguments: CommandLine.arguments)
            Darwin.exit(code)
        }
#if DEBUG
        if let auditIdx = CommandLine.arguments.firstIndex(of: "--render-audit"),
           auditIdx + 1 < CommandLine.arguments.count
        {
            let dir = CommandLine.arguments[auditIdx + 1]
            DebugRenderAudit.run(outputDir: dir)
            Darwin.exit(0)
        }
#endif
    }

    var body: some Scene {
        Window("Gemini Web Studio", id: "dashboard") {
            ContentView(store: store)
                .frame(minWidth: 940, minHeight: 640)
                .task {
                    store.startPolling()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    store.setForegroundActive(true)
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    store.setForegroundActive(false)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(resolvedLang.text(zh: "检查更新…", en: "Check for Updates…")) {
                    Task { await store.checkForUpdates(silent: false) }
                }
                .keyboardShortcut("u", modifiers: [.command])
                .disabled(store.isCheckingUpdates || store.isUpdatingApp)
            }
        }

        MenuBarExtra {
            MenuBarView(store: store)
        } label: {
            menuBarLabel
        }
        .menuBarExtraStyle(.window)
    }

    @ViewBuilder
    private var menuBarLabel: some View {
        let summary = MenuBarStatusSummary.evaluate(
            isGatewayOnline: store.isGatewayOnline,
            health: store.health,
            queue: store.queue
        )
        let icon = MenuBarIconRenderer.image(for: summary.iconState)
        HStack(spacing: 4) {
            Image(nsImage: icon)
            if let badge = summary.badgeLabel {
                Text(badge)
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
            }
        }
    }
}
