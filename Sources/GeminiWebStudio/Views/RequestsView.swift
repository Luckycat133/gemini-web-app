import AppKit
import GeminiWebCoreKit
import SwiftUI

struct RequestsView: View {
    @Bindable var store: AppStore
    var embedded: Bool = false
    var openServiceLogs: (() -> Void)? = nil
    @State var searchText: String = ""
    @State var modelFilter: String = "all"
    @State var statusFilter: String = "all"
    @State var showModelPopover: Bool = false
    @State var showStatusPopover: Bool = false
    @State var isPaused: Bool = false
    @State var frozenRequests: [GatewayRequestRecord] = []
    @State var expandedRequestID: String?
    @State var copiedRequestID: String?
    @State var copyResetTask: Task<Void, Never>? = nil
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.studioLang) var lang
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            if !embedded {
                GeminiPageHeader(
                    title: lang.text(zh: "请求记录", en: "Requests"),
                    subtitle: lang.text(
                        zh: "实时网关请求遥测与延迟明细（仅元数据，不含任何提示词或 Cookie 内容）。",
                        en: "Real-time gateway request telemetry and latency details (metadata only, zero prompt or cookie content)."
                    ),
                    trailing: {
                        let sourceRows = isPaused ? frozenRequests : store.recentRequests
                        let errorCount = sourceRows.filter { $0.status.lowercased() != "ok" }.count
                        HStack(spacing: 8) {
                            if errorCount > 0 {
                                Button {
                                    statusFilter = (statusFilter == "error") ? "all" : "error"
                                } label: {
                                    Label(
                                        lang.text(zh: "\(errorCount) 条错误", en: "\(errorCount) errors"),
                                        systemImage: "exclamationmark.triangle.fill"
                                    )
                                }
                                .buttonStyle(statusFilter == "error" ? .geminiPrimaryCompact : .geminiTonalCompact)
                                .help(
                                    statusFilter == "error"
                                        ? lang.text(zh: "显示全部状态请求", en: "Show all request statuses")
                                        : lang.text(zh: "仅筛选失败或拒绝的请求", en: "Filter to failed or refused requests")
                                )
                            }

                            Button {
                                if isPaused {
                                    isPaused = false
                                } else {
                                    frozenRequests = store.recentRequests
                                    isPaused = true
                                }
                            } label: {
                                Label(
                                    isPaused
                                        ? lang.text(zh: "恢复实时", en: "Resume Live")
                                        : lang.text(zh: "暂停", en: "Pause"),
                                    systemImage: isPaused ? "play.fill" : "pause.fill"
                                )
                            }
                            .buttonStyle(isPaused ? .geminiPrimaryCompact : .geminiTonalCompact)
                            .help(
                                isPaused
                                    ? lang.text(zh: "恢复实时请求流更新", en: "Resume live request tail")
                                    : lang.text(zh: "暂停实时更新以便检视当前条目", en: "Pause live updates to inspect entries")
                            )
                        }
                    }
                )
                .padding(.horizontal, 28)
                .padding(.top, 8)
            }

            filterBar(palette: palette)

            structuredRequestsList(palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.surface)
                        .shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 3)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
                )
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
        }
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
    }

    private func filterBar(palette: GeminiPalette) -> some View {
        let sourceRows = isPaused ? frozenRequests : store.recentRequests
        let errorCount = sourceRows.filter { $0.status.lowercased() != "ok" }.count

        return HStack(spacing: 10) {
            StudioSearchField(
                placeholder: lang.text(zh: "搜索端点、模型或错误码…", en: "Search endpoint, model, or error…"),
                text: $searchText
            )

            geminiPopoverPill(
                label: modelFilter == "all" ? lang.text(zh: "全部模型", en: "All Models") : modelFilter,
                isPresented: $showModelPopover,
                palette: palette
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(["all", "auto", "helium", "neon", "carbon"], id: \.self) { m in
                        popoverRow(
                            title: m == "all" ? lang.text(zh: "全部模型", en: "All Models") : m,
                            isSelected: modelFilter == m,
                            palette: palette
                        ) {
                            modelFilter = m
                            showModelPopover = false
                        }
                    }
                }
                .padding(6)
                .frame(minWidth: 160)
            }

            geminiPopoverPill(
                label: statusFilterLabel(statusFilter),
                isPresented: $showStatusPopover,
                palette: palette
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    popoverRow(
                        title: lang.text(zh: "全部状态", en: "All Status"),
                        isSelected: statusFilter == "all",
                        palette: palette
                    ) {
                        statusFilter = "all"
                        showStatusPopover = false
                    }
                    popoverRow(
                        title: lang.text(zh: "成功", en: "OK"),
                        isSelected: statusFilter == "ok",
                        palette: palette
                    ) {
                        statusFilter = "ok"
                        showStatusPopover = false
                    }
                    popoverRow(
                        title: lang.text(zh: "错误", en: "Error"),
                        isSelected: statusFilter == "error",
                        palette: palette
                    ) {
                        statusFilter = "error"
                        showStatusPopover = false
                    }
                }
                .padding(6)
                .frame(minWidth: 140)
            }

            if embedded {
                if errorCount > 0 {
                    Button {
                        statusFilter = (statusFilter == "error") ? "all" : "error"
                    } label: {
                        Label(
                            lang.text(zh: "\(errorCount) 条错误", en: "\(errorCount) errors"),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                    }
                    .buttonStyle(statusFilter == "error" ? .geminiPrimaryCompact : .geminiTonalCompact)
                }

                Button {
                    if isPaused {
                        isPaused = false
                    } else {
                        frozenRequests = store.recentRequests
                        isPaused = true
                    }
                } label: {
                    Label(
                        isPaused
                            ? lang.text(zh: "恢复实时", en: "Resume Live")
                            : lang.text(zh: "暂停", en: "Pause"),
                        systemImage: isPaused ? "play.fill" : "pause.fill"
                    )
                }
                .buttonStyle(isPaused ? .geminiPrimaryCompact : .geminiTonalCompact)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: 8, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
        )
        .padding(.horizontal, 28)
    }

    private func geminiPopoverPill<Content: View>(
        label: String,
        isPresented: Binding<Bool>,
        palette: GeminiPalette,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        Button {
            isPresented.wrappedValue.toggle()
        } label: {
            HStack(spacing: 5) {
                Text(label)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.textTertiary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(palette.surfaceChip)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .popover(isPresented: isPresented, arrowEdge: .bottom) {
            content()
        }
    }

    private func popoverRow(
        title: String,
        isSelected: Bool,
        palette: GeminiPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(palette.textPrimary)
                Spacer(minLength: 12)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.blue)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? palette.blue.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func statusFilterLabel(_ status: String) -> String {
        switch status {
        case "ok": return lang.text(zh: "成功", en: "OK")
        case "error": return lang.text(zh: "错误", en: "Error")
        default: return lang.text(zh: "全部状态", en: "All Status")
        }
    }
}
