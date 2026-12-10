import Foundation

public enum Aggregator {
    /// Removes exact duplicates (same metric, interval, value and source).
    public static func removeDuplicates(_ samples: [HealthSample]) -> [HealthSample] {
        var seen = Set<String>()
        return samples.filter {
            seen.insert("\($0.metric.rawValue)|\($0.start.timeIntervalSince1970)|\($0.end.timeIntervalSince1970)|\($0.value)|\($0.source)").inserted
        }
    }

    /// Lower number wins. Wrist data beats phone data, which beats everything else.
    public static func sourcePriority(_ source: String) -> Int {
        let s = source.lowercased()
        if s.contains("watch") { return 0 }
        if s.contains("phone") { return 1 }
        return 2
    }

    /// Total of a cumulative metric without double counting two devices covering the same time.
    /// A lower-priority sample only contributes the fraction of its interval not already covered.
    public static func deduplicatedSum(_ samples: [HealthSample]) -> Double {
        let ordered = removeDuplicates(samples).sorted {
            (sourcePriority($0.source), $0.source, $0.start) < (sourcePriority($1.source), $1.source, $1.start)
        }
        var covered: [(Date, Date)] = []
        var total = 0.0
        var currentSource = ""
        var pending: [(Date, Date)] = []
        for s in ordered {
            if s.source != currentSource {
                covered = merge(covered + pending)
                pending = []
                currentSource = s.source
            }
            let length = s.end.timeIntervalSince(s.start)
            if length <= 0 {
                if !covered.contains(where: { s.start >= $0.0 && s.start < $0.1 }) { total += s.value }
            } else {
                let overlap = covered.reduce(0.0) { $0 + max(0, min($1.1, s.end).timeIntervalSince(max($1.0, s.start))) }
                total += s.value * max(0, 1 - overlap / length)
            }
            pending.append((s.start, s.end))
        }
        return total
    }

    static func merge(_ intervals: [(Date, Date)]) -> [(Date, Date)] {
        var out: [(Date, Date)] = []
        for i in intervals.sorted(by: { $0.0 < $1.0 }) {
            if let last = out.last, i.0 <= last.1 {
                out[out.count - 1].1 = max(last.1, i.1)
            } else {
                out.append(i)
            }
        }
        return out
    }

    /// Groups samples into local calendar days. A sample belongs to the day it starts in.
    public static func dailySummaries(_ samples: [HealthSample], days: Int, now: Date, calendar: Calendar) -> [DailyHealthSummary] {
        var buckets: [Date: [HealthMetric: [HealthSample]]] = [:]
        for s in samples where s.value.isFinite {
            buckets[calendar.startOfDay(for: s.start), default: [:]][s.metric, default: []].append(s)
        }
        let today = calendar.startOfDay(for: now)
        return (0..<max(0, days)).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            var summary = DailyHealthSummary(day: day)
            for (metric, list) in buckets[day] ?? [:] {
                summary.sampleCounts[metric] = list.count
                switch metric.aggregation {
                case .sum: summary.values[metric] = deduplicatedSum(list)
                case .average: summary.values[metric] = Stats.mean(removeDuplicates(list).map(\.value))
                case .latest: summary.values[metric] = list.max { $0.start < $1.start }?.value
                }
                if metric == .heartRate {
                    summary.heartRateMin = list.map(\.value).min()
                    summary.heartRateMax = list.map(\.value).max()
                }
            }
            return summary
        }
    }

    public static func latest(_ samples: [HealthSample], before now: Date) -> [HealthMetric: HealthSample] {
        var out: [HealthMetric: HealthSample] = [:]
        for s in samples where s.start <= now {
            if let e = out[s.metric], e.start >= s.start { continue }
            out[s.metric] = s
        }
        return out
    }
}

public enum SleepAggregator {
    private static func specificity(_ s: SleepStage) -> Int {
        switch s {
        case .deep, .rem, .core: 3
        case .awake: 2
        case .asleep: 1
        case .inBed: 0
        }
    }

    /// Resolves overlapping records from any number of sources into non-overlapping nightly sessions.
    /// Records separated by more than `gap` belong to different sessions; short daytime naps are
    /// kept only when they are the sole sleep that day.
    public static func sessions(from records: [SleepStageRecord], calendar: Calendar, gap: TimeInterval = 3 * 3600) -> [SleepSession] {
        let sorted = records.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        var groups: [[SleepStageRecord]] = []
        var groupEnd = Date.distantPast
        for r in sorted {
            if r.start.timeIntervalSince(groupEnd) > gap || groups.isEmpty { groups.append([]) }
            groups[groups.count - 1].append(r)
            groupEnd = max(groupEnd, r.end)
        }

        var byNight: [Date: SleepSession] = [:]
        for group in groups {
            let cuts = Array(Set(group.flatMap { [$0.start, $0.end] })).sorted()
            var segments: [SleepStageRecord] = []
            var covered: TimeInterval = 0
            for (a, b) in zip(cuts, cuts.dropFirst()) {
                let active = group.filter { $0.start <= a && $0.end >= b }
                // Prefer specific stages over generic ones, then the better source.
                guard let best = active.min(by: {
                    (-specificity($0.stage), Aggregator.sourcePriority($0.source), $0.source)
                        < (-specificity($1.stage), Aggregator.sourcePriority($1.source), $1.source)
                }) else { continue }
                covered += b.timeIntervalSince(a)
                if let last = segments.last, last.stage == best.stage, last.end == a {
                    segments[segments.count - 1].end = b
                } else {
                    segments.append(SleepStageRecord(stage: best.stage, start: a, end: b, source: best.source))
                }
            }
            guard let start = cuts.first, let end = cuts.last, segments.contains(where: { $0.stage != .awake }) else { continue }
            let session = SleepSession(
                night: calendar.startOfDay(for: end), segments: segments, bedStart: start, bedEnd: end,
                timeInBed: covered, hasWakeData: group.contains { $0.stage == .inBed || $0.stage == .awake })
            if let other = byNight[session.night], other.totalSleep >= session.totalSleep { continue }
            byNight[session.night] = session
        }
        return byNight.values.sorted { $0.night < $1.night }
    }
}
