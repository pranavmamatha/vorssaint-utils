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
            guard query.isEmpty || item.title.localizedStandardContains(query) else { return false }
            switch filter {
            case .all: return true
            case .attention: return !item.archived && item.needsAttention
            case .active: return !item.archived && item.isActive
            case .archived: return item.archived
            }
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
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
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(visibleCases) { item in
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
                                Text(item.status.replacingOccurrences(of: "_", with: " ").capitalized)
                                    .foregroundStyle(item.isActive ? Color.blue : Color.secondary)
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
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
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

    private func threadURL(_ id: String) -> URL? {
        let segment = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_~"))
        guard let environmentID, let environment = environmentID.addingPercentEncoding(withAllowedCharacters: segment),
              let thread = id.addingPercentEncoding(withAllowedCharacters: segment) else { return nil }
        return URL(string: "t3code://threads/\(environment)/\(thread)")
    }

    private static var installedApp: URL? {
        let workspace = NSWorkspace.shared
        let identifiers = ["com.t3tools.t3code.beta", "com.t3tools.t3code"]
        return identifiers.lazy.compactMap { workspace.urlForApplication(withBundleIdentifier: $0) }.first
    }
}
