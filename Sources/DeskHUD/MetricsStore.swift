import Foundation
import Combine

final class MetricsStore: ObservableObject {
    @Published var cpu: Double = 0                  // 0...1
    @Published var cpuHistory: [Double] = []        // last 60 s
    @Published var memory = MemoryInfo(used: 0, total: 1)
    @Published var disk = DiskInfo(free: 0, total: 1)
    @Published var netDown: Double = 0              // bytes/s
    @Published var netUp: Double = 0
    @Published var battery: BatteryInfo? = nil
    @Published var memHistory: [Double] = []        // 0...1, last 60 s
    @Published var downHistory: [Double] = []       // bytes/s, last 60 s
    @Published var upHistory: [Double] = []

    private let cpuSampler = CPUSampler()
    private let netSampler = NetworkSampler()
    private var timer: Timer?
    private var tick = 0

    func start() {
        update()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.update() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func update() {
        let c = cpuSampler.sample()
        cpu = c
        cpuHistory.append(c)
        if cpuHistory.count > 60 { cpuHistory.removeFirst(cpuHistory.count - 60) }

        memory = MemoryInfo.current()
        push(&memHistory, memory.fraction)

        let n = netSampler.sample()
        netDown = n.down
        netUp = n.up
        push(&downHistory, n.down)
        push(&upHistory, n.up)

        // Disk and battery change slowly: every 10 s
        if tick % 10 == 0 {
            disk = DiskInfo.current()
            battery = BatteryInfo.current()
        }
        tick += 1
    }

    private func push(_ a: inout [Double], _ v: Double) {
        a.append(v)
        if a.count > 60 { a.removeFirst(a.count - 60) }
    }
}
