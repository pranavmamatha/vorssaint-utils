// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

struct T3CodeCase: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let status: String
    let questions: Int
    let approvals: Int
    let archived: Bool

    var needsAttention: Bool { questions > 0 || approvals > 0 }
    var isActive: Bool { ["queued", "preparing", "starting", "running", "waiting"].contains(status) }
}

enum T3CodeNotchStatus: Equatable, Sendable {
    case question, approval, waiting, running, starting, queued

    init?(cases: [T3CodeCase]) {
        let open = cases.filter { !$0.archived }
        if open.contains(where: { $0.questions > 0 }) { self = .question }
        else if open.contains(where: { $0.approvals > 0 }) { self = .approval }
        else if open.contains(where: { $0.status == "waiting" }) { self = .waiting }
        else if open.contains(where: { $0.status == "running" }) { self = .running }
        else if open.contains(where: { ["preparing", "starting"].contains($0.status) }) { self = .starting }
        else if open.contains(where: { $0.status == "queued" }) { self = .queued }
        else { return nil }
    }

    var needsAttention: Bool { self == .question || self == .approval }

    var label: String {
        switch self {
        case .question: return "Question"
        case .approval: return "Approval"
        case .waiting: return "Waiting"
        case .running: return "Running"
        case .starting: return "Starting"
        case .queued: return "Queued"
        }
    }
}

enum T3CodeCases {
    private static let dataDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".t3/userdata", isDirectory: true)

    static func environmentID() -> String? {
        guard let contents = try? String(contentsOf: dataDirectory.appendingPathComponent("environment-id"), encoding: .utf8)
        else { return nil }
        let id = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : id
    }

    static func read(path: String = dataDirectory.appendingPathComponent("statev2.sqlite").path) -> [T3CodeCase]? {
        var database: OpaquePointer?
        defer { if let database { sqlite3_close(database) } }
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(database, 100)

        let sql = """
            SELECT t.thread_id, t.title, COALESCE(r.status, 'idle'),
                   COALESCE(p.questions, 0), COALESCE(p.approvals, 0), t.archived_at IS NOT NULL
            FROM orchestration_v2_projection_threads t
            LEFT JOIN orchestration_v2_projection_runs r ON r.run_id = (
                SELECT run_id FROM orchestration_v2_projection_runs
                WHERE thread_id = t.thread_id ORDER BY ordinal DESC LIMIT 1
            )
            LEFT JOIN (
                SELECT thread_id, SUM(kind = 'user_input') AS questions,
                       SUM(kind <> 'user_input') AS approvals
                FROM orchestration_v2_projection_runtime_requests
                WHERE status = 'pending' GROUP BY thread_id
            ) p ON p.thread_id = t.thread_id
            WHERE t.deleted_at IS NULL
            ORDER BY t.archived_at IS NOT NULL, (p.thread_id IS NULL), t.updated_at DESC, t.thread_id
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }

        var cases: [T3CodeCase] = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            guard let id = sqlite3_column_text(statement, 0),
                  let title = sqlite3_column_text(statement, 1),
                  let status = sqlite3_column_text(statement, 2) else { return nil }
            cases.append(T3CodeCase(id: String(cString: id), title: String(cString: title),
                                    status: String(cString: status),
                                    questions: Int(sqlite3_column_int(statement, 3)),
                                    approvals: Int(sqlite3_column_int(statement, 4)),
                                    archived: sqlite3_column_int(statement, 5) != 0))
            step = sqlite3_step(statement)
        }
        return step == SQLITE_DONE ? cases : nil
    }
}
