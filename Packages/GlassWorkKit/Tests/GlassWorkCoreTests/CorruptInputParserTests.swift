import Foundation
@testable import GlassWorkCore
import Testing

struct CorruptInputParserTests {
    @Test(arguments: ["", "{", "[]", "null", "{}", "{\"event\":42}", "{\"event\":\"future\"}"])
    func malformedMediaLinesAreIgnored(text: String) {
        #expect(NowPlayingParser.parse(text) == nil)
    }

    @Test(arguments: Array(0 ... 24))
    func byteStreamCanSplitInsideUnicodeOrNewline(split: Int) {
        let data = Data("hello\nПривет 🌍\ntail".utf8)
        var buffer = LineBuffer()
        var lines = buffer.append(Data(data.prefix(split)))
        lines += buffer.append(Data(data.dropFirst(split)))
        #expect(lines == ["hello", "Привет 🌍"])
        #expect(buffer.finish() == ["tail"])
        #expect(buffer.finish().isEmpty)
    }

    @Test(arguments: [-1.0, 0, 0.5, 1, 2], [false, true])
    func backupProgressClampsAndRejectsNegativeTime(percent: Double, nested: Bool) throws {
        let details: [String: Any] = ["Percent": percent, "TimeRemaining": -1]
        var object: [String: Any] = ["Running": 1, "unexpected": "ignored"]
        if nested { object["Progress"] = details } else { object["Percent"] = percent }
        let data = try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
        #expect(TimeMachineParser.progress(data) == .running(
            progress: percent < 0 ? nil : min(percent, 1), secondsLeft: nil
        ))
    }

    @Test(arguments: ["", "{", "null", "[]", "{\"prices\":null}", "{\"prices\":[[\"1\",2]]}"])
    func corruptChartResponsesThrow(text: String) {
        #expect(throws: (any Error).self) { try CoinGecko.history(from: Data(text.utf8)) }
    }

    @Test(arguments: [0, 1, 3, 4])
    func incompletePriceRowsAreSkipped(length: Int) throws {
        let data = try JSONSerialization.data(withJSONObject: ["prices": [
            Array(repeating: 1, count: length),
            [2000, 7],
        ]])
        let history = try CoinGecko.history(from: data)
        #expect(history.count == 1)
        #expect(history.first?.date == Date(timeIntervalSince1970: 2))
        #expect(history.first?.value == 7)
    }
}
