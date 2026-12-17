@testable import GlassWorkCore
import Testing

struct CountedTextTests {
    @Test(arguments: [
        (0, "0 words"), (1, "1 word"), (2, "2 words"), (11, "11 words"), (21, "21 words"), (101, "101 words"),
    ])
    func choosesEnglishKey(count: Int, expected: String) {
        let text = CountedText.choose(count, singular: "1 word", plural: "\(count) words")
        #expect(text == expected)
    }

    @Test func doesNotEvaluateUnusedForm() {
        var evaluated = false
        func plural() -> String {
            evaluated = true
            return "words"
        }
        #expect(CountedText.choose(1, singular: "word", plural: plural()) == "word")
        #expect(!evaluated)
    }
}
