// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct NotchT3CodeView: View {
    private enum Filter: String, CaseIterable {
        case all = "All"
        case attention = "Needs attention"
        case active = "Active"
        case archived = "Archived"
    }

    @State private var filter = Filter.all
    @State private var query = ""
    @State private var cases: [T3CodeCase]?
    @State private var loaded = false
    @State private var environmentID: String?

    private var visibleCases: [T3CodeCase] {
        (cases ?? []).filter { item in
            guard query.isEmpty || item.title.localizedStandardContains(query) || item.project.localizedStandardContains(query) else { return false }
            switch filter {
            case .all: return true
            case .attention: return !item.archived && item.needsAttention
            case .active: return !item.archived && item.isActive
            case .archived: return item.archived
            }
        }
    }

    private var projects: [(id: String, threads: [T3CodeCase])] {
        let threads = visibleCases
        let grouped = Dictionary(grouping: threads, by: \.projectID)
        var seen = Set<String>()
        return threads.compactMap { item in
            guard seen.insert(item.projectID).inserted, let threads = grouped[item.projectID] else { return nil }
            return (item.projectID, threads)
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                T3CodeWordmark(size: 13)
                TextField("Search T3 threads", text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                if let app = Self.installedApp {
                    NotchIconButton(symbol: "arrow.up.right.square", title: "Open T3 Code") {
                        NSWorkspace.shared.openApplication(at: app, configuration: .init(), completionHandler: nil)
                    }
                }
            }
            if !loaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if cases == nil {
                NotchEmptyView(symbol: "externaldrive", message: "Local T3 Code data is unavailable.")
            } else if visibleCases.isEmpty {
                NotchEmptyView(symbol: "tray", message: "No matching T3 Code threads.")
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(projects, id: \.id) { project in
                                projectHeading(project.threads)
                                ForEach(project.threads) { item in
                                    threadRow(item, now: context.date)
                                }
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

    private func projectHeading(_ threads: [T3CodeCase]) -> some View {
        HStack(spacing: 5) {
            if threads.contains(where: { !$0.archived && $0.needsAttention }) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    .accessibilityLabel("Needs attention")
            }
            Text(threads.first?.project ?? "Unknown project").lineLimit(1)
        }
        .font(.caption.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
    }

    private func threadRow(_ item: T3CodeCase, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title.isEmpty ? "Untitled thread" : item.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    if item.needsAttention {
                        HStack(spacing: 8) {
                            if item.questions > 0 {
                                Label("\(item.questions) questions", systemImage: "questionmark.circle")
                            }
                            if item.approvals > 0 {
                                Label("\(item.approvals) approvals", systemImage: "hand.raised")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }
                }
                Spacer()
                if item.archived {
                    Image(systemName: "archivebox").accessibilityLabel("Archived")
                }
                if let app = Self.installedApp, let url = threadURL(item.id) {
                    NotchIconButton(symbol: "arrow.up.right", title: "Open thread in T3 Code") {
                        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init(),
                                                completionHandler: nil)
                    }
                }
            }
            if item.runs.isEmpty {
                Text("No runs").foregroundStyle(.secondary)
            } else {
                ForEach(item.runs) { run in
                    runRow(run, now: now)
                }
            }
        }
        .font(.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func runRow(_ run: T3CodeRun, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("Run \(run.ordinal)").foregroundStyle(.secondary)
                Text(run.status.replacingOccurrences(of: "_", with: " ").capitalized)
                    .foregroundStyle(run.isActive ? Color.blue : Color.secondary)
                Spacer(minLength: 0)
                Text(run.duration(at: now)).monospacedDigit()
            }
            if let usage = run.usage {
                Text("\(usage.partial ? "Partial usage · " : "")\(usage.input.formatted()) input · \(usage.output.formatted()) output tokens")
                    .foregroundStyle(.secondary)
            } else if run.end != nil && run.start != nil {
                Text("Usage unavailable").foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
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
