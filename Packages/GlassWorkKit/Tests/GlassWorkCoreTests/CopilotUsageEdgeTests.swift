import Foundation
@testable import GlassWorkCore
import Testing

struct CopilotUsageEdgeTests {
    private let date = Date(timeIntervalSince1970: 0)

    private func model(_ id: String, credits: Double = 0, requests: Double = 0, tokens: Int = 0) -> AIModelSpend {
        AIModelSpend(
            model: id,
            displayName: "Synthetic \(id)",
            totals: AISpendTotals(aiCredits: credits, premiumRequests: requests, inputTokens: tokens)
        )
    }

    @Test func mergedModelsUseEveryTieBreakerAndSumRepeatedModels() {
        let entries = [
            CopilotSpendEntry(date: date, totals: AISpendTotals(), models: [
                model("z", credits: 1), model("d", requests: 2), model("c", tokens: 10),
                model("b", tokens: 5), model("a", tokens: 5),
            ]),
            CopilotSpendEntry(date: date, totals: AISpendTotals(), models: [model("z", credits: 2)]),
        ]
        let result = CopilotUsageParser.mergedModels(entries)
        #expect(result.map(\.model) == ["z", "d", "c", "a", "b"])
        #expect(result.first?.totals.aiCredits == 3)
        #expect(result.first?.displayName == "Synthetic z")
        #expect(CopilotUsageParser.mergedModels([]).isEmpty)
    }

    @Test func malformedCheckpointDoesNotEraseValidAccounting() throws {
        let text = """
        {"type":"session.usage_record","data":{"usage":{"model":"synthetic","inputTokens":1000000000000}}}
        {"type":"session.usage_checkpoint","data":{"accountingSnapshot":{"modelMetrics":42}}}
        {"type":"session.shutdown","data":{"accountingSnapshot":null}}
        """
        let result = try #require(CopilotUsageParser.parse(text, modifiedAt: date))
        #expect(result.totals.inputTokens == 1_000_000_000_000)
        #expect(result.entries.count == 1)
        #expect(result.updatedAt == date)
    }

    @Test func emptySnapshotResetsEarlierCallsAndLaterCallsStillCount() throws {
        let text = """
        {"type":"session.usage_record","data":{"usage":{"model":"before","cost":99}}}
        {"type":"session.usage_checkpoint","data":{"accountingSnapshot":{}}}
        {"type":"session.usage_record","timestamp":"invalid","data":{"usage":{"model":"after","cost":2}}}
        """
        let result = try #require(CopilotUsageParser.parse(text, modifiedAt: date))
        #expect(result.totals.premiumRequests == 2)
        #expect(result.models.map(\.model) == ["after"])
        #expect(result.entries.count == 2)
    }

    @Test(arguments: ["", " \n\t", "{}", "null", #"{"type":17}"#])
    func emptyOrMalformedEnvelopesHaveNoAccounting(text: String) {
        #expect(CopilotUsageParser.parse(text, modifiedAt: date) == nil)
    }
}
