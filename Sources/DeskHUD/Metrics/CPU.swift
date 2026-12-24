import Darwin

/// Total CPU usage, from the difference in ticks between samples.
final class CPUSampler {
    private var previous: [(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)] = []

    func sample() -> Double {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0

        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard kr == KERN_SUCCESS, let info else { return 0 }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        var current: [(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)] = []
        for i in 0..<Int(cpuCount) {
            let base = Int(CPU_STATE_MAX) * i
            current.append((
                user:   UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]),
                system: UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]),
                idle:   UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]),
                nice:   UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])
            ))
        }

        defer { previous = current }
        guard previous.count == current.count else { return 0 }

        var busy: UInt64 = 0, total: UInt64 = 0
        for (p, c) in zip(previous, current) {
            let u = UInt64(c.user &- p.user), s = UInt64(c.system &- p.system)
            let n = UInt64(c.nice &- p.nice), i = UInt64(c.idle &- p.idle)
            busy += u + s + n
            total += u + s + n + i
        }
        return total == 0 ? 0 : Double(busy) / Double(total)
    }
}
