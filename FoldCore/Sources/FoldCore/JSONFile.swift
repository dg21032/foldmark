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

/// One array element that may fail to decode without taking the others with it.
private struct Maybe<Element: Decodable>: Decodable {
    let value: Element?

    init(from decoder: any Decoder) throws {
        value = try? Element(from: decoder)
    }
}

/// An array decoded record by record.
struct LossyList<Element: Decodable>: Decodable {
    var items: [Element] = []
    var dropped: Int = 0

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        while !container.isAtEnd {
            if let value = try container.decode(Maybe<Element>.self).value {
                items.append(value)
            } else {
                dropped += 1
            }
        }
    }
}

/// A decoded file that may have left some records behind.
protocol PartialRecords {
    var dropped: Int { get }
}

extension LossyList: PartialRecords {}

struct LoadResult<Value> {
    var value: Value? = nil
    /// Set when the file must not be written: it could not be read, or could not be preserved.
    var blocked: String? = nil
    /// Something the person should know about.
    var notice: String? = nil
}

/// One JSON file written atomically. A file that can't be decoded is preserved, never overwritten.
struct JSONFile: Sendable {
    let url: URL?

    func load<Value: Decodable>(_ type: Value.Type) -> LoadResult<Value> {
        guard let url = url, FileManager.default.fileExists(atPath: url.path) else {
            return LoadResult()
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            // A locked or unreadable file is probably fine. Leave it alone.
            let message: String = "\(url.lastPathComponent) could not be read, so changes are not being saved."
            return LoadResult(blocked: message, notice: message)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { (decoder: any Decoder) throws -> Date in
            let container = try decoder.singleValueContainer()
            let text: String = try container.decode(String.self)
            guard let date = StoreDate.date(from: text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date")
            }
            return date
        }
        do {
            let value: Value = try decoder.decode(Value.self, from: data)
            let dropped: Int = (value as? any PartialRecords)?.dropped ?? 0
            if dropped == 0 {
                return LoadResult(value: value)
            }
            // Keep the original beside the file before the next save drops those records.
            let copy: URL = damagedURL(for: url)
            do {
                try FileManager.default.copyItem(at: url, to: copy)
            } catch {
                let message: String = "Some saved items are damaged and could not be backed up, so changes are not being saved."
                return LoadResult(value: value, blocked: message, notice: message)
            }
            return LoadResult(value: value, notice: "\(dropped) damaged items were skipped. The original is in \(copy.lastPathComponent).")
        } catch {
            let target: URL = damagedURL(for: url)
            do {
                try FileManager.default.moveItem(at: url, to: target)
                return LoadResult(notice: "A damaged file was set aside as \(target.lastPathComponent).")
            } catch {
                let message: String = "A damaged file could not be moved aside, so changes are not being saved."
                return LoadResult(blocked: message, notice: message)
            }
        }
    }

    private func damagedURL(for url: URL) -> URL {
        let stamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
        let name: String = url.deletingPathExtension().lastPathComponent
        return url.deletingLastPathComponent().appendingPathComponent("\(name).damaged-\(stamp).json")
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
