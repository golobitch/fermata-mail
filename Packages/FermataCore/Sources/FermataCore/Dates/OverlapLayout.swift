import Foundation

/// Where a block sits when overlapping blocks share a column: `column` of `columnCount`.
public struct OverlapSlot: Equatable, Sendable {
    public let column: Int
    public let columnCount: Int

    public init(column: Int, columnCount: Int) {
        self.column = column
        self.columnCount = columnCount
    }
}

/// Side-by-side layout for overlapping time intervals (calendar grid, invite timeline).
public enum OverlapLayout {
    /// One slot per interval, in input order. Intervals that only touch (one ends when the
    /// next starts) do not overlap. A cluster is a run of transitively overlapping intervals;
    /// each interval takes the lowest column that is free at its start, and every interval in
    /// a cluster shares the cluster's column count.
    public static func slots(for intervals: [DateInterval]) -> [OverlapSlot] {
        let order = intervals.indices.sorted { a, b in
            let lhs = intervals[a], rhs = intervals[b]
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            if lhs.duration != rhs.duration { return lhs.duration > rhs.duration }
            return a < b
        }
        var columns = [Int](repeating: 0, count: intervals.count)
        var counts = [Int](repeating: 1, count: intervals.count)
        var members: [Int] = []
        var columnEnds: [Date] = []
        var clusterEnd = Date.distantPast

        func closeCluster() {
            for member in members { counts[member] = columnEnds.count }
            members.removeAll()
            columnEnds.removeAll()
        }

        for index in order {
            let interval = intervals[index]
            if !members.isEmpty && interval.start >= clusterEnd { closeCluster() }
            if let free = columnEnds.firstIndex(where: { $0 <= interval.start }) {
                columns[index] = free
                columnEnds[free] = interval.end
            } else {
                columns[index] = columnEnds.count
                columnEnds.append(interval.end)
            }
            members.append(index)
            clusterEnd = members.count == 1 ? interval.end : max(clusterEnd, interval.end)
        }
        closeCluster()
        return intervals.indices.map { OverlapSlot(column: columns[$0], columnCount: counts[$0]) }
    }
}
