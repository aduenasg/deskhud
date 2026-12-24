import Darwin
import Foundation

struct MemoryInfo {
    var used: UInt64
    var total: UInt64
    var fraction: Double { total == 0 ? 0 : Double(used) / Double(total) }

    /// "Memory used" as Activity Monitor shows it: app (internal - purgeable) + wired + compressed.
    static func current() -> MemoryInfo {
        let total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return MemoryInfo(used: 0, total: total) }

        let page = UInt64(vm_kernel_page_size)
        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let app = internalPages > purgeable ? internalPages - purgeable : 0
        let wired = UInt64(stats.wire_count)
        let compressed = UInt64(stats.compressor_page_count)
        let used = (app + wired + compressed) * page
        return MemoryInfo(used: min(used, total), total: total)
    }
}
