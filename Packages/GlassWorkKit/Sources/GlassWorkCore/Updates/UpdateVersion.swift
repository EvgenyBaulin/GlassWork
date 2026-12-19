import Foundation

/// Numeric components compare without integer overflow. Missing trailing zeroes are equivalent.
/// Semver prereleases sort before a final release; metadata after '+' has no precedence.
public enum UpdateVersion {
    public static func isNewer(_ latest: String, than installed: String) -> Bool {
        compare(latest, installed) == .orderedDescending
    }

    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = parts(lhs)
        let right = parts(rhs)
        let release = compareNumbers(left.release, right.release)
        if release != .orderedSame { return release }
        if left.prerelease.isEmpty != right.prerelease.isEmpty {
            return left.prerelease.isEmpty ? .orderedDescending : .orderedAscending
        }
        for (one, two) in zip(left.prerelease, right.prerelease) where one != two {
            let oneNumeric = one.allSatisfy(\.isNumber)
            let twoNumeric = two.allSatisfy(\.isNumber)
            if oneNumeric, twoNumeric { return compareNumber(one, two) }
            if oneNumeric != twoNumeric { return oneNumeric ? .orderedAscending : .orderedDescending }
            return one < two ? .orderedAscending : .orderedDescending
        }
        if left.prerelease.count != right.prerelease.count {
            return left.prerelease.count < right.prerelease.count ? .orderedAscending : .orderedDescending
        }
        return compareNumbers(left.build, right.build)
    }

    private struct Parts {
        var release: [String]
        var prerelease: [String]
        var build: [String]
    }

    private static func parts(_ value: String) -> Parts {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        let build = text.range(of: #"\(\d+(?:\.\d+)*\)"#, options: .regularExpression).map {
            numbers(String(text[$0]))
        } ?? []
        text = String(text.prefix { $0 != "+" && $0 != "(" }).trimmingCharacters(in: .whitespaces)
        let release = String(text.prefix { $0.isNumber || $0 == "." || $0 == "_" || $0 == "," })
        let rawSuffix = String(text.dropFirst(release.count))
        let suffix = rawSuffix.trimmingCharacters(in: CharacterSet(charactersIn: "-._ "))
        let prerelease = rawSuffix.hasPrefix("-") ? suffix.split(separator: ".").map(String.init)
            : suffix.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).flatMap {
                $0.matches(of: /[a-z]+|[0-9]+/).map { String($0.output) }
            }
        return Parts(release: numbers(release), prerelease: prerelease, build: build)
    }

    private static func numbers(_ value: String) -> [String] {
        value.split(whereSeparator: { !$0.isNumber }).map(String.init)
    }

    private static func compareNumbers(_ lhs: [String], _ rhs: [String]) -> ComparisonResult {
        for index in 0 ..< max(lhs.count, rhs.count) {
            let result = compareNumber(index < lhs.count ? lhs[index] : "0", index < rhs.count ? rhs[index] : "0")
            if result != .orderedSame { return result }
        }
        return .orderedSame
    }

    private static func compareNumber(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = String(lhs.drop(while: { $0 == "0" }))
        let right = String(rhs.drop(while: { $0 == "0" }))
        if left.count != right.count { return left.count < right.count ? .orderedAscending : .orderedDescending }
        if left == right { return .orderedSame }
        return left < right ? .orderedAscending : .orderedDescending
    }
}
