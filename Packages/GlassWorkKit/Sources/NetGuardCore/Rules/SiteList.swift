import Foundation

/// A `geosite:` rule: a list name and optional attribute filters, as in `geosite:google@cn`.
public struct SiteListReference: Hashable, Sendable {
    public struct Filter: Hashable, Sendable {
        public let attribute: String
        /// `@-attr`: keep only entries without the attribute.
        public let negated: Bool

        public init(attribute: String, negated: Bool) {
            self.attribute = attribute
            self.negated = negated
        }
    }

    public let name: String
    public let filters: [Filter]

    public init(name: String, filters: [Filter] = []) {
        self.name = name
        self.filters = filters
    }

    /// Canonical rule text, e.g. `geosite:google@cn`.
    public var key: String {
        "geosite:" + name + filters.map { ($0.negated ? "@-" : "@") + $0.attribute }.joined()
    }

    /// Parses the part after `geosite:`. Nil when the name or an attribute is not valid.
    public static func parse(_ value: String) -> SiteListReference? {
        let parts = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(separator: "@", omittingEmptySubsequences: false)
            .map(String.init)
        guard let name = parts.first, SiteListName.isValid(name) else { return nil }
        var filters: [Filter] = []
        for part in parts.dropFirst() {
            let negated = part.hasPrefix("-")
            let attribute = negated ? String(part.dropFirst()) : part
            guard SiteListName.isValidAttribute(attribute) else { return nil }
            filters.append(Filter(attribute: attribute, negated: negated))
        }
        return SiteListReference(name: name, filters: filters)
    }

    /// Whether an entry with these attributes passes every filter.
    func accepts(_ attributes: Set<String>) -> Bool {
        filters.allSatisfy { attributes.contains($0.attribute) != $0.negated }
    }
}

public enum SiteListName {
    public static let maxLength = 64
    private static let nameCharacters = Set("abcdefghijklmnopqrstuvwxyz0123456789-!._")
    private static let attributeCharacters = Set("abcdefghijklmnopqrstuvwxyz0123456789-_!.")

    /// Lowercase letters, digits and `- ! . _`; never a path: no `/`, no leading dot.
    public static func isValid(_ name: String) -> Bool {
        !name.isEmpty && name.count <= maxLength && !name.hasPrefix(".")
            && name.allSatisfy { nameCharacters.contains($0) }
    }

    static func isValidAttribute(_ attribute: String) -> Bool {
        !attribute.isEmpty && attribute.count <= maxLength && attribute.allSatisfy { attributeCharacters.contains($0) }
    }

    /// The download address of a list, or nil for an invalid name.
    public static func url(for name: String, base: URL = SiteListSource.dataURL) -> URL? {
        guard isValid(name), let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            return nil
        }
        return base.appending(path: encoded)
    }
}

public enum SiteListSource {
    public static let dataURL =
        URL(string: "https://raw.githubusercontent.com/v2fly/domain-list-community/master/data")!
    public static let indexURL =
        URL(string: "https://api.github.com/repos/v2fly/domain-list-community/git/trees/master:data")!
}

/// One rule line of a list file.
public struct SiteListEntry: Hashable, Sendable {
    public enum Kind: String, Sendable {
        case domain, full, keyword, regexp
    }

    public let kind: Kind
    public let value: String
    public let attributes: Set<String>

    public init(kind: Kind, value: String, attributes: Set<String> = []) {
        self.kind = kind
        self.value = value
        self.attributes = attributes
    }

    /// The rule line in the syntax of `RuleSet`.
    public var rule: String {
        kind.rawValue + ":" + value
    }
}

/// `include:name` with the optional selective filters (`@attr`, `@-attr`).
public struct SiteListInclude: Equatable, Sendable {
    public let reference: SiteListReference

    public init(reference: SiteListReference) {
        self.reference = reference
    }
}

/// A parsed list file: its own entries and the lists it includes.
public struct SiteListFile: Equatable, Sendable {
    public var entries: [SiteListEntry] = []
    public var includes: [SiteListInclude] = []

    public init(entries: [SiteListEntry] = [], includes: [SiteListInclude] = []) {
        self.entries = entries
        self.includes = includes
    }

    /// Parses the upstream format: `#` comments, blank lines, `include:`, and `domain:`/`full:`/`keyword:`/
    /// `regexp:` lines (a bare line is `domain:`) with `@attr` attributes and ignored `&target` affiliations.
    public static func parse(_ text: String) -> SiteListFile {
        var file = SiteListFile()
        for rawLine in text.split(whereSeparator: \.isNewline) {
            var line = rawLine
            if let hash = line.firstIndex(of: "#") {
                line = line[..<hash]
            }
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let head = tokens.first else { continue }
            var attributes: [String] = []
            for token in tokens.dropFirst() where token.hasPrefix("@") {
                attributes.append(String(token.dropFirst()))
            }
            var kind = SiteListEntry.Kind.domain
            var value = head
            if let colon = head.firstIndex(of: ":") {
                let prefix = head[..<colon].lowercased()
                value = String(head[head.index(after: colon)...])
                if prefix == "include" {
                    let filters = attributes.map { "@" + $0 }.joined()
                    if let reference = SiteListReference.parse(value + filters) {
                        file.includes.append(SiteListInclude(reference: reference))
                    }
                    continue
                }
                guard let known = SiteListEntry.Kind(rawValue: prefix) else { continue }
                kind = known
            }
            value = kind == .regexp ? value : value.lowercased()
            guard !value.isEmpty else { continue }
            file.entries.append(SiteListEntry(kind: kind, value: value, attributes: Set(attributes)))
        }
        return file
    }
}

/// Expands a reference into rule lines, following includes.
public enum SiteListExpander {
    public struct Limits: Sendable {
        public var maxDepth = 16
        public var maxEntries = 250_000
        public init() {}
    }

    public struct Result: Equatable, Sendable {
        /// Rule lines in the syntax of `RuleSet`, without duplicates.
        public var rules: [String] = []
        /// Names of lists that were needed but are not in `files`.
        public var missing: Set<String> = []
        /// True when a depth or size cap cut the result short.
        public var truncated = false
    }

    public static func expand(
        _ reference: SiteListReference,
        files: [String: SiteListFile],
        limits: Limits = Limits()
    ) -> Result {
        let resolver = Resolver(files: files, limits: limits)
        var result = Result()
        var seen = Set<String>()
        for entry in resolver.resolve(reference.name, depth: 0, stack: []) where reference.accepts(entry.attributes) {
            guard result.rules.count < limits.maxEntries else {
                result.truncated = true
                break
            }
            if seen.insert(entry.rule).inserted {
                result.rules.append(entry.rule)
            }
        }
        result.missing = resolver.missing
        result.truncated = result.truncated || resolver.truncated
        return result
    }

    /// Resolves a list with its includes into entries, once per list.
    private final class Resolver {
        let files: [String: SiteListFile]
        let limits: Limits
        var missing = Set<String>()
        var truncated = false
        private var cache: [String: [SiteListEntry]] = [:]
        private var cycleCuts = 0

        init(files: [String: SiteListFile], limits: Limits) {
            self.files = files
            self.limits = limits
        }

        func resolve(_ name: String, depth: Int, stack: Set<String>) -> [SiteListEntry] {
            if let cached = cache[name] {
                return cached
            }
            guard depth <= limits.maxDepth else {
                truncated = true
                return []
            }
            guard let file = files[name] else {
                missing.insert(name)
                return []
            }
            // Duplicates are dropped at every level: lists that include each other would otherwise
            // multiply their entries along the chain.
            var entries = file.entries
            var present = Set(entries)
            let cutsBefore = cycleCuts
            for include in file.includes {
                if stack.contains(include.reference.name) || include.reference.name == name {
                    cycleCuts += 1
                    continue
                }
                let nested = resolve(include.reference.name, depth: depth + 1, stack: stack.union([name]))
                for entry in nested
                    where include.reference.accepts(entry.attributes) && present.insert(entry).inserted
                {
                    entries.append(entry)
                }
                if entries.count > limits.maxEntries {
                    truncated = true
                    entries = Array(entries.prefix(limits.maxEntries))
                    break
                }
            }
            // A result with a cut cycle depends on the path taken to it, so it is not shared.
            if cycleCuts == cutsBefore {
                cache[name] = entries
            }
            return entries
        }
    }

    /// Names of every list the reference needs, following the includes found in `files`.
    public static func closure(
        of references: [SiteListReference],
        files: [String: SiteListFile],
        limits: Limits = Limits()
    ) -> Set<String> {
        var names = Set<String>()
        var queue = references.map { ($0.name, 0) }
        while let (name, depth) = queue.popLast() {
            guard names.insert(name).inserted, depth < limits.maxDepth, let file = files[name] else { continue }
            queue += file.includes.map { ($0.reference.name, depth + 1) }
        }
        return names
    }
}
