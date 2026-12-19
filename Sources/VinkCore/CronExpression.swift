import Foundation

/// Zero-dependency 5-field Unix / Vercel-style cron expression parser & evaluator.
/// Format: `<minute> <hour> <day-of-month> <month> <day-of-week>`
/// Supports `*`, single values (`5`), steps (`*/15`, `8-16/2`), ranges (`1-5`), and comma lists (`1,3,5`).
/// Day-of-week accepts `0` or `7` for Sunday, `1` = Monday ... `6` = Saturday.
public struct CronExpression: Equatable, Sendable {
    public let raw: String
    public let minutes: Set<Int>       // 0...59
    public let hours: Set<Int>         // 0...23
    public let daysOfMonth: Set<Int>   // 1...31
    public let months: Set<Int>        // 1...12
    public let daysOfWeek: Set<Int>    // 0...6 (0 = Sunday, 1 = Monday ... 6 = Saturday)
    public let isDomWildcard: Bool
    public let isDowWildcard: Bool

    public enum ParseError: LocalizedError, Equatable {
        case invalidFieldCount(Int)
        case invalidField(name: String, token: String)

        public var errorDescription: String? {
            switch self {
            case .invalidFieldCount(let count):
                return "Expected 5 fields (min hour day month weekday), got \(count)."
            case .invalidField(let name, let token):
                return "Invalid \(name) value: '\(token)'."
            }
        }
    }

    public init(_ expression: String) throws {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard parts.count == 5 else {
            throw ParseError.invalidFieldCount(parts.count)
        }

        self.raw = parts.joined(separator: " ")
        self.minutes = try Self.parseField(parts[0], range: 0...59, name: "minute")
        self.hours = try Self.parseField(parts[1], range: 0...23, name: "hour")
        self.daysOfMonth = try Self.parseField(parts[2], range: 1...31, name: "day-of-month")
        self.months = try Self.parseField(parts[3], range: 1...12, name: "month")

        let rawDow = try Self.parseField(parts[4], range: 0...7, name: "weekday")
        self.daysOfWeek = Set(rawDow.map { $0 == 7 ? 0 : $0 })

        self.isDomWildcard = (parts[2] == "*")
        self.isDowWildcard = (parts[4] == "*")
    }

    public func matches(_ date: Date, calendar: Calendar = .current) -> Bool {
        let comps = calendar.dateComponents([.minute, .hour, .day, .month, .weekday], from: date)
        guard let min = comps.minute,
              let hr = comps.hour,
              let dom = comps.day,
              let mon = comps.month,
              let appleWeekday = comps.weekday else {
            return false
        }
        // Apple Calendar weekday: 1 = Sunday, 2 = Monday ... 7 = Saturday -> 0...6
        let dow = appleWeekday - 1

        guard minutes.contains(min), hours.contains(hr), months.contains(mon) else {
            return false
        }

        // Standard cron semantics: if both DOM and DOW are restricted, either matching fires
        if !isDomWildcard && !isDowWildcard {
            return daysOfMonth.contains(dom) || daysOfWeek.contains(dow)
        }
        return daysOfMonth.contains(dom) && daysOfWeek.contains(dow)
    }

    /// Computes up to `count` upcoming run dates strictly after `startDate` (searches up to 366 days ahead).
    public func nextRunDates(after startDate: Date = Date(), count: Int = 3, calendar: Calendar = .current) -> [Date] {
        guard count > 0 else { return [] }
        // Advance to the start of the next whole minute
        var comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: startDate)
        comps.second = 0
        guard var cursor = calendar.date(from: comps),
              let nextMin = calendar.date(byAdding: .minute, value: 1, to: cursor) else {
            return []
        }
        cursor = nextMin

        let limitDate = calendar.date(byAdding: .day, value: 366, to: cursor) ?? cursor.addingTimeInterval(366 * 86400)
        var results: [Date] = []

        while cursor <= limitDate && results.count < count {
            let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: cursor)
            guard let mon = c.month, let dom = c.day, let hr = c.hour, let min = c.minute, let appleW = c.weekday else {
                break
            }

            // Fast-skip month
            if !months.contains(mon) {
                var nextMonthComps = DateComponents(year: c.year, month: mon + 1, day: 1, hour: 0, minute: 0)
                if mon == 12 { nextMonthComps = DateComponents(year: (c.year ?? 2026) + 1, month: 1, day: 1, hour: 0, minute: 0) }
                guard let jumped = calendar.date(from: nextMonthComps) else { break }
                cursor = jumped
                continue
            }

            // Fast-skip day
            let dow = appleW - 1
            let dayMatches: Bool
            if !isDomWildcard && !isDowWildcard {
                dayMatches = daysOfMonth.contains(dom) || daysOfWeek.contains(dow)
            } else {
                dayMatches = daysOfMonth.contains(dom) && daysOfWeek.contains(dow)
            }
            if !dayMatches {
                guard let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: cursor)) else { break }
                cursor = nextDay
                continue
            }

            // Fast-skip hour
            if !hours.contains(hr) {
                if hr == 23 {
                    guard let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: cursor)) else { break }
                    cursor = nextDay
                    continue
                }
                let nextHourComps = DateComponents(year: c.year, month: mon, day: dom, hour: hr + 1, minute: 0)
                guard let jumped = calendar.date(from: nextHourComps) else { break }
                cursor = jumped
                continue
            }

            if minutes.contains(min) {
                results.append(cursor)
            }

            guard let stepped = calendar.date(byAdding: .minute, value: 1, to: cursor) else { break }
            cursor = stepped
        }

        return results
    }

    public var humanSummary: String {
        let parts = raw.split(separator: " ").map(String.init)
        guard parts.count == 5 else { return raw }

        let minPart = parts[0]
        let hrPart = parts[1]
        let domPart = parts[2]
        let monPart = parts[3]
        let dowPart = parts[4]

        let timeDesc: String
        if minPart.hasPrefix("*/") {
            let step = minPart.dropFirst(2)
            if hrPart == "*" {
                timeDesc = "Every \(step)m"
            } else {
                timeDesc = "Every \(step)m (\(hrPart)h)"
            }
        } else if minPart == "0" && hrPart == "*" {
            timeDesc = "Hourly"
        } else if minPart == "0" && hrPart.hasPrefix("*/") {
            timeDesc = "Every \(hrPart.dropFirst(2))h"
        } else if let m = Int(minPart), hrPart.contains("-") {
            let suffix = m == 0 ? ":00" : String(format: ":%02d", m)
            timeDesc = "Hourly \(hrPart)\(suffix)"
        } else if let m = Int(minPart), let h = Int(hrPart) {
            timeDesc = String(format: "%02d:%02d", h, m)
        } else {
            timeDesc = "\(minPart) \(hrPart)"
        }

        let dayDesc: String
        if domPart == "*" && monPart == "*" {
            switch dowPart {
            case "*": dayDesc = "Daily"
            case "1-5": dayDesc = "Mon–Fri"
            case "0,6", "6,0", "6-7": dayDesc = "Weekends"
            default:
                let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
                let sorted = daysOfWeek.sorted()
                if sorted.count <= 4 {
                    dayDesc = sorted.compactMap { $0 < names.count ? names[$0] : nil }.joined(separator: ", ")
                } else {
                    dayDesc = "Custom days"
                }
            }
        } else {
            dayDesc = "\(domPart)/\(monPart)"
        }

        return "\(dayDesc) · \(timeDesc)"
    }

    public static let presets: [(label: String, cron: String)] = [
        ("Hourly Mon–Fri 8–16", "0 8-16 * * 1-5"),
        ("Every 30m Workdays", "*/30 9-17 * * 1-5"),
        ("Mon / Wed / Fri 09:00", "0 9 * * 1,3,5"),
        ("Every 2h Mon–Fri", "0 8-18/2 * * 1-5"),
        ("Weekly Mon 08:30", "30 8 * * 1")
    ]

    // MARK: - Field Parsing

    private static func parseField(_ field: String, range: ClosedRange<Int>, name: String) throws -> Set<Int> {
        var values = Set<Int>()
        let segments = field.split(separator: ",").map(String.init)
        guard !segments.isEmpty else {
            throw ParseError.invalidField(name: name, token: field)
        }

        for segment in segments {
            let stepParts = segment.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard stepParts.count <= 2 else {
                throw ParseError.invalidField(name: name, token: segment)
            }

            let step: Int
            if stepParts.count == 2 {
                guard let parsedStep = Int(stepParts[1]), parsedStep > 0 else {
                    throw ParseError.invalidField(name: name, token: segment)
                }
                step = parsedStep
            } else {
                step = 1
            }

            let base = stepParts[0]
            if base == "*" {
                var v = range.lowerBound
                while v <= range.upperBound {
                    values.insert(v)
                    v += step
                }
            } else if base.contains("-") {
                let bounds = base.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
                guard bounds.count == 2,
                      let start = Int(bounds[0]),
                      let end = Int(bounds[1]),
                      range.contains(start),
                      range.contains(end),
                      start <= end else {
                    throw ParseError.invalidField(name: name, token: segment)
                }
                var v = start
                while v <= end {
                    values.insert(v)
                    v += step
                }
            } else {
                guard let exact = Int(base), range.contains(exact) else {
                    throw ParseError.invalidField(name: name, token: segment)
                }
                if stepParts.count == 2 {
                    var v = exact
                    while v <= range.upperBound {
                        values.insert(v)
                        v += step
                    }
                } else {
                    values.insert(exact)
                }
            }
        }

        guard !values.isEmpty else {
            throw ParseError.invalidField(name: name, token: field)
        }
        return values
    }
}
