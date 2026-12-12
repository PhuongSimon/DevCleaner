import Darwin
import Foundation

public struct SystemMetrics: Sendable {
    public let diskTotal: Int64?
    public let diskFree: Int64?
    public let memoryTotal: Int64?
    public let memoryUsed: Int64?
    public let swapUsed: Int64?
    public let load: [Double]?

    struct Pages {
        let internalPages: UInt32
        let purgeable: UInt32
        let wired: UInt32
        let compressed: UInt32
        let pageSize: UInt64

        func usedBytes(total: Int64) -> Int64? {
            guard internalPages >= purgeable, pageSize > 0 else { return nil }
            let pages = UInt64(internalPages - purgeable) + UInt64(wired) + UInt64(compressed)
            let (bytes, overflow) = pages.multipliedReportingOverflow(by: pageSize)
            guard !overflow, let used = Int64(exactly: bytes), used <= total else { return nil }
            return used
        }
    }

    init(diskTotal: Int64?, diskFree: Int64?, physical: UInt64, pages: Pages?,
         swap: (used: UInt64, total: UInt64)?, load: [Double]?) {
        self.diskTotal = diskTotal.flatMap { $0 > 0 ? $0 : nil }
        if let capacity = self.diskTotal, let free = diskFree, (0...capacity).contains(free) {
            self.diskFree = free
        } else {
            self.diskFree = nil
        }
        let total = physical > 0 ? Int64(exactly: physical) : nil
        memoryTotal = total
        memoryUsed = total.flatMap { pages?.usedBytes(total: $0) }
        swapUsed = swap.flatMap { $0.used <= $0.total ? Int64(exactly: $0.used) : nil }
        self.load = load.flatMap { values in
            values.count == 3 && values.allSatisfy { $0.isFinite && $0 >= 0 } ? values : nil
        }
    }

    // A nonisolated async call keeps the synchronous system queries off the UI actor.
    public static func sample() async -> SystemMetrics {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let volume = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey])
        var averages = [Double](repeating: 0, count: 3)
        let count = getloadavg(&averages, 3)
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        let hasSwap = sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0
            && size == MemoryLayout<xsw_usage>.size
        return SystemMetrics(
            diskTotal: volume?.volumeTotalCapacity.map { Int64($0) },
            diskFree: volume?.volumeAvailableCapacity.map { Int64($0) },
            physical: ProcessInfo.processInfo.physicalMemory, pages: memoryPages(),
            swap: hasSwap ? (swap.xsu_used, swap.xsu_total) : nil,
            load: count == 3 ? averages : nil
        )
    }

    private static func memoryPages() -> Pages? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var size: vm_size_t = 0
        guard host_page_size(host, &size) == KERN_SUCCESS, size > 0 else { return nil }

        var stats = vm_statistics64_data_t()
        let words = MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(words)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: words) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, count == mach_msg_type_number_t(words) else { return nil }
        return Pages(internalPages: stats.internal_page_count, purgeable: stats.purgeable_count,
                     wired: stats.wire_count, compressed: stats.compressor_page_count, pageSize: UInt64(size))
    }
}
