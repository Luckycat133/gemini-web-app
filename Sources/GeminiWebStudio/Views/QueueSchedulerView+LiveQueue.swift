import GeminiWebCoreKit
import SwiftUI

extension QueueSchedulerView {
    var liveQueueCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let running = store.queue?.running ?? []
        let queued = store.queue?.queued ?? []
        return SectionCard(
            title: lang.text(zh: "实时请求队列", en: "Live Request Queue"),
            subtitle: lang.text(zh: "前台实时刷新 · 后台自动降频", en: "Live in foreground · low-power in background"),
            trailing: {
                if let conc = store.queue?.concurrency {
                    HStack(spacing: 8) {
                        StatusBadge(
                            text: lang.text(zh: "运行中 \(conc.active)/\(conc.max)", en: "Active \(conc.active)/\(conc.max)"),
                            tone: conc.active > 0 ? .positive : .neutral
                        )
                        StatusBadge(
                            text: lang.text(zh: "排队中 \(conc.queued)", en: "Queued \(conc.queued)"),
                            tone: conc.queued > 0 ? .accent : .neutral
                        )
                    }
                }
            }
        ) {
            if running.isEmpty && queued.isEmpty {
                GeminiStatusRow(
                    title: lang.text(zh: "队列空闲", en: "Queue Idle"),
                    detail: lang.text(
                        zh: "当前没有正在运行或在 FIFO 队列中等待的请求。",
                        en: "No requests are currently running or waiting in the FIFO queue."
                    ),
                    tone: .positive
                )
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    if !running.isEmpty {
                        Text(lang.text(zh: "运行中 (\(running.count))", en: "Running (\(running.count))"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textTertiary)
                        ForEach(running) { item in
                            queueRow(item: item, position: nil, palette: palette)
                        }
                    }
                    if !queued.isEmpty {
                        Text(lang.text(zh: "FIFO 排队中 (\(queued.count))", en: "Queued FIFO (\(queued.count))"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textTertiary)
                        ForEach(Array(queued.enumerated()), id: \.element.id) { idx, item in
                            queueRow(item: item, position: idx + 1, palette: palette)
                        }
                    }
                }
            }
        }
    }

    private func queueRow(item: QueueItem, position: Int?, palette: GeminiPalette) -> some View {
        let thinkingLabel = item.thinkingLevel.isEmpty
            ? lang.text(zh: "默认", en: "default")
            : item.thinkingLevel
        return HStack(spacing: 12) {
            if let position {
                Text("#\(position)")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.textTertiary)
                    .frame(width: 28, alignment: .leading)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 28)
            }
            StatusBadge(
                text: item.model.isEmpty ? lang.text(zh: "未知", en: "unknown") : item.model,
                tone: item.state == "running" ? .positive : .accent
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(item.endpoint.isEmpty ? lang.text(zh: "/v1/messages（重试）", en: "/v1/messages (retry)") : item.endpoint)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Text(
                    lang.text(
                        zh: "\(item.id) · 思考深度：\(thinkingLabel)",
                        en: "\(item.id) · thinking: \(thinkingLabel)"
                    )
                )
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textTertiary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if item.state == "running" {
                    Text(lang.text(zh: "已运行 \(Formatters.duration(ms: item.elapsedMs))", en: "Running \(Formatters.duration(ms: item.elapsedMs))"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .monospacedDigit()
                }
                Text(lang.text(zh: "已等待 \(Formatters.duration(ms: item.waitMs))", en: "Waited \(Formatters.duration(ms: item.waitMs))"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(palette.surfaceElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.75)
        )
    }
}
