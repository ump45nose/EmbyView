import Foundation

struct SubtitleSpan: Hashable {
    var start: Double
    var end: Double

    func overlap(_ other: SubtitleSpan) -> Double {
        min(end, other.end) - max(start, other.start)
    }
}

/// Shows and hides a second subtitle together with the line it belongs to.
///
/// Two tracks of one film are rarely timed alike: a line may start later or end
/// sooner than its counterpart. Only the edges of lines that clearly belong
/// together move, and only a little; everything else keeps its own time.
enum SecondarySubtitleTiming {
    /// How far a line may be stretched to reach its counterpart's edge.
    static let maxStretch = 1.5
    /// How far it may be cut: the part cut may belong to a neighbouring sentence.
    static let maxCut = 0.5
    /// How far it may be cut when it would otherwise stay on screen alone.
    static let maxLoneTailCut = 1.5

    /// The times to show `secondary` at, in the order given.
    static func aligned(_ secondary: [SubtitleSpan], to primary: [SubtitleSpan]) -> [SubtitleSpan] {
        guard !primary.isEmpty else { return secondary }
        let order: (SubtitleSpan, SubtitleSpan) -> Bool = { ($0.start, $0.end) < ($1.start, $1.end) }
        // Lines shown at the same time move as one.
        let lines = Set(secondary).filter { $0.end > $0.start }.sorted(by: order)
        let anchors = Set(primary).filter { $0.end > $0.start }.sorted(by: order)

        // The anchors each line belongs to: one covers most of the other.
        var owners = [(first: Int, last: Int)?](repeating: nil, count: lines.count)
        var firstLine: [Int: Int] = [:]
        var lastLine: [Int: Int] = [:]
        var scan = 0
        for (index, line) in lines.enumerated() {
            while scan < anchors.count, anchors[scan].end <= line.start { scan += 1 }
            var candidate = scan
            while candidate < anchors.count, anchors[candidate].start < line.end {
                let anchor = anchors[candidate]
                let shorter = min(anchor.end - anchor.start, line.end - line.start)
                let shared = anchor.overlap(line)
                // Half and half belongs to neither, whatever the rounding.
                if shared > shorter / 2 + 0.001 {
                    if let owner = owners[index] {
                        // The one that ends last, which need not start last.
                        if anchor.end >= anchors[owner.last].end { owners[index]?.last = candidate }
                    } else {
                        owners[index] = (candidate, candidate)
                    }
                    if firstLine[candidate] == nil { firstLine[candidate] = index }
                    lastLine[candidate] = index
                }
                candidate += 1
            }
        }

        var result = lines
        for (index, owner) in owners.enumerated() {
            guard let owner else { continue }
            // With several lines under one anchor, only the outer edges move.
            let line = lines[index]
            let start = anchors[owner.first].start
            let end = anchors[owner.last].end
            if firstLine[owner.first] == index, reaches(line.start - start, cut: maxCut) {
                result[index].start = start
            }
            let alone = !anchors[(owner.first + 1)...].prefix { $0.start < line.end }
                .contains { $0.end > end }
            if lastLine[owner.last] == index,
               reaches(end - line.end, cut: alone ? maxLoneTailCut : maxCut) {
                result[index].end = end
            }
        }
        // Lines that followed each other still do.
        for index in lines.indices.dropLast()
        where lines[index].end <= lines[index + 1].start && result[index].end > result[index + 1].start {
            result[index].end = min(result[index].end, max(lines[index].end, result[index + 1].start))
            result[index + 1].start = max(result[index + 1].start, result[index].end)
        }

        let times = Dictionary(uniqueKeysWithValues: zip(lines, result))
        return secondary.map { times[$0] ?? $0 }
    }

    private static func reaches(_ stretch: Double, cut: Double) -> Bool {
        stretch >= -cut && stretch <= maxStretch
    }
}
