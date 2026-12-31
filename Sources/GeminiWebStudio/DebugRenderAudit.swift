#if DEBUG
import AppKit
import Foundation
import GeminiWebCoreKit
import SwiftUI

@MainActor
enum DebugRenderAudit {
    static func run(outputDir: String) {
        let fm = FileManager.default
        let outURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        try? fm.createDirectory(at: outURL, withIntermediateDirectories: true)

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let store = AppStore()
        let sem = DispatchSemaphore(value: 0)
        Task {
            await store.refreshAll()
            await store.refreshMCPMonitor()
            await store.refreshClientConnections()
            await store.refreshModulesAndPermissions()
            store.setViewingLogs(true)
            try? await Task.sleep(for: .milliseconds(400))
            sem.signal()
        }
        let deadline = DispatchTime.now() + .seconds(15)
        while sem.wait(timeout: .now() + .milliseconds(50)) == .timedOut {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
            if DispatchTime.now() >= deadline { break }
        }

        let contentShots: [(String, SidebarDestination, GatewayTab, MCPTab, SettingsTab, GeminiAppearanceMode)] = [
            ("dark_01_overview.png", .overview, .queue, .monitor, .general, .dark),
            ("dark_02_connect.png", .connect, .queue, .monitor, .general, .dark),
            ("dark_03_gateway_queue.png", .gateway, .queue, .monitor, .general, .dark),
            ("dark_04_gateway_requests.png", .gateway, .requests, .monitor, .general, .dark),
            ("dark_05_gateway_logs.png", .gateway, .logs, .monitor, .general, .dark),
            ("dark_06_gateway_service.png", .gateway, .service, .monitor, .general, .dark),
            ("dark_07_mcp_monitor.png", .mcp, .queue, .monitor, .general, .dark),
            ("dark_08_mcp_clients.png", .mcp, .queue, .clients, .general, .dark),
            ("dark_09_approver.png", .approver, .queue, .monitor, .general, .dark),
            ("dark_10_settings_general.png", .settings, .queue, .monitor, .general, .dark),
            ("dark_11_settings_access.png", .settings, .queue, .monitor, .access, .dark),
            ("dark_12_settings_advanced.png", .settings, .queue, .monitor, .advanced, .dark),
            ("light_01_overview.png", .overview, .queue, .monitor, .general, .light),
            ("light_02_approver.png", .approver, .queue, .monitor, .general, .light),
            ("light_03_connect.png", .connect, .queue, .monitor, .general, .light),
        ]

        for (name, sel, gTab, mTab, sTab, mode) in contentShots {
            let view = ContentView(
                store: store,
                initialSelection: sel,
                initialGatewayTab: gTab,
                initialMCPTab: mTab,
                initialSettingsTab: sTab,
                forcedAppearance: mode
            )
            render(view: view, size: NSSize(width: 1120, height: 760), appearance: mode, to: outURL.appendingPathComponent(name))
        }

        let menuShots: [(String, GeminiAppearanceMode)] = [
            ("dark_menubar.png", .dark),
            ("light_menubar.png", .light),
        ]
        for (name, mode) in menuShots {
            let view = MenuBarView(store: store, forcedAppearance: mode)
            let probe = NSHostingView(rootView: view.frame(width: 344))
            probe.appearance = NSAppearance(named: mode == .light ? .aqua : .darkAqua)
            probe.layoutSubtreeIfNeeded()
            let naturalHeight = max(380, ceil(probe.fittingSize.height))
            render(view: view, size: NSSize(width: 344, height: naturalHeight), appearance: mode, to: outURL.appendingPathComponent(name))
        }
    }

    private static func render<V: View>(view: V, size: NSSize, appearance: GeminiAppearanceMode, to url: URL) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: appearance == .light ? .aqua : .darkAqua)
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        window.displayIfNeeded()

        let pumpDeadline = Date(timeIntervalSinceNow: 0.25)
        while Date() < pumpDeadline {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        guard let contentView = window.contentView,
              let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds)
        else { return }
        rep.size = contentView.bounds.size
        contentView.cacheDisplay(in: contentView.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
    }
}
#endif
