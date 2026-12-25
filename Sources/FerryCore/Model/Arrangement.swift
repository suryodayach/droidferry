import Foundation

public struct FileSection: Equatable, Sendable {
    /// Nil when files are not grouped.
    public let title: String?
    public let files: [RemoteFile]
}

/// How a folder is sorted and grouped. Folders always come first.
public struct Arrangement: Equatable, Sendable {
    public enum Sort: String, CaseIterable, Sendable { case name, date, size, kind }
    public enum Group: String, CaseIterable, Sendable { case none, kind, date, size }

    public var sort: Sort
    public var ascending: Bool
    public var group: Group

    public init(sort: Sort = .name, ascending: Bool = true, group: Group = .none) {
        self.sort = sort; self.ascending = ascending; self.group = group
    }

    public func sections(_ files: [RemoteFile], now: Date = .now, calendar: Calendar = .current) -> [FileSection] {
        let sorted = sort(files)
        guard group != .none else { return sorted.isEmpty ? [] : [FileSection(title: nil, files: sorted)] }

        var buckets: [Int: (title: String, files: [RemoteFile])] = [:]
        for f in sorted {
            let (order, title) = bucket(f, now: now, calendar: calendar)
            buckets[order, default: (title, [])].files.append(f)
        }
        // Newest or largest group first, unless the sort asks for the opposite.
        let folders = Int.min
        let flipped = ascending && ((group == .date && sort == .date) || (group == .size && sort == .size))
        let order = buckets.keys.sorted { a, b in
            if a == folders || b == folders { return a == folders && b != folders }
            return flipped ? a > b : a < b
        }
        return order.map { FileSection(title: buckets[$0]!.title, files: buckets[$0]!.files) }
    }

    private func sort(_ files: [RemoteFile]) -> [RemoteFile] {
        files.sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            switch sort {
            case .date where a.modified != b.modified: return (a.modified < b.modified) == ascending
            case .size where a.size != b.size && !a.isDirectory: return (a.size < b.size) == ascending
            case .kind where a.kind != b.kind: return (a.kind.rawValue < b.kind.rawValue) == ascending
            default:
                // Ties fall back to A to Z whatever the direction.
                let order = a.name.localizedStandardCompare(b.name)
                return sort == .name && !ascending ? order == .orderedDescending : order == .orderedAscending
            }
        }
    }

    private func bucket(_ f: RemoteFile, now: Date, calendar: Calendar) -> (Int, String) {
        if f.isDirectory { return (.min, FileKind.folder.title) }
        switch group {
        case .none: return (0, "")
        case .kind: return (f.kind.rawValue, f.kind.title)
        case .size:
            switch f.size {
            case 1_000_000_000...: return (0, "Over 1 GB")
            case 100_000_000...: return (1, "100 MB to 1 GB")
            case 10_000_000...: return (2, "10 to 100 MB")
            case 1_000_000...: return (3, "1 to 10 MB")
            default: return (4, "Under 1 MB")
            }
        case .date:
            let day = calendar.startOfDay(for: f.modified), today = calendar.startOfDay(for: now)
            let days = calendar.dateComponents([.day], from: day, to: today).day ?? 0
            switch days {
            case ...0: return (0, "Today")
            case 1: return (1, "Yesterday")
            case 2...7: return (2, "Previous 7 Days")
            case 8...30: return (3, "Previous 30 Days")
            default:
                let c = calendar.dateComponents([.year, .month], from: f.modified)
                let months = (c.year ?? 0) * 12 + (c.month ?? 0)
                var style = Date.FormatStyle.dateTime.month(.wide).year()
                style.timeZone = calendar.timeZone
                return (1_000_000 - months, f.modified.formatted(style))
            }
        }
    }
}
