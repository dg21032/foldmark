import Foundation

/// Tells a redirect loop from someone tapping the same link again. A redirect stops when its source
/// comes back within a second of the redirect arriving, or on the third hit in five seconds.
struct RedirectLimiter {
    private struct Route: Hashable {
        let source: URL
        let target: URL
    }

    private struct Record {
        var hits: [Date] = []
        var committed: Date?
    }

    private var records: [Route: Record] = [:]
    private var pending: Route?

    mutating func allows(from source: URL, to target: URL, at now: Date) -> Bool {
        let route = Route(source: source, target: target)
        var record = records[route] ?? Record()
        record.hits = record.hits.filter { now.timeIntervalSince($0) < 5 }
        if let committed = record.committed, now.timeIntervalSince(committed) < 1 { return false }
        record.hits.append(now)
        guard record.hits.count < 3 else {
            records[route] = record
            return false
        }
        record.committed = nil
        records[route] = record
        pending = route
        return true
    }

    /// Call when a document arrives.
    mutating func committed() {
        guard let route = pending else { return }
        records[route]?.committed = Date()
        pending = nil
    }
}
