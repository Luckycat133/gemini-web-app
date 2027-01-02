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
        if CommandLine.arguments.contains("--once") {
            Darwin.exit(CookieRefreshService.runOnceHeadlessSync())
        }
        if CommandLine.arguments.contains("--run-approver") {
            Darwin.exit(ApproverHostService.runApproverHostSync(arguments: CommandLine.arguments))
        }
    }

    var body: some Scene {
        Window("Gemini Web Studio", id: "dashboard") {
            ContentView(store: store)
                .frame(minWidth: 940, minHeight: 640)
                .task { store.startPolling() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.setForegroundActive(true) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in store.setForegroundActive(false) }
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

        MenuBarExtra { MenuBarView(store: store) } label: {
            let summary = MenuBarStatusSummary.evaluate(isGatewayOnline: store.isGatewayOnline, health: store.health, queue: store.queue)
            HStack(spacing: 4) {
                Image(nsImage: MenuBarIconRenderer.image(for: summary.iconState))
                if let badge = summary.badgeLabel {
                    Text(badge).font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
