import GeminiWebCoreKit
import SwiftUI

extension OverviewView {
    @ViewBuilder
    func gatewayAttentionBanner(palette: GeminiPalette) -> some View {
        let apiMod = store.modules.first(where: { $0.kind == .api })
        let apiBusy = store.mutatingModules.contains(.api)
        if !store.isGatewayOnline {
            HStack(spacing: 10) {
                Image(systemName: "bolt.slash.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.warning)

                Text(
                    lang.text(
                        zh: "本地网关当前未运行或无法连接，可一键启动服务或查看运行日志排查。",
                        en: "Local gateway is offline or unreachable — start the service or inspect Service Logs."
                    )
                )
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

                Spacer(minLength: 6)

                if apiMod?.binaryInstalled == true {
                    Button {
                        Task { await store.performModuleAction(.api, action: .start) }
                    } label: {
                        if apiBusy {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(lang.text(zh: "启动网关", en: "Start Gateway"))
                        }
                    }
                    .buttonStyle(.geminiPrimaryCompact)
                    .disabled(apiBusy)
                } else {
                    Button {
                        openGatewayTab?(.service) ?? navigateTo(.gateway)
                    } label: {
                        Text(lang.text(zh: "前往服务管理", en: "Open Service"))
                    }
                    .buttonStyle(.geminiPrimaryCompact)
                }

                Button {
                    openGatewayTab?(.logs) ?? navigateTo(.gateway)
                } label: {
                    Text(lang.text(zh: "查看日志", en: "View Logs"))
                }
                .buttonStyle(.geminiTonalCompact)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.warning.opacity(0.32), lineWidth: 0.75)
            )
        } else if let health = store.health,
                  !["ok", "ready"].contains(health.authStatus.lowercased()) {
            let reasonSuffix = health.authReason.map { $0.isEmpty ? "" : " · \($0)" } ?? ""
            HStack(spacing: 10) {
                Image(systemName: "key.slash.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.warning)

                Text(
                    lang.text(
                        zh: "网关会话凭据异常（\(health.authStatus)\(reasonSuffix)），请刷新浏览器 Cookie。",
                        en: "Gateway session auth needs attention (\(health.authStatus)\(reasonSuffix)) — refresh browser cookies."
                    )
                )
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

                Spacer(minLength: 6)

                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    if store.isRefreshingCookies {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(lang.text(zh: "刷新 Cookie", en: "Refresh Cookies"))
                    }
                }
                .buttonStyle(.geminiPrimaryCompact)
                .disabled(store.isRefreshingCookies)

                Button {
                    navigateTo(.settings)
                } label: {
                    Text(lang.text(zh: "授权与凭据", en: "Auth & Access"))
                }
                .buttonStyle(.geminiTonalCompact)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.warning.opacity(0.32), lineWidth: 0.75)
            )
        }
    }

    @ViewBuilder
    func gatewayGuardBanner(palette: GeminiPalette) -> some View {
        if store.isGatewayOnline, let health = store.health {
            if let reserve = health.quotaReserve, reserve.protected {
                let remPart = reserve.remainingPercent.map {
                    lang.text(zh: "剩余 \(Int($0.rounded()))%", en: "\(Int($0.rounded()))% left")
                }
                let resPart = lang.text(
                    zh: "保留阈值 \(Int(reserve.reservePercent.rounded()))%",
                    en: "\(Int(reserve.reservePercent.rounded()))% reserve"
                )
                let resetPart = reserve.resetAt.flatMap { raw -> String? in
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    return trimmed.isEmpty ? nil : lang.text(zh: "重置 \(Formatters.shortReset(trimmed))", en: "Reset \(Formatters.shortReset(trimmed))")
                }
                let detail = [remPart, resPart, resetPart].compactMap { $0 }.joined(separator: " · ")

                HStack(spacing: 10) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.warning)
                    Text(lang.text(zh: "低配额保护已生效，防止 Gemini.app 模型降级。", en: "Low-quota reserve guard active to protect Gemini.app from downgrade."))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(detail)
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.warning.opacity(0.32), lineWidth: 0.75))
            }

            if let guardState = health.accountAbuseGuard, guardState.needsAttention {
                let message: String = {
                    if guardState.paused {
                        let secs = max(1, guardState.pauseRemainingSeconds)
                        return lang.text(
                            zh: "上游风控保护暂停中（剩余 \(secs) 秒），网关将自动恢复。",
                            en: "Upstream abuse guard paused (\(secs)s remaining) — gateway will resume automatically."
                        )
                    }
                    if guardState.isClean == false {
                        return lang.text(
                            zh: "检测到上游账号异常信号，请检查运行日志或降低并发。",
                            en: "Upstream account safety signal detected — inspect Service Logs or reduce concurrency."
                        )
                    }
                    return lang.text(
                        zh: "上游连续拦截 \(guardState.upstreamBlockStreak) 次，网关正在自动保护。",
                        en: "Upstream block streak (\(guardState.upstreamBlockStreak)) — gateway protection active."
                    )
                }()

                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.warning)
                    Text(message)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Button {
                        openGatewayTab?(.logs) ?? navigateTo(.gateway)
                    } label: {
                        Text(lang.text(zh: "查看日志", en: "View Logs"))
                    }
                    .buttonStyle(.geminiTonalCompact)
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.warning.opacity(0.32), lineWidth: 0.75))
            }
        }
    }

    @ViewBuilder
    func permissionSetupBanner(palette: GeminiPalette) -> some View {
        let axOK = store.permissions?.accessibilityTrusted ?? store.isPermissionGranted(.accessibility)
        let fdaOK = store.permissions?.chromeCookiesReadable ?? store.isPermissionGranted(.fullDiskAccess)
        if !axOK || !fdaOK {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.textSecondary)

                Text(
                    (!axOK && !fdaOK)
                        ? lang.text(
                            zh: "完成 macOS 权限批准以启用原生自动批准与无感 Cookie 刷新",
                            en: "Approve macOS permissions for native auto-approval & cookie refresh"
                        )
                        : (!axOK
                            ? lang.text(
                                zh: "批准辅助功能以启用原生自动批准",
                                en: "Grant Accessibility for native auto-approval"
                            )
                            : lang.text(
                                zh: "批准完全磁盘访问以启用后台无感 Cookie 刷新",
                                en: "Grant Full Disk Access for zero-prompt background cookie refresh"
                            ))
                )
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

                Spacer(minLength: 6)

                if !axOK {
                    Button {
                        PermissionGuideWindowController.shared.present(kind: .accessibility, store: store)
                    } label: {
                        Text(lang.text(zh: "批准辅助功能", en: "Grant Accessibility"))
                    }
                    .buttonStyle(.geminiPrimaryCompact)
                }

                if !fdaOK {
                    Button {
                        PermissionGuideWindowController.shared.present(kind: .fullDiskAccess, store: store)
                    } label: {
                        Text(lang.text(zh: "批准完全磁盘访问", en: "Grant Full Disk Access"))
                    }
                    .buttonStyle(.geminiTonalCompact)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
            )
        }
    }
}
