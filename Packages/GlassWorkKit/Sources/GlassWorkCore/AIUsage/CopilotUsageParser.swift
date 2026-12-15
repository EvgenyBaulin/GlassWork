import Foundation

public struct CopilotSessionUsage: Sendable, Equatable {
    public let startDate: Date
    public let updatedAt: Date
    public let totals: AISpendTotals
    public let models: [AIModelSpend]
    let entries: [CopilotSpendEntry]
}

struct CopilotSpendEntry: Sendable, Equatable {
    let date: Date
    let totals: AISpendTotals
    let models: [AIModelSpend]
}

/// Only accounting payloads are decoded; malformed payloads do not invalidate the envelope.
private struct CopilotEnvelope: Decodable {
    let type: String
    let timestamp: String?
    let start: CopilotStart?
    let call: CopilotCall?
    let snapshot: CopilotSnapshot?

    private enum CodingKeys: String, CodingKey {
        case type, timestamp, data
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        type = try fields.decode(String.self, forKey: .type)
        timestamp = try fields.decodeIfPresent(String.self, forKey: .timestamp)
        start = type == "session.start" ? (try? fields.decode(CopilotStart.self, forKey: .data)) : nil
        call = type == "session.usage_record" ? (try? fields.decode(CopilotRecord.self, forKey: .data).usage) : nil
        if type == "session.usage_checkpoint" || type == "session.shutdown" {
            snapshot = try? fields.decode(CopilotAccounting.self, forKey: .data).accountingSnapshot
        } else {
            snapshot = nil
        }
    }
}

private struct CopilotStart: Decodable {
    let startTime: String?
}

private struct CopilotRecord: Decodable {
    let usage: CopilotCall
}

private struct CopilotCall: Decodable {
    let model: String
    let modelDisplayName: String?
    let inputTokens: Int?
    let outputTokens: Int?
    let cacheReadTokens: Int?
    let cost: Double?
    let copilotUsage: CopilotCredits?

    var totals: AISpendTotals {
        AISpendTotals(
            aiCredits: (copilotUsage?.totalNanoAiu ?? 0) / 1_000_000_000,
            premiumRequests: cost ?? 0,
            inputTokens: inputTokens ?? 0,
            outputTokens: outputTokens ?? 0,
            cachedTokens: cacheReadTokens ?? 0
        )
    }
}

private struct CopilotCredits: Decodable {
    let totalNanoAiu: Double?
}

private struct CopilotAccounting: Decodable {
    let accountingSnapshot: CopilotSnapshot?
}

private struct CopilotSnapshot: Decodable {
    let totalPremiumRequestCost: Double?
    let totalNanoAiu: Double?
    let sessionStartTime: String?
    let modelMetrics: [String: CopilotModelMetrics]?

    func entry(at date: Date, names: [String: String]) -> CopilotSpendEntry {
        let models = (modelMetrics ?? [:]).map { model, metrics in
            AIModelSpend(model: model, displayName: names[model] ?? model, totals: metrics.totals)
        }.sorted { $0.model < $1.model }
        var totals = AISpendTotals()
        for model in models {
            totals.add(model.totals)
        }
        totals.aiCredits = totalNanoAiu.map { $0 / 1_000_000_000 } ?? totals.aiCredits
        totals.premiumRequests = totalPremiumRequestCost ?? totals.premiumRequests
        return CopilotSpendEntry(date: date, totals: totals, models: models)
    }
}

private struct CopilotModelMetrics: Decodable {
    struct Requests: Decodable {
        let cost: Double?
    }

    struct Tokens: Decodable {
        let inputTokens: Int?
        let outputTokens: Int?
        let cacheReadTokens: Int?
    }

    let requests: Requests?
    let usage: Tokens?
    let totalNanoAiu: Double?

    var totals: AISpendTotals {
        AISpendTotals(
            aiCredits: (totalNanoAiu ?? 0) / 1_000_000_000,
            premiumRequests: requests?.cost ?? 0,
            inputTokens: usage?.inputTokens ?? 0,
            outputTokens: usage?.outputTokens ?? 0,
            cachedTokens: usage?.cacheReadTokens ?? 0
        )
    }
}

public enum CopilotUsageParser {
    /// Snapshots replace all preceding calls; calls after the last snapshot are still included.
    /// Cumulative snapshots are attributed to their event date because their per-call billing may differ.
    public static func parse(_ text: String, modifiedAt: Date) -> CopilotSessionUsage? {
        var lines = Lines(modifiedAt: modifiedAt)
        for line in text.split(whereSeparator: \.isNewline) {
            autoreleasepool { lines.consume(line) }
        }
        return lines.result()
    }

    static func parse(
        file: URL,
        modifiedAt: Date,
        chunkSize: Int = 256 * 1024
    ) throws -> CopilotSessionUsage? {
        var lines = Lines(modifiedAt: modifiedAt)
        try UsageLogLines.read(file, chunkSize: chunkSize) { lines.consume($0) }
        return lines.result()
    }

    private struct Lines {
        let modifiedAt: Date
        private let decoder = JSONDecoder()
        private var start: Date?
        private var names: [String: String] = [:]
        private var entries: [CopilotSpendEntry] = []

        init(modifiedAt: Date) {
            self.modifiedAt = modifiedAt
        }

        mutating func consume(_ line: Substring) {
            guard let envelope = try? decoder.decode(CopilotEnvelope.self, from: Data(line.utf8)) else { return }
            let timestamp = envelope.timestamp.flatMap(CopilotUsageParser.date)
            switch envelope.type {
            case "session.start":
                start = envelope.start?.startTime.flatMap(CopilotUsageParser.date) ?? timestamp ?? start
            case "session.usage_record":
                guard let call = envelope.call else { return }
                names[call.model] = call.modelDisplayName ?? call.model
                let model = AIModelSpend(
                    model: call.model, displayName: names[call.model] ?? call.model, totals: call.totals
                )
                entries.append(CopilotSpendEntry(
                    date: timestamp ?? start ?? modifiedAt, totals: call.totals, models: [model]
                ))
            case "session.usage_checkpoint", "session.shutdown":
                guard let snapshot = envelope.snapshot else { return }
                start = start ?? snapshot.sessionStartTime.flatMap(CopilotUsageParser.date)
                entries = [snapshot.entry(at: timestamp ?? start ?? modifiedAt, names: names)]
            default: break
            }
        }

        func result() -> CopilotSessionUsage? {
            guard !entries.isEmpty else { return nil }
            var totals = AISpendTotals()
            for entry in entries {
                totals.add(entry.totals)
            }
            return CopilotSessionUsage(
                startDate: start ?? entries.first?.date ?? modifiedAt,
                updatedAt: entries.map(\.date).max() ?? modifiedAt,
                totals: totals,
                models: CopilotUsageParser.mergedModels(entries),
                entries: entries
            )
        }
    }

    static func mergedModels(_ entries: [CopilotSpendEntry]) -> [AIModelSpend] {
        var models: [String: AIModelSpend] = [:]
        for entry in entries {
            for model in entry.models {
                if var previous = models[model.model] {
                    previous.totals.add(model.totals)
                    models[model.model] = previous
                } else {
                    models[model.model] = model
                }
            }
        }
        return models.values.sorted {
            if $0.totals.aiCredits != $1.totals.aiCredits {
                return $0.totals.aiCredits > $1.totals.aiCredits
            }
            if $0.totals.premiumRequests != $1.totals.premiumRequests {
                return $0.totals.premiumRequests > $1.totals.premiumRequests
            }
            if $0.totals.inputTokens != $1.totals.inputTokens {
                return $0.totals.inputTokens > $1.totals.inputTokens
            }
            return $0.model < $1.model
        }
    }

    private static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}
