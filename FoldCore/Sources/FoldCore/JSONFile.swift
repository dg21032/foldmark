import Foundation

/// Dates are kept at millisecond precision so that a saved value compares equal after loading.
enum StoreDate {
    static func now() -> Date {
        return canonical(Date())
    }

    static func canonical(_ date: Date) -> Date {
        return fromMilliseconds(milliseconds(date))
    }

    static func string(from date: Date) -> String {
        let total: Int64 = milliseconds(date)
        var seconds: Int64 = total / 1000
        var fraction: Int64 = total % 1000
        if fraction < 0 {
            fraction += 1000
            seconds -= 1
        }
        let whole: Date = Date(timeIntervalSince1970: TimeInterval(seconds))
        var text: String = Date.ISO8601FormatStyle().format(whole)
        if text.hasSuffix("Z") {
            text.removeLast()
        }
        let digits: String = String(1000 + fraction).dropFirst().description
        return text + "." + digits + "Z"
    }

    static func date(from string: String) -> Date? {
        var base: String = string
        var fraction: Int64 = 0
        if let dot = string.firstIndex(of: ".") {
            var end: String.Index = string.index(after: dot)
            var digits: String = ""
            while end < string.endIndex, string[end].isASCII, string[end].isNumber {
                digits.append(string[end])
                end = string.index(after: end)
            }
            fraction = Int64(String((digits + "000").prefix(3))) ?? 0
            base = String(string[..<dot]) + String(string[end...])
        }
        guard let whole = try? Date.ISO8601FormatStyle().parse(base) else {
            return nil
        }
        let seconds: Int64 = Int64(whole.timeIntervalSince1970.rounded())
        return fromMilliseconds(seconds * 1000 + fraction)
    }

    private static func milliseconds(_ date: Date) -> Int64 {
        return Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    private static func fromMilliseconds(_ value: Int64) -> Date {
        return Date(timeIntervalSince1970: TimeInterval(value) / 1000)
    }
}

/// One JSON file written atomically. A file that can't be read is moved aside, never overwritten.
struct JSONFile: Sendable {
    let url: URL?

    /// `blocked` is set when a damaged file could not be moved aside, so nothing may be written.
    func load<Value: Decodable>(_ type: Value.Type) -> (value: Value?, blocked: String?) {
        guard let url = url, FileManager.default.fileExists(atPath: url.path) else {
            return (nil, nil)
        }
        do {
            let data: Data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom { (decoder: any Decoder) throws -> Date in
                let container = try decoder.singleValueContainer()
                let text: String = try container.decode(String.self)
                guard let date = StoreDate.date(from: text) else {
                    throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date")
                }
                return date
            }
            return (try decoder.decode(Value.self, from: data), nil)
        } catch {
            let stamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
            let name: String = url.deletingPathExtension().lastPathComponent
            let target: URL = url.deletingLastPathComponent()
                .appendingPathComponent("\(name).damaged-\(stamp).json")
            do {
                try FileManager.default.moveItem(at: url, to: target)
                return (nil, nil)
            } catch {
                return (nil, "A damaged file could not be moved aside, so changes are not being saved.")
            }
        }
    }

    /// Returns a message when saving failed.
    func save<Value: Encodable>(_ value: Value) -> String? {
        guard let url = url else {
            return nil
        }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            encoder.dateEncodingStrategy = .custom { (date: Date, encoder: any Encoder) throws -> Void in
                var container = encoder.singleValueContainer()
                try container.encode(StoreDate.string(from: date))
            }
            let data: Data = try encoder.encode(value)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            var options: Data.WritingOptions = [.atomic]
            #if os(iOS) || os(visionOS)
            options.insert(.completeFileProtectionUntilFirstUserAuthentication)
            #endif
            try data.write(to: url, options: options)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
