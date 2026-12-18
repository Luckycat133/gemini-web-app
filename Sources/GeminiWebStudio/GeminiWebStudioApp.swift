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
        // Drop-in headless cookie-refresh compatibility with Gemini Cookie Refresh.app
        if CommandLine.arguments.contains("--once") {
            let code = CookieRefreshService.runOnceHeadlessSync()
            Darwin.exit(code)
        }
        // Studio-hosted native auto-approver mode: keeps Gemini Web Studio as parent Responsible Process for TCC Accessibility.
        if CommandLine.arguments.contains("--run-approver") {
            let code = ApproverHostService.runApproverHostSync(arguments: CommandLine.arguments)
            Darwin.exit(code)
        }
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
        let active = store.queue?.concurrency.active ?? store.health?.concurrency.active ?? 0
        let queued = store.queue?.concurrency.queued ?? store.health?.concurrency.queued ?? 0
        let symbol = store.isGatewayOnline ? "sparkles" : "exclamationmark.triangle"
        if active + queued > 0 {
            Label("\(active)/\(queued)", systemImage: symbol)
        } else {
            Image(systemName: symbol)
        }
    }
}
