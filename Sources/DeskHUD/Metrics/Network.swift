import Darwin
import Foundation

/// Network speed summed over the physical interfaces (en*), in bytes per second.
final class NetworkSampler {
    private var lastIn: UInt64 = 0
    private var lastOut: UInt64 = 0
    private var lastTime: TimeInterval = 0

    func sample() -> (down: Double, up: Double) {
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (0, 0) }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let ifa = p.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
               String(cString: ifa.ifa_name).hasPrefix("en"),
               (ifa.ifa_flags & UInt32(IFF_UP)) != 0,
               let data = ifa.ifa_data {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                inBytes += UInt64(d.ifi_ibytes)
                outBytes += UInt64(d.ifi_obytes)
            }
            ptr = ifa.ifa_next
        }

        let now = Date().timeIntervalSince1970
        defer { lastIn = inBytes; lastOut = outBytes; lastTime = now }
        guard lastTime > 0 else { return (0, 0) }
        let dt = max(now - lastTime, 0.001)
        // if_data uses 32-bit counters: handle wraparound
        let dIn = inBytes >= lastIn ? inBytes - lastIn : 0
        let dOut = outBytes >= lastOut ? outBytes - lastOut : 0
        return (Double(dIn) / dt, Double(dOut) / dt)
    }
}
