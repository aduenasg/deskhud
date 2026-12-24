import Foundation

struct DiskInfo {
    var free: Int64
    var total: Int64
    var usedFraction: Double { total == 0 ? 0 : 1 - Double(free) / Double(total) }

    static func current() -> DiskInfo {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let v = try? url.resourceValues(forKeys: keys) else { return DiskInfo(free: 0, total: 1) }
        return DiskInfo(free: v.volumeAvailableCapacityForImportantUsage ?? 0,
                        total: Int64(v.volumeTotalCapacity ?? 1))
    }
}
