// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

struct T3CodeRun: Identifiable, Equatable, Sendable {
    let id: String
    let ordinal: Int
    let status: String
    let start: Date?
    let end: Date?
    let usage: Usage?

    struct Usage: Equatable, Sendable {
        let input: Int
        let output: Int
        let partial: Bool
    }

    var isActive: Bool { ["preparing", "starting", "running", "waiting"].contains(status) }

    func duration(at now: Date) -> String {
        guard let start, let stop = end ?? (isActive ? now : nil) else { return "—" }
        let seconds = max(0, Int(stop.timeIntervalSince(start)))
        if seconds >= 3600 { return "\(seconds / 3600)h \(seconds / 60 % 60)m" }
        if seconds >= 60 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds)s"
    }
}

struct T3CodeCase: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let questions: Int
    let approvals: Int
    let archived: Bool
    let projectID: String
    let project: String
    let runs: [T3CodeRun]
    let prompts: [String]

    var needsAttention: Bool { questions > 0 || approvals > 0 }
    var isActive: Bool { runs.contains(where: \.isActive) }
}

struct T3CodeNotchStatus: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case question, approval, waiting, running, starting, finished
    }

    let kind: Kind
    let run: T3CodeRun?

    init?(cases: [T3CodeCase], now: Date = Date()) {
        let open = cases.filter { !$0.archived }
        if let question = open.first(where: { $0.questions > 0 }) {
            kind = .question
            run = question.runs.first(where: \.isActive) ?? question.runs.first
        } else if let approval = open.first(where: { $0.approvals > 0 }) {
            kind = .approval
            run = approval.runs.first(where: \.isActive) ?? approval.runs.first
        } else if let active = open.flatMap(\.runs).filter(\.isActive).max(by: {
            ($0.start ?? .distantPast) < ($1.start ?? .distantPast)
        }) {
            switch active.status {
            case "waiting": kind = .waiting
            case "running": kind = .running
            default: kind = .starting
            }
            run = active
        } else if let recent = open.flatMap(\.runs).filter({ $0.start != nil && $0.end != nil }).max(by: {
            ($0.end ?? .distantPast) < ($1.end ?? .distantPast)
        }), let end = recent.end, (0..<60).contains(now.timeIntervalSince(end)) {
            kind = .finished
            run = recent
        } else {
            return nil
        }
    }

    var needsAttention: Bool { kind == .question || kind == .approval }

    var label: String {
        switch kind {
        case .question: return "Question"
        case .approval: return "Approval"
        case .waiting: return "Waiting"
        case .running: return "Running"
        case .starting: return "Starting"
        case .finished: return run?.status.capitalized ?? "Finished"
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

    static func read(path: String = dataDirectory.appendingPathComponent("statev2.sqlite").path, includeHistory: Bool = true) -> [T3CodeCase]? {
        var database: OpaquePointer?
        defer { if let database { sqlite3_close(database) } }
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(database, 100)

        let usage = includeHistory ? """
            LEFT JOIN (
                SELECT a.run_id,
                       SUM(json_extract(v.payload_json, '$.turnTokenUsage.inputTokens')) AS input,
                       SUM(json_extract(v.payload_json, '$.turnTokenUsage.outputTokens')) AS output,
                       MAX(COALESCE(json_extract(v.payload_json, '$.turnTokenUsage.usageStatus'), '') <> 'complete') AS partial
                FROM orchestration_v2_projection_provider_turns v
                JOIN orchestration_v2_projection_run_attempts a ON a.attempt_id = v.run_attempt_id
                GROUP BY a.run_id
            ) u ON u.run_id = r.run_id
            """ : ""
        let selection = includeHistory ? "1" : """
            (r.ordinal = (SELECT MAX(ordinal) FROM orchestration_v2_projection_runs WHERE thread_id = t.thread_id AND status <> 'queued')
             OR r.status IN ('preparing', 'starting', 'running', 'waiting')
             OR julianday(r.completed_at) >= julianday('now', '-1 minute'))
            """
        let prompts = includeHistory ? """
            (SELECT json_group_array(json_extract(question.value, '$.question'))
             FROM orchestration_v2_projection_runtime_requests request
             JOIN orchestration_v2_projection_turn_items item ON item.thread_id = request.thread_id
                 AND json_extract(item.payload_json, '$.requestId') = request.runtime_request_id
             JOIN json_each(item.payload_json, '$.questions') question
             WHERE request.thread_id = t.thread_id AND request.kind = 'user_input'
                 AND request.status = 'pending' AND item.type = 'user_input_request'
                 AND json_type(question.value, '$.question') = 'text')
            """ : "NULL"
        let sql = """
            SELECT t.thread_id, t.title, COALESCE(r.status, 'idle'),
                   COALESCE(p.questions, 0), COALESCE(p.approvals, 0), t.archived_at IS NOT NULL,
                   t.project_id, COALESCE(project.title, 'Unknown project'), r.run_id, r.ordinal,
                   (julianday(COALESCE(json_extract(r.payload_json, '$.workStartedAt'),
                                       json_extract(r.payload_json, '$.startedAt'))) - 2440587.5) * 86400,
                   (julianday(r.completed_at) - 2440587.5) * 86400,
                   \(includeHistory ? "u.input, u.output, u.partial" : "NULL, NULL, 0"), \(prompts)
            FROM orchestration_v2_projection_threads t
            LEFT JOIN projection_projects project ON project.project_id = t.project_id
            LEFT JOIN orchestration_v2_projection_runs r ON r.thread_id = t.thread_id AND r.status <> 'queued' AND \(selection)
            \(usage)
            LEFT JOIN (
                SELECT thread_id, SUM(kind = 'user_input') AS questions,
                       SUM(kind <> 'user_input') AS approvals
                FROM (
                    SELECT thread_id, kind
                    FROM orchestration_v2_projection_runtime_requests
                    WHERE status = 'pending'
                    UNION ALL
                    SELECT item.thread_id, 'user_input'
                    FROM orchestration_v2_projection_runs live
                    JOIN orchestration_v2_projection_turn_items item
                      ON item.thread_id = live.thread_id AND item.run_id = live.run_id
                    WHERE live.status IN ('preparing', 'starting', 'running', 'waiting')
                      AND item.type = 'secret_request' AND item.status = 'waiting'
                ) pending
                GROUP BY thread_id
            ) p ON p.thread_id = t.thread_id
            WHERE t.deleted_at IS NULL
            ORDER BY t.archived_at IS NOT NULL, COALESCE(p.questions, 0) > 0 DESC,
                     COALESCE(p.approvals, 0) > 0 DESC, t.updated_at DESC, t.thread_id, r.ordinal DESC
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }

        func string(_ column: Int32) -> String? {
            sqlite3_column_text(statement, column).map { String(cString: $0) }
        }

        func date(_ column: Int32) -> Date? {
            sqlite3_column_type(statement, column) == SQLITE_NULL ? nil
                : Date(timeIntervalSince1970: sqlite3_column_double(statement, column))
        }

        var cases: [T3CodeCase] = []
        var runs: [T3CodeRun] = []
        var current: T3CodeCase?
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            guard let id = string(0), let title = string(1), let status = string(2),
                  let projectID = string(6), let project = string(7) else { return nil }
            if current?.id != id {
                if let current { cases.append(current.withRuns(runs)) }
                runs = []
                let prompts = string(15).flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
                current = T3CodeCase(id: id, title: title,
                                     questions: Int(sqlite3_column_int(statement, 3)),
                                     approvals: Int(sqlite3_column_int(statement, 4)),
                                     archived: sqlite3_column_int(statement, 5) != 0,
                                     projectID: projectID, project: project, runs: [], prompts: prompts)
            }
            if let runID = string(8) {
                let reported = sqlite3_column_type(statement, 12) != SQLITE_NULL
                    || sqlite3_column_type(statement, 13) != SQLITE_NULL
                let usage = reported ? T3CodeRun.Usage(input: Int(sqlite3_column_int64(statement, 12)),
                                                       output: Int(sqlite3_column_int64(statement, 13)),
                                                       partial: sqlite3_column_int(statement, 14) != 0) : nil
                runs.append(T3CodeRun(id: runID, ordinal: Int(sqlite3_column_int(statement, 9)),
                                      status: status, start: date(10), end: date(11), usage: usage))
            }
            step = sqlite3_step(statement)
        }
        if let current { cases.append(current.withRuns(runs)) }
        return step == SQLITE_DONE ? cases : nil
    }
}

private extension T3CodeCase {
    func withRuns(_ runs: [T3CodeRun]) -> Self {
        Self(id: id, title: title, questions: questions, approvals: approvals,
             archived: archived, projectID: projectID, project: project, runs: runs, prompts: prompts)
    }
}
