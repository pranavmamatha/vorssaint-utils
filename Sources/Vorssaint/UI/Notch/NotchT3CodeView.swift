// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct NotchT3CodeView: View {
    @State private var cases: [T3CodeCase]?
    @State private var loaded = false
    @State private var environmentID: String?
    @State private var selectedRequest: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let cutoff = context.date.addingTimeInterval(-30 * 60)
            let threads = (cases ?? []).filter { thread in
                !thread.archived && (thread.needsAttention || thread.runs.contains { shows($0, since: cutoff) })
            }
            VStack(alignment: .leading, spacing: 8) {
                header(usage: threads.flatMap(\.runs).filter { shows($0, since: cutoff) }.compactMap(\.usage))
                if !loaded {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if cases == nil {
                    NotchEmptyView(symbol: "externaldrive", message: "Local T3 Code data is unavailable.")
                } else if threads.isEmpty {
                    NotchEmptyView(symbol: "tray", message: "No active or recently completed threads.")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(threads) { thread in
                                threadRow(thread, since: cutoff)
                            }
                        }
                    }
                }
            }
        }
        .task {
            environmentID = T3CodeCases.environmentID()
            while !Task.isCancelled {
                let snapshot = await Task.detached(priority: .utility) { T3CodeCases.read() }.value
                guard !Task.isCancelled else { return }
                if snapshot != cases { cases = snapshot }
                loaded = true
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func shows(_ run: T3CodeRun, since cutoff: Date) -> Bool {
        run.isActive || (run.status == "completed" && (run.end ?? .distantPast) >= cutoff)
    }

    private func header(usage: [T3CodeRun.Usage]) -> some View {
        HStack(spacing: 8) {
            T3CodeWordmark(size: 13)
            Spacer(minLength: 0)
            if !usage.isEmpty {
                let input = usage.reduce(0) { $0 + $1.input }
                let output = usage.reduce(0) { $0 + $1.output }
                Text("\(input.formatted()) in · \(output.formatted()) out")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .help("Reported token usage for active runs and runs completed in the past 30 minutes")
                    .accessibilityLabel("Reported token usage, \(input) input and \(output) output")
            }
            if let app = Self.installedApp {
                NotchIconButton(symbol: "arrow.up.right.square", title: "Open T3 Code") {
                    NSWorkspace.shared.openApplication(at: app, configuration: .init(), completionHandler: nil)
                }
            }
        }
    }

    private func threadRow(_ thread: T3CodeCase, since cutoff: Date) -> some View {
        let run = thread.runs.first(where: \.isActive)
            ?? thread.runs.first(where: { shows($0, since: cutoff) })
        let expanded = selectedRequest == thread.id && thread.needsAttention
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    if thread.needsAttention {
                        selectedRequest = expanded ? nil : thread.id
                    } else {
                        openThread(thread.id)
                    }
                } label: {
                    HStack(spacing: 8) {
                        statusIcon(thread, run: run)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(thread.title.isEmpty ? "Untitled thread" : thread.title)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Text(thread.project)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if thread.needsAttention {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let usage = run?.usage {
                    Text("\(usage.input.formatted()) in · \(usage.output.formatted()) out")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(usage.partial ? "Partial token usage" : "Reported token usage")
                }
                if threadURL(thread.id) != nil && Self.installedApp != nil {
                    NotchIconButton(symbol: "arrow.up.right", title: "Open thread in T3 Code") {
                        openThread(thread.id)
                    }
                }
            }
            if expanded {
                if thread.questions > 0 {
                    Text("\(thread.questions) pending question(s)").foregroundStyle(.orange)
                    ForEach(Array(thread.prompts.enumerated()), id: \.offset) { _, prompt in
                        Text(prompt).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if thread.approvals > 0 {
                    Text("\(thread.approvals) pending approval(s)").foregroundStyle(.orange)
                }
                Button("Open in T3 Code to respond") { openThread(thread.id) }
                    .disabled(threadURL(thread.id) == nil || Self.installedApp == nil)
            }
        }
        .font(.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func statusIcon(_ thread: T3CodeCase, run: T3CodeRun?) -> some View {
        let symbol: String
        let label: String
        let color: Color
        if thread.questions > 0 {
            (symbol, label, color) = ("questionmark", "Question needed", .orange)
        } else if thread.approvals > 0 {
            (symbol, label, color) = ("hand.raised", "Approval needed", .orange)
        } else {
            switch run?.status {
            case "completed": (symbol, label, color) = ("checkmark", "Completed", .green)
            case "waiting": (symbol, label, color) = ("pause", "Waiting", .secondary)
            case "running": (symbol, label, color) = ("figure.run", "Running", .white)
            default: (symbol, label, color) = ("hourglass", "Starting", .secondary)
            }
        }
        return Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 15)
            .accessibilityLabel(label)
    }

    private func openThread(_ id: String) {
        guard let app = Self.installedApp, let url = threadURL(id) else { return }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init(), completionHandler: nil)
    }

    private func threadURL(_ id: String) -> URL? {
        let segment = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_~"))
        guard let environmentID, let environment = environmentID.addingPercentEncoding(withAllowedCharacters: segment),
              let thread = id.addingPercentEncoding(withAllowedCharacters: segment) else { return nil }
        return URL(string: "t3code://threads/\(environment)/\(thread)")
    }

    static var installedApp: URL? {
        let workspace = NSWorkspace.shared
        let identifiers = ["com.t3tools.t3code.beta", "com.t3tools.t3code"]
        return identifiers.lazy.compactMap { workspace.urlForApplication(withBundleIdentifier: $0) }.first
    }
}
