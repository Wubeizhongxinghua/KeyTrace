import Foundation

/// Estimates local tempo from ordered MIDI input. Only measured onsets can emit a point.
struct TempoTracker {
    private let config: TempoConfig
    private var onset: Double?
    private var intervals: [Double] = []
    private var pulse: Double?
    private var division: Int?
    private var lastPoint: Double?

    init(config: TempoConfig) { self.config = config }

    static func analyze(_ events: [PianoEvent], config: TempoConfig) -> [TempoPoint] {
        var tracker = TempoTracker(config: config)
        return events.compactMap { tracker.feed($0) }
    }

    mutating func feed(_ e: PianoEvent) -> TempoPoint? {
        guard e.isOn, e.time.isFinite else { return nil }
        guard let start = onset else {
            onset = e.time
            return nil
        }
        let delta = e.time - start
        // Anchor to the first key of a chord, so rolling attacks cannot extend it indefinitely.
        guard delta >= 0.045 else { return nil }
        onset = e.time
        if delta > 2.1 || delta > max(0.75, 2.6 * (pulse ?? 2)) {
            intervals.removeAll(keepingCapacity: true)
            pulse = nil
            division = nil
            lastPoint = nil
            return nil
        }
        intervals.append(delta)
        if intervals.count > 7 { intervals.removeFirst() }
        guard intervals.count >= 3 else { return nil }

        // Three consistent new intervals establish a tempo change without waiting for
        // the full window to turn over. Otherwise reject ornaments and isolated misses.
        let recent = intervals.suffix(3)
        let mean = recent.reduce(0, +) / 3
        if let previous = pulse, abs(mean / previous - 1) > 0.13,
           recent.allSatisfy({ abs($0 / mean - 1) < 0.12 }) {
            intervals = Array(recent)
        }
        let center = intervals.sorted()[intervals.count / 2]
        let tolerance = max(0.018, center * 0.18)
        let regular = intervals.filter { abs($0 - center) <= tolerance }
        guard regular.count >= 3, regular.count * 3 >= intervals.count * 2,
              abs(delta - center) <= tolerance else { return nil }

        let step = regular.reduce(0, +) / Double(regular.count)
        pulse = step
        guard let factor = subdivision(for: 60 / step) else { return nil }
        division = factor
        guard lastPoint.map({ e.time - $0 >= 0.15 }) ?? true else { return nil }
        lastPoint = e.time
        return TempoPoint(time: e.time, bpm: min(240, max(30, 60 / (step * Double(factor)))))
    }

    private func subdivision(for rate: Double) -> Int? {
        let fixed = (1...4).contains(config.subdivision)
        let guided = (30...240).contains(config.reference)
        let target = guided ? Double(config.reference) : 105
        var best: Int?
        var cost = Double.infinity
        for factor in 1...4 where !fixed || factor == config.subdivision {
            let bpm = rate / Double(factor)
            // Allow rounding at the bounds, including absolute CoreMIDI timestamps.
            guard bpm >= 29.9999, bpm <= 240.0001 else { continue }
            let prior = guided ? 0 : [0.0, 0.12, 0.43, 0.20][factor - 1]
            let continuity = factor == division ? 0.14 : 0
            let score = abs(log(bpm / target)) + prior - continuity
            if score < cost {
                cost = score
                best = factor
            }
        }
        return best
    }
}
