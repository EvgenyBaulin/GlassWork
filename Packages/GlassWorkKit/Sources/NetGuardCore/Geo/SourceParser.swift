import Foundation

enum SourceParser {
    static func parse(_ body: Data, as parser: IPSource.Parser) -> (country: String?, address: String?) {
        switch parser {
        case .plainText:
            let text = String(decoding: body, as: UTF8.self)
            return (validCountry(text), nil)
        case .cloudflareTrace:
            var country: String?, address: String?
            let text = String(decoding: body, as: UTF8.self)
            for line in text.split(whereSeparator: \.isNewline) {
                guard let separatorIndex = line.firstIndex(of: "=") else { continue }
                let key = line[..<separatorIndex].trimmingCharacters(in: .whitespaces)
                let value = String(line[line.index(after: separatorIndex)...]).trimmingCharacters(in: .whitespaces)
                if key == "loc" {
                    country = validCountry(value)
                } else if key == "ip", !value.isEmpty {
                    address = value
                }
            }
            return (country, address)
        case let .jsonField(field):
            guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return (nil, nil) }
            let country = (obj[field] as? String).flatMap(validCountry)
            let address = obj["ip"] as? String
            return (country, address?.isEmpty == false ? address : nil)
        }
    }

    static func validCountry(_ raw: String) -> String? {
        let countryCode = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard countryCode.utf8.count == 2, countryCode.utf8.allSatisfy({ $0 >= 65 && $0 <= 90 }) else { return nil }
        return countryCode
    }
}
